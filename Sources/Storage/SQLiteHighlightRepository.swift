import CoreModel
import Foundation
import GRDB

public final class SQLiteHighlightRepository: HighlightRepository, Sendable {
    internal let dbWriter: any DatabaseWriter
    private let fileTracker: any LocalFileTracking

    public init(
        dbWriter: any DatabaseWriter,
        fileTracker: any LocalFileTracking = LiveLocalFileTracker()
    ) {
        self.dbWriter = dbWriter
        self.fileTracker = fileTracker
    }

    // MARK: - Capture & CRUD

    public func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        struct PDFCandidate {
            let id: String
            let filePath: String?
            let fileBookmark: Data
        }

        enum LookupResult {
            case found(Bool)
            case pdfCandidates([PDFCandidate])
            case notFound
        }

        let capturedPDFPath = source.kind == .pdf
            ? source.filePath.flatMap(fileTracker.normalizePath)
            : nil

        let initialResult: LookupResult = try dbWriter.read { db in
            if let sourceID = try String.fetchOne(
                db,
                sql: "SELECT id FROM sources WHERE canonical_key = ?",
                arguments: [source.canonicalKey]
            ) {
                let exists = try Bool.fetchOne(
                    db,
                    sql: "SELECT EXISTS(SELECT 1 FROM highlights WHERE source_id = ? AND quote = ?)",
                    arguments: [sourceID, quote]
                ) ?? false
                return .found(exists)
            }

            guard capturedPDFPath != nil else {
                return .notFound
            }

            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT id, file_path, file_bookmark
                FROM sources
                WHERE kind = 'pdf' AND file_bookmark IS NOT NULL
                ORDER BY updated_at DESC
                """
            )
            let candidates = rows.compactMap { row -> PDFCandidate? in
                guard let id: String = row["id"],
                      let bookmark: Data = row["file_bookmark"] else {
                    return nil
                }
                return PDFCandidate(
                    id: id,
                    filePath: row["file_path"],
                    fileBookmark: bookmark
                )
            }
            return .pdfCandidates(candidates)
        }

        switch initialResult {
        case .found(let exists):
            return exists
        case .notFound:
            return false
        case .pdfCandidates(let candidates):
            guard let capturedPath = capturedPDFPath else {
                return false
            }
            for candidate in candidates {
                if let existingFilePath = candidate.filePath,
                   fileTracker.isAccessibleLocalFile(atPath: existingFilePath),
                   !fileTracker.isSameFile(pathA: existingFilePath, pathB: capturedPath) {
                    continue
                }
                guard let resolved = fileTracker.resolveBookmark(candidate.fileBookmark),
                      fileTracker.isSameFile(pathA: resolved.path, pathB: capturedPath) else {
                    continue
                }
                return try dbWriter.read { db in
                    try Bool.fetchOne(
                        db,
                        sql: "SELECT EXISTS(SELECT 1 FROM highlights WHERE source_id = ? AND quote = ?)",
                        arguments: [candidate.id, quote]
                    ) ?? false
                }
            }
            return false
        }
    }

    public func saveCaptured(
        _ payload: CapturedPayload,
        note: String,
        tagNames: [String]
    ) throws -> HighlightDetail {
        try dbWriter.write { db in
            let source = try upsertSource(db, from: payload.source, timestamp: payload.capturedAt)
            let highlight = Highlight(
                id: UUID(),
                sourceID: source.id,
                quote: payload.quote,
                note: note,
                createdAt: payload.capturedAt,
                updatedAt: payload.capturedAt
            )

            try db.execute(
                sql: """
                INSERT INTO highlights (id, source_id, quote, note, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    highlight.id.uuidString,
                    highlight.sourceID.uuidString,
                    highlight.quote,
                    highlight.note,
                    highlight.createdAt.timeIntervalSince1970,
                    highlight.updatedAt.timeIntervalSince1970
                ]
            )

            let tags = try replaceHighlightTags(db, highlightID: highlight.id, tagNames: tagNames)
            try upsertFTS(
                db,
                highlightID: highlight.id,
                quote: highlight.quote,
                note: highlight.note,
                sourceTitle: source.title
            )

            return HighlightDetail(highlight: highlight, source: source, tags: tags)
        }
    }

    public func fetchHighlights(
        filter: HighlightFilter,
        searchQuery: String
    ) throws -> [HighlightDetail] {
        let strategy = SearchQueryBuilder.strategy(for: searchQuery)
        return try dbWriter.read { db in
            var joins: [String] = [
                "INNER JOIN sources s ON s.id = h.source_id"
            ]
            var clauses: [String] = []
            var arguments: [any DatabaseValueConvertible] = []

            switch filter.annotationScope {
            case .all:
                break
            case .annotated:
                clauses.append("\(Self.trimmedNoteExpression(column: "h.note")) != ''")
            case .unannotated:
                clauses.append("\(Self.trimmedNoteExpression(column: "h.note")) = ''")
            }

            if !filter.sourceIDs.isEmpty {
                if filter.sourceIDs.count == 1, let onlyID = filter.sourceIDs.first {
                    clauses.append("h.source_id = ?")
                    arguments.append(onlyID.uuidString)
                } else {
                    let sortedIDs = filter.sourceIDs.map(\.uuidString).sorted()
                    let placeholders = Array(repeating: "?", count: sortedIDs.count).joined(separator: ", ")
                    clauses.append("h.source_id IN (\(placeholders))")
                    for id in sortedIDs {
                        arguments.append(id)
                    }
                }
            }

            if !filter.tagIDs.isEmpty {
                let sortedTagIDs = filter.tagIDs.map(\.uuidString).sorted()
                for tagID in sortedTagIDs {
                    clauses.append("""
                        EXISTS (
                            SELECT 1 FROM highlight_tags ht
                            WHERE ht.highlight_id = h.id AND ht.tag_id = ?
                        )
                        """)
                    arguments.append(tagID)
                }
            }

            switch strategy {
            case .none:
                break
            case .like(let patterns):
                for pattern in patterns {
                    clauses.append(
                        "(h.quote LIKE ? ESCAPE '\\' OR h.note LIKE ? ESCAPE '\\' OR s.title LIKE ? ESCAPE '\\')"
                    )
                    arguments.append(pattern)
                    arguments.append(pattern)
                    arguments.append(pattern)
                }
            case .fts5(let matchExpression):
                joins.append("INNER JOIN highlights_fts ON highlights_fts.highlight_id = h.id")
                clauses.append("highlights_fts MATCH ?")
                arguments.append(matchExpression)
            case .combined(let matchExpression, let patterns):
                joins.append("INNER JOIN highlights_fts ON highlights_fts.highlight_id = h.id")
                clauses.append("highlights_fts MATCH ?")
                arguments.append(matchExpression)
                for pattern in patterns {
                    clauses.append(
                        "(h.quote LIKE ? ESCAPE '\\' OR h.note LIKE ? ESCAPE '\\' OR s.title LIKE ? ESCAPE '\\')"
                    )
                    arguments.append(pattern)
                    arguments.append(pattern)
                    arguments.append(pattern)
                }
            }

            let joinClause = joins.joined(separator: "\n")
            let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let sql = """
                SELECT
                    \(Self.highlightSourceColumnsSQL)
                FROM highlights h
                \(joinClause)
                \(whereClause)
                ORDER BY h.created_at DESC, h.id DESC
                """

            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
            return try hydrateDetails(db, rows: rows)
        }
    }

    public func fetchHighlight(id: UUID) throws -> HighlightDetail? {
        try dbWriter.read { db in
            try fetchHighlightDetail(db, id: id)
        }
    }

    public func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail] {
        guard limit > 0 else {
            return []
        }
        return try dbWriter.read { db in
            let sql = """
                SELECT
                    \(Self.highlightSourceColumnsSQL)
                FROM highlights h
                INNER JOIN sources s ON s.id = h.source_id
                ORDER BY h.created_at DESC, h.id DESC
                LIMIT ?
                """
            let rows = try Row.fetchAll(db, sql: sql, arguments: [limit])
            return try hydrateDetails(db, rows: rows)
        }
    }

    public func updateHighlight(
        id: UUID,
        quote: String,
        note: String,
        tagNames: [String]
    ) throws -> HighlightDetail {
        try dbWriter.write { db in
            guard let existing = try fetchHighlightRow(db, id: id) else {
                throw StorageError.highlightNotFound(id)
            }
            let now = Date()
            try db.execute(
                sql: """
                UPDATE highlights
                SET quote = ?, note = ?, updated_at = ?
                WHERE id = ?
                """,
                arguments: [quote, note, now.timeIntervalSince1970, id.uuidString]
            )

            let updatedSourceTimestamp = max(existing.source.updatedAt, now)
            try db.execute(
                sql: "UPDATE sources SET updated_at = ? WHERE id = ?",
                arguments: [updatedSourceTimestamp.timeIntervalSince1970, existing.source.id.uuidString]
            )

            let tags = try replaceHighlightTags(db, highlightID: id, tagNames: tagNames)
            try cleanupOrphanTags(db)
            try upsertFTS(
                db,
                highlightID: id,
                quote: quote,
                note: note,
                sourceTitle: existing.source.title
            )

            let updatedHighlight = Highlight(
                id: existing.highlight.id,
                sourceID: existing.highlight.sourceID,
                quote: quote,
                note: note,
                createdAt: existing.highlight.createdAt,
                updatedAt: now
            )
            var updatedSource = existing.source
            updatedSource.updatedAt = updatedSourceTimestamp

            return HighlightDetail(highlight: updatedHighlight, source: updatedSource, tags: tags)
        }
    }

    public func deleteHighlight(id: UUID) throws {
        try deleteHighlights(ids: [id])
    }

    public func deleteHighlights(ids: Set<UUID>) throws {
        guard !ids.isEmpty else {
            return
        }
        let rawIDs = ids.map(\.uuidString)
        let chunkSize = 500
        try dbWriter.write { db in
            var startIndex = 0
            while startIndex < rawIDs.count {
                let endIndex = min(startIndex + chunkSize, rawIDs.count)
                let chunk = Array(rawIDs[startIndex..<endIndex])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
                let arguments = StatementArguments(chunk)
                try db.execute(
                    sql: "DELETE FROM highlights WHERE id IN (\(placeholders))",
                    arguments: arguments
                )
                try db.execute(
                    sql: "DELETE FROM highlights_fts WHERE highlight_id IN (\(placeholders))",
                    arguments: arguments
                )
                startIndex = endIndex
            }
            try cleanupOrphanTags(db)
        }
    }

    public func deleteHighlightAndPruneEmptySource(id: UUID) throws {
        try dbWriter.write { db in
            let sourceID = try String.fetchOne(
                db,
                sql: "SELECT source_id FROM highlights WHERE id = ?",
                arguments: [id.uuidString]
            )
            try db.execute(
                sql: "DELETE FROM highlights WHERE id = ?",
                arguments: [id.uuidString]
            )
            try deleteFTS(db, highlightID: id)
            try cleanupOrphanTags(db)

            if let sourceID {
                let remainingCount = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM highlights WHERE source_id = ?",
                    arguments: [sourceID]
                ) ?? 0
                if remainingCount == 0 {
                    try db.execute(
                        sql: "DELETE FROM sources WHERE id = ?",
                        arguments: [sourceID]
                    )
                }
            }
        }
    }

    // MARK: - Summaries & Counts

    public func fetchSourceSummaries() throws -> [SourceSummary] {
        try dbWriter.read { db in
            let sql = """
                SELECT
                    s.id AS s_id,
                    s.kind AS s_kind,
                    s.canonical_key AS s_canonical_key,
                    s.title AS s_title,
                    s.url AS s_url,
                    s.file_path AS s_file_path,
                    s.file_bookmark AS s_file_bookmark,
                    s.app_name AS s_app_name,
                    s.app_bundle_id AS s_app_bundle_id,
                    s.created_at AS s_created_at,
                    s.updated_at AS s_updated_at,
                    COUNT(h.id) AS highlight_count
                FROM sources s
                LEFT JOIN highlights h ON h.source_id = s.id
                GROUP BY s.id
                ORDER BY MAX(COALESCE(h.created_at, s.updated_at)) DESC, s.updated_at DESC, s.title COLLATE NOCASE ASC
                """
            let rows = try Row.fetchAll(db, sql: sql)
            return try rows.map { row in
                let source = try decodeSource(from: row, prefix: "s_")
                let count: Int = row["highlight_count"]
                return SourceSummary(source: source, highlightCount: count)
            }
        }
    }

    public func fetchTagSummaries() throws -> [TagSummary] {
        try dbWriter.read { db in
            let sql = """
                SELECT
                    t.id AS t_id,
                    t.name AS t_name,
                    t.normalized_name AS t_normalized_name,
                    COUNT(ht.highlight_id) AS highlight_count
                FROM tags t
                LEFT JOIN highlight_tags ht ON ht.tag_id = t.id
                GROUP BY t.id
                ORDER BY highlight_count DESC, t.normalized_name ASC
                """
            let rows = try Row.fetchAll(db, sql: sql)
            return try rows.map { row in
                let tag = try decodeTag(from: row, prefix: "t_")
                let count: Int = row["highlight_count"]
                return TagSummary(tag: tag, highlightCount: count)
            }
        }
    }

    public func fetchCounts() throws -> LibraryCounts {
        try dbWriter.read { db in
            let trimmedNote = Self.trimmedNoteExpression(column: "note")
            let sql = """
                SELECT
                    COUNT(*) AS all_count,
                    COALESCE(
                        SUM(CASE WHEN \(trimmedNote) != '' THEN 1 ELSE 0 END),
                        0
                    ) AS annotated_count,
                    COALESCE(
                        SUM(CASE WHEN \(trimmedNote) = '' THEN 1 ELSE 0 END),
                        0
                    ) AS unannotated_count
                FROM highlights
                """
            guard let row = try Row.fetchOne(db, sql: sql) else {
                return .zero
            }
            let allCount: Int = row["all_count"]
            let annotatedCount: Int = row["annotated_count"]
            let unannotatedCount: Int = row["unannotated_count"]
            return LibraryCounts(
                all: allCount,
                annotated: annotatedCount,
                unannotated: unannotatedCount
            )
        }
    }

    // MARK: - Source Management

    public func renameSource(id: UUID, newTitle: String) throws {
        try dbWriter.write { db in
            guard try fetchSource(db, id: id) != nil else {
                throw StorageError.sourceNotFound(id)
            }
            let now = Date()
            try db.execute(
                sql: "UPDATE sources SET title = ?, updated_at = ? WHERE id = ?",
                arguments: [newTitle, now.timeIntervalSince1970, id.uuidString]
            )
            try refreshFTSForSource(db, sourceID: id, sourceTitle: newTitle)
        }
    }

    public func updateSourceMetadata(
        id: UUID,
        title: String,
        url: String?,
        filePath: String?
    ) throws {
        try dbWriter.write { db in
            guard let existing = try fetchSource(db, id: id) else {
                throw StorageError.sourceNotFound(id)
            }
            let now = Date()

            if existing.kind == .pdf {
                let existingNormalizedPath = normalizedMetadataFilePath(existing.filePath)
                let incomingNormalizedPath = normalizedMetadataFilePath(filePath)

                if existingNormalizedPath != incomingNormalizedPath {
                    if let newPath = incomingNormalizedPath {
                        let newCanonicalKey = URLNormalizer.canonicalKey(
                            kind: .pdf,
                            url: nil,
                            filePath: newPath,
                            appBundleID: existing.appBundleID,
                            cleanedTitle: title
                        )
                        if try hasOtherSource(db, withCanonicalKey: newCanonicalKey, excludingID: id) {
                            throw StorageError.duplicateSourceCanonicalKey(newCanonicalKey)
                        }
                        let newBookmark = fileTracker.createBookmark(forPath: newPath)
                        try db.execute(
                            sql: """
                            UPDATE sources
                            SET title = ?, url = ?, file_path = ?, file_bookmark = ?, canonical_key = ?, updated_at = ?
                            WHERE id = ?
                            """,
                            arguments: [
                                title,
                                url,
                                newPath,
                                newBookmark,
                                newCanonicalKey,
                                now.timeIntervalSince1970,
                                id.uuidString
                            ]
                        )
                    } else {
                        let fallbackKey = URLNormalizer.canonicalKey(
                            kind: .pdf,
                            url: nil,
                            filePath: nil,
                            appBundleID: existing.appBundleID,
                            cleanedTitle: title
                        )
                        let hasCollision = try hasOtherSource(
                            db,
                            withCanonicalKey: fallbackKey,
                            excludingID: id
                        )
                        let nextCanonicalKey = hasCollision ? existing.canonicalKey : fallbackKey
                        try db.execute(
                            sql: """
                            UPDATE sources
                            SET title = ?, url = ?, file_path = NULL, file_bookmark = NULL, canonical_key = ?, updated_at = ?
                            WHERE id = ?
                            """,
                            arguments: [
                                title,
                                url,
                                nextCanonicalKey,
                                now.timeIntervalSince1970,
                                id.uuidString
                            ]
                        )
                    }
                } else {
                    try db.execute(
                        sql: """
                        UPDATE sources
                        SET title = ?, url = ?, updated_at = ?
                        WHERE id = ?
                        """,
                        arguments: [title, url, now.timeIntervalSince1970, id.uuidString]
                    )
                }
            } else {
                try db.execute(
                    sql: """
                    UPDATE sources
                    SET title = ?, url = ?, file_path = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    arguments: [title, url, filePath, now.timeIntervalSince1970, id.uuidString]
                )
            }

            try refreshFTSForSource(db, sourceID: id, sourceTitle: title)
        }
    }

    public func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution {
        guard let source = try dbWriter.read({ db in
            try fetchSource(db, id: sourceID)
        }) else {
            throw StorageError.sourceNotFound(sourceID)
        }
        guard let rawFilePath = source.filePath,
              let currentPath = fileTracker.normalizePath(rawFilePath) else {
            return .noFilePath
        }

        if fileTracker.isAccessibleLocalFile(atPath: currentPath) {
            if source.kind == .pdf {
                let needsRefresh: Bool
                if let existingBookmark = source.fileBookmark {
                    if let resolved = fileTracker.resolveBookmark(existingBookmark) {
                        needsRefresh = resolved.isStale
                            || !fileTracker.isSameFile(pathA: resolved.path, pathB: currentPath)
                    } else {
                        needsRefresh = true
                    }
                } else {
                    needsRefresh = true
                }

                if needsRefresh,
                   let refreshedBookmark = fileTracker.createBookmark(forPath: currentPath),
                   refreshedBookmark != source.fileBookmark {
                    try dbWriter.write { db in
                        guard let latest = try fetchSource(db, id: source.id),
                              latest.filePath == source.filePath,
                              latest.fileBookmark == source.fileBookmark else {
                            return
                        }
                        try db.execute(
                            sql: "UPDATE sources SET file_bookmark = ? WHERE id = ?",
                            arguments: [refreshedBookmark, latest.id.uuidString]
                        )
                    }
                }
            }
            return .available(path: currentPath)
        }

        if let bookmark = source.fileBookmark,
           let resolved = fileTracker.resolveBookmark(bookmark) {
            let newPath = fileTracker.normalizePath(resolved.path) ?? resolved.path
            let refreshedBookmark = resolved.isStale
                ? (fileTracker.createBookmark(forPath: newPath) ?? bookmark)
                : bookmark

            let persisted: Bool = try dbWriter.write { db in
                guard let latest = try fetchSource(db, id: source.id),
                      latest.filePath == source.filePath,
                      latest.fileBookmark == source.fileBookmark else {
                    return false
                }
                let candidateKey = URLNormalizer.canonicalKey(
                    kind: latest.kind,
                    url: latest.url,
                    filePath: newPath,
                    appBundleID: latest.appBundleID,
                    cleanedTitle: latest.title
                )
                let hasCollision = try hasOtherSource(
                    db,
                    withCanonicalKey: candidateKey,
                    excludingID: latest.id
                )
                let nextCanonicalKey = hasCollision ? latest.canonicalKey : candidateKey

                try db.execute(
                    sql: """
                    UPDATE sources
                    SET file_path = ?, file_bookmark = ?, canonical_key = ?
                    WHERE id = ?
                    """,
                    arguments: [
                        newPath,
                        refreshedBookmark,
                        nextCanonicalKey,
                        latest.id.uuidString
                    ]
                )
                return true
            }

            if persisted {
                return .relocated(oldPath: currentPath, newPath: newPath)
            }

            guard let latest = try dbWriter.read({ db in
                try fetchSource(db, id: sourceID)
            }) else {
                throw StorageError.sourceNotFound(sourceID)
            }
            guard let latestRawPath = latest.filePath,
                  let latestPath = fileTracker.normalizePath(latestRawPath) else {
                return .noFilePath
            }
            if fileTracker.isAccessibleLocalFile(atPath: latestPath) {
                return .available(path: latestPath)
            }
            return .missing(lastKnownPath: latestPath)
        }

        return .missing(lastKnownPath: currentPath)
    }

    public func relocateSourceFile(id: UUID, newPath: String) throws -> Source {
        guard try dbWriter.read({ db in
            try fetchSource(db, id: id) != nil
        }) else {
            throw StorageError.sourceNotFound(id)
        }
        guard let normalizedNewPath = fileTracker.normalizePath(newPath),
              fileTracker.isAccessibleLocalFile(atPath: normalizedNewPath) else {
            throw StorageError.invalidLocalFilePath(newPath)
        }

        let newBookmark = fileTracker.createBookmark(forPath: normalizedNewPath)

        return try dbWriter.write { db in
            guard var existing = try fetchSource(db, id: id) else {
                throw StorageError.sourceNotFound(id)
            }

            let newCanonicalKey = URLNormalizer.canonicalKey(
                kind: existing.kind,
                url: existing.url,
                filePath: normalizedNewPath,
                appBundleID: existing.appBundleID,
                cleanedTitle: existing.title
            )
            if try hasOtherSource(db, withCanonicalKey: newCanonicalKey, excludingID: id) {
                throw StorageError.duplicateSourceCanonicalKey(newCanonicalKey)
            }

            let now = Date()
            try db.execute(
                sql: """
                UPDATE sources
                SET file_path = ?, file_bookmark = ?, canonical_key = ?, updated_at = ?
                WHERE id = ?
                """,
                arguments: [
                    normalizedNewPath,
                    newBookmark,
                    newCanonicalKey,
                    now.timeIntervalSince1970,
                    id.uuidString
                ]
            )

            existing.filePath = normalizedNewPath
            existing.fileBookmark = newBookmark
            existing.canonicalKey = newCanonicalKey
            existing.updatedAt = now
            return existing
        }
    }

    public func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws {
        try mergeSources(from: [sourceID], into: targetSourceID)
    }

    public func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws {
        try dbWriter.write { db in
            guard let targetSource = try fetchSource(db, id: targetSourceID) else {
                throw StorageError.sourceNotFound(targetSourceID)
            }
            let movingIDs = sourceIDs.subtracting([targetSourceID])
            guard !movingIDs.isEmpty else {
                return
            }

            let sortedMovingIDs = movingIDs.sorted { $0.uuidString < $1.uuidString }
            for movingID in sortedMovingIDs {
                guard try fetchSource(db, id: movingID) != nil else {
                    throw StorageError.sourceNotFound(movingID)
                }
            }

            let rawMovingIDs = sortedMovingIDs.map(\.uuidString)
            let chunkSize = 500
            var startIndex = 0
            while startIndex < rawMovingIDs.count {
                let endIndex = min(startIndex + chunkSize, rawMovingIDs.count)
                let chunk = Array(rawMovingIDs[startIndex..<endIndex])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")

                var updateArguments: [any DatabaseValueConvertible] = [targetSourceID.uuidString]
                updateArguments.append(contentsOf: chunk)
                try db.execute(
                    sql: "UPDATE highlights SET source_id = ? WHERE source_id IN (\(placeholders))",
                    arguments: StatementArguments(updateArguments)
                )

                try db.execute(
                    sql: "DELETE FROM sources WHERE id IN (\(placeholders))",
                    arguments: StatementArguments(chunk)
                )
                startIndex = endIndex
            }

            try db.execute(
                sql: "UPDATE sources SET updated_at = ? WHERE id = ?",
                arguments: [Date().timeIntervalSince1970, targetSourceID.uuidString]
            )
            try refreshFTSForSource(db, sourceID: targetSourceID, sourceTitle: targetSource.title)
        }
    }

    public func deleteSource(id: UUID) throws {
        try deleteSources(ids: [id])
    }

    public func deleteSources(ids: Set<UUID>) throws {
        guard !ids.isEmpty else {
            return
        }
        let rawIDs = ids.map(\.uuidString).sorted()
        let chunkSize = 500
        try dbWriter.write { db in
            var startIndex = 0
            while startIndex < rawIDs.count {
                let endIndex = min(startIndex + chunkSize, rawIDs.count)
                let chunk = Array(rawIDs[startIndex..<endIndex])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
                let arguments = StatementArguments(chunk)
                try db.execute(
                    sql: """
                    DELETE FROM highlights_fts
                    WHERE highlight_id IN (
                        SELECT id FROM highlights WHERE source_id IN (\(placeholders))
                    )
                    """,
                    arguments: arguments
                )
                try db.execute(
                    sql: "DELETE FROM sources WHERE id IN (\(placeholders))",
                    arguments: arguments
                )
                startIndex = endIndex
            }
            try cleanupOrphanTags(db)
        }
    }

    // MARK: - Highlight Merging & Undo

    public func mergeHighlightsDrag(
        targetID: UUID,
        droppedID: UUID
    ) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        if targetID == droppedID {
            throw MergeError.duplicateHighlightIDs
        }

        return try dbWriter.write { db in
            guard let target = try fetchHighlightDetail(db, id: targetID) else {
                throw StorageError.highlightNotFound(targetID)
            }
            guard let dropped = try fetchHighlightDetail(db, id: droppedID) else {
                throw StorageError.highlightNotFound(droppedID)
            }

            let mergedContent = try HighlightMerger.mergeDrag(target: target, dropped: dropped)
            return try applyMerge(
                db,
                mergedContent: mergedContent,
                targetDetail: target,
                removedDetails: [dropped]
            )
        }
    }

    public func mergeHighlightsSelection(
        ids: [UUID]
    ) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        guard ids.count >= 2 else {
            throw MergeError.insufficientHighlights
        }

        var seenIDs = Set<UUID>()
        seenIDs.reserveCapacity(ids.count)
        for id in ids {
            if !seenIDs.insert(id).inserted {
                throw MergeError.duplicateHighlightIDs
            }
        }

        return try dbWriter.write { db in
            var details: [HighlightDetail] = []
            details.reserveCapacity(ids.count)
            var detailsByID: [UUID: HighlightDetail] = [:]
            detailsByID.reserveCapacity(ids.count)

            for id in ids {
                guard let detail = try fetchHighlightDetail(db, id: id) else {
                    throw StorageError.highlightNotFound(id)
                }
                details.append(detail)
                detailsByID[id] = detail
            }

            let mergedContent = try HighlightMerger.mergeSelection(details)
            guard let targetDetail = detailsByID[mergedContent.targetID] else {
                throw StorageError.highlightNotFound(mergedContent.targetID)
            }
            let removedDetails = try mergedContent.removedIDs.map { removedID -> HighlightDetail in
                guard let detail = detailsByID[removedID] else {
                    throw StorageError.highlightNotFound(removedID)
                }
                return detail
            }

            return try applyMerge(
                db,
                mergedContent: mergedContent,
                targetDetail: targetDetail,
                removedDetails: removedDetails
            )
        }
    }

    public func restoreMergeSnapshot(
        _ snapshot: HighlightMergeSnapshot
    ) throws -> [HighlightDetail] {
        try dbWriter.write { db in
            let allSnapshots = [snapshot.targetBefore] + snapshot.removedBefore

            var sourcesByID: [UUID: Source] = [:]
            for item in allSnapshots {
                let sourceID = item.highlight.sourceID
                if sourcesByID[sourceID] == nil {
                    guard let source = try fetchSource(db, id: sourceID) else {
                        throw StorageError.sourceNotFound(sourceID)
                    }
                    sourcesByID[sourceID] = source
                }
            }

            let restoredIDs = Set(allSnapshots.map(\.highlight.id))
            if !restoredIDs.contains(snapshot.mergedTargetID) {
                try db.execute(
                    sql: "DELETE FROM highlights WHERE id = ?",
                    arguments: [snapshot.mergedTargetID.uuidString]
                )
                try deleteFTS(db, highlightID: snapshot.mergedTargetID)
            }

            for item in allSnapshots {
                let highlight = item.highlight
                guard let source = sourcesByID[highlight.sourceID] else {
                    throw StorageError.sourceNotFound(highlight.sourceID)
                }

                try db.execute(
                    sql: """
                    INSERT INTO highlights (id, source_id, quote, note, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        source_id = excluded.source_id,
                        quote = excluded.quote,
                        note = excluded.note,
                        created_at = excluded.created_at,
                        updated_at = excluded.updated_at
                    """,
                    arguments: [
                        highlight.id.uuidString,
                        highlight.sourceID.uuidString,
                        highlight.quote,
                        highlight.note,
                        highlight.createdAt.timeIntervalSince1970,
                        highlight.updatedAt.timeIntervalSince1970
                    ]
                )

                try replaceHighlightTagIDs(db, highlightID: highlight.id, tagIDs: item.tagIDs)
                try upsertFTS(
                    db,
                    highlightID: highlight.id,
                    quote: highlight.quote,
                    note: highlight.note,
                    sourceTitle: source.title
                )
            }

            try cleanupOrphanTags(db)

            var restored: [HighlightDetail] = []
            restored.reserveCapacity(allSnapshots.count)
            for item in allSnapshots {
                guard let detail = try fetchHighlightDetail(db, id: item.highlight.id) else {
                    throw StorageError.highlightNotFound(item.highlight.id)
                }
                restored.append(detail)
            }
            return restored
        }
    }

    // MARK: - Internal Helpers

    private static func trimmedNoteExpression(column: String) -> String {
        "TRIM(\(column), ' ' || char(9) || char(10) || char(13))"
    }

    private static let highlightSourceColumnsSQL = """
        h.id AS h_id,
        h.source_id AS h_source_id,
        h.quote AS h_quote,
        h.note AS h_note,
        h.created_at AS h_created_at,
        h.updated_at AS h_updated_at,
        s.id AS s_id,
        s.kind AS s_kind,
        s.canonical_key AS s_canonical_key,
        s.title AS s_title,
        s.url AS s_url,
        s.file_path AS s_file_path,
        s.file_bookmark AS s_file_bookmark,
        s.app_name AS s_app_name,
        s.app_bundle_id AS s_app_bundle_id,
        s.created_at AS s_created_at,
        s.updated_at AS s_updated_at
        """

    private func upsertSource(
        _ db: Database,
        from captured: CapturedSource,
        timestamp: Date
    ) throws -> Source {
        let selectSQL = """
            SELECT
                id AS s_id,
                kind AS s_kind,
                canonical_key AS s_canonical_key,
                title AS s_title,
                url AS s_url,
                file_path AS s_file_path,
                file_bookmark AS s_file_bookmark,
                app_name AS s_app_name,
                app_bundle_id AS s_app_bundle_id,
                created_at AS s_created_at,
                updated_at AS s_updated_at
            FROM sources
            WHERE canonical_key = ?
            """
        if let row = try Row.fetchOne(db, sql: selectSQL, arguments: [captured.canonicalKey]) {
            var existing = try decodeSource(from: row, prefix: "s_")
            let mergedURL = existing.url ?? captured.url
            let mergedFilePath = existing.filePath ?? captured.filePath
            let mergedUpdatedAt = max(existing.updatedAt, timestamp)
            var mergedBookmark = existing.fileBookmark
            if existing.kind == .pdf,
               mergedBookmark == nil,
               let path = mergedFilePath,
               !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                mergedBookmark = fileTracker.createBookmark(forPath: path)
            }

            if mergedURL != existing.url
                || mergedFilePath != existing.filePath
                || mergedBookmark != existing.fileBookmark
                || mergedUpdatedAt != existing.updatedAt
            {
                try db.execute(
                    sql: """
                    UPDATE sources
                    SET url = ?, file_path = ?, file_bookmark = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    arguments: [
                        mergedURL,
                        mergedFilePath,
                        mergedBookmark,
                        mergedUpdatedAt.timeIntervalSince1970,
                        existing.id.uuidString
                    ]
                )
                existing.url = mergedURL
                existing.filePath = mergedFilePath
                existing.fileBookmark = mergedBookmark
                existing.updatedAt = mergedUpdatedAt
            }
            return existing
        }

        if captured.kind == .pdf,
           let capturedPath = captured.filePath.flatMap(fileTracker.normalizePath) {
            let candidatesSQL = """
                SELECT
                    id AS s_id,
                    kind AS s_kind,
                    canonical_key AS s_canonical_key,
                    title AS s_title,
                    url AS s_url,
                    file_path AS s_file_path,
                    file_bookmark AS s_file_bookmark,
                    app_name AS s_app_name,
                    app_bundle_id AS s_app_bundle_id,
                    created_at AS s_created_at,
                    updated_at AS s_updated_at
                FROM sources
                WHERE kind = 'pdf' AND file_bookmark IS NOT NULL
                ORDER BY updated_at DESC
                """
            let candidateRows = try Row.fetchAll(db, sql: candidatesSQL)
            for row in candidateRows {
                var existing = try decodeSource(from: row, prefix: "s_")
                guard let bookmark = existing.fileBookmark else {
                    continue
                }
                if let existingFilePath = existing.filePath,
                   fileTracker.isAccessibleLocalFile(atPath: existingFilePath),
                   !fileTracker.isSameFile(pathA: existingFilePath, pathB: capturedPath) {
                    continue
                }
                guard let resolved = fileTracker.resolveBookmark(bookmark),
                      fileTracker.isSameFile(pathA: resolved.path, pathB: capturedPath) else {
                    continue
                }

                let refreshedBookmark = fileTracker.createBookmark(forPath: capturedPath) ?? bookmark
                let mergedUpdatedAt = max(existing.updatedAt, timestamp)
                try db.execute(
                    sql: """
                    UPDATE sources
                    SET file_path = ?, canonical_key = ?, file_bookmark = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    arguments: [
                        capturedPath,
                        captured.canonicalKey,
                        refreshedBookmark,
                        mergedUpdatedAt.timeIntervalSince1970,
                        existing.id.uuidString
                    ]
                )
                existing.filePath = capturedPath
                existing.canonicalKey = captured.canonicalKey
                existing.fileBookmark = refreshedBookmark
                existing.updatedAt = mergedUpdatedAt
                return existing
            }
        }

        let initialBookmark: Data?
        if captured.kind == .pdf,
           let path = captured.filePath,
           !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            initialBookmark = fileTracker.createBookmark(forPath: path)
        } else {
            initialBookmark = nil
        }

        let newSource = Source(
            id: UUID(),
            kind: captured.kind,
            canonicalKey: captured.canonicalKey,
            title: captured.title,
            url: captured.url,
            filePath: captured.filePath,
            fileBookmark: initialBookmark,
            appName: captured.appName,
            appBundleID: captured.appBundleID,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        try db.execute(
            sql: """
            INSERT INTO sources (
                id, kind, canonical_key, title, url, file_path, file_bookmark,
                app_name, app_bundle_id, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                newSource.id.uuidString,
                newSource.kind.rawValue,
                newSource.canonicalKey,
                newSource.title,
                newSource.url,
                newSource.filePath,
                newSource.fileBookmark,
                newSource.appName,
                newSource.appBundleID,
                newSource.createdAt.timeIntervalSince1970,
                newSource.updatedAt.timeIntervalSince1970
            ]
        )
        return newSource
    }

    private func normalizedMetadataFilePath(_ raw: String?) -> String? {
        guard let raw else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        return fileTracker.normalizePath(trimmed) ?? trimmed
    }

    private func hasOtherSource(
        _ db: Database,
        withCanonicalKey canonicalKey: String,
        excludingID id: UUID
    ) throws -> Bool {
        try Bool.fetchOne(
            db,
            sql: "SELECT EXISTS(SELECT 1 FROM sources WHERE canonical_key = ? AND id != ?)",
            arguments: [canonicalKey, id.uuidString]
        ) ?? false
    }

    private func fetchSource(_ db: Database, id: UUID) throws -> Source? {
        let sql = """
            SELECT
                id AS s_id,
                kind AS s_kind,
                canonical_key AS s_canonical_key,
                title AS s_title,
                url AS s_url,
                file_path AS s_file_path,
                file_bookmark AS s_file_bookmark,
                app_name AS s_app_name,
                app_bundle_id AS s_app_bundle_id,
                created_at AS s_created_at,
                updated_at AS s_updated_at
            FROM sources
            WHERE id = ?
            """
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id.uuidString]) else {
            return nil
        }
        return try decodeSource(from: row, prefix: "s_")
    }

    private func fetchHighlightDetail(
        _ db: Database,
        id: UUID
    ) throws -> HighlightDetail? {
        let sql = """
            SELECT
                \(Self.highlightSourceColumnsSQL)
            FROM highlights h
            INNER JOIN sources s ON s.id = h.source_id
            WHERE h.id = ?
            """
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id.uuidString]) else {
            return nil
        }
        return try hydrateDetails(db, rows: [row]).first
    }

    private func applyMerge(
        _ db: Database,
        mergedContent: MergedHighlightContent,
        targetDetail: HighlightDetail,
        removedDetails: [HighlightDetail]
    ) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        let snapshot = HighlightMergeSnapshot(
            targetBefore: HighlightSnapshot(
                highlight: targetDetail.highlight,
                tagIDs: targetDetail.tags.map(\.id)
            ),
            removedBefore: removedDetails.map {
                HighlightSnapshot(
                    highlight: $0.highlight,
                    tagIDs: $0.tags.map(\.id)
                )
            },
            mergedTargetID: mergedContent.targetID
        )

        let now = Date()
        try db.execute(
            sql: """
            UPDATE highlights
            SET quote = ?, note = ?, updated_at = ?
            WHERE id = ?
            """,
            arguments: [
                mergedContent.quote,
                mergedContent.note,
                now.timeIntervalSince1970,
                mergedContent.targetID.uuidString
            ]
        )

        let updatedSourceTimestamp = max(targetDetail.source.updatedAt, now)
        try db.execute(
            sql: "UPDATE sources SET updated_at = ? WHERE id = ?",
            arguments: [updatedSourceTimestamp.timeIntervalSince1970, targetDetail.source.id.uuidString]
        )

        try replaceHighlightTagIDs(db, highlightID: mergedContent.targetID, tagIDs: mergedContent.tagIDs)

        for removedID in mergedContent.removedIDs {
            try db.execute(
                sql: "DELETE FROM highlights WHERE id = ?",
                arguments: [removedID.uuidString]
            )
            try deleteFTS(db, highlightID: removedID)
        }

        try upsertFTS(
            db,
            highlightID: mergedContent.targetID,
            quote: mergedContent.quote,
            note: mergedContent.note,
            sourceTitle: targetDetail.source.title
        )

        guard let mergedDetail = try fetchHighlightDetail(db, id: mergedContent.targetID) else {
            throw StorageError.highlightNotFound(mergedContent.targetID)
        }

        return (merged: mergedDetail, snapshot: snapshot)
    }

    private func replaceHighlightTagIDs(
        _ db: Database,
        highlightID: UUID,
        tagIDs: [UUID]
    ) throws {
        try db.execute(
            sql: "DELETE FROM highlight_tags WHERE highlight_id = ?",
            arguments: [highlightID.uuidString]
        )

        var seenTagIDs = Set<UUID>()
        for tagID in tagIDs where seenTagIDs.insert(tagID).inserted {
            try db.execute(
                sql: """
                INSERT OR IGNORE INTO highlight_tags (highlight_id, tag_id)
                SELECT ?, id FROM tags WHERE id = ?
                """,
                arguments: [highlightID.uuidString, tagID.uuidString]
            )
        }
    }

    private func fetchHighlightRow(
        _ db: Database,
        id: UUID
    ) throws -> (highlight: Highlight, source: Source)? {
        let sql = """
            SELECT
                \(Self.highlightSourceColumnsSQL)
            FROM highlights h
            INNER JOIN sources s ON s.id = h.source_id
            WHERE h.id = ?
            """
        guard let row = try Row.fetchOne(db, sql: sql, arguments: [id.uuidString]) else {
            return nil
        }
        let highlight = try decodeHighlight(from: row, prefix: "h_")
        let source = try decodeSource(from: row, prefix: "s_")
        return (highlight, source)
    }

    private func replaceHighlightTags(
        _ db: Database,
        highlightID: UUID,
        tagNames: [String]
    ) throws -> [Tag] {
        try db.execute(
            sql: "DELETE FROM highlight_tags WHERE highlight_id = ?",
            arguments: [highlightID.uuidString]
        )

        var seenNormalized: Set<String> = []
        var resolvedTags: [Tag] = []

        for raw in tagNames {
            guard let normalized = Tag.normalize(raw) else {
                continue
            }
            guard seenNormalized.insert(normalized.normalized).inserted else {
                continue
            }
            let tag = try upsertTag(db, name: normalized.name, normalizedName: normalized.normalized)
            try db.execute(
                sql: "INSERT OR IGNORE INTO highlight_tags (highlight_id, tag_id) VALUES (?, ?)",
                arguments: [highlightID.uuidString, tag.id.uuidString]
            )
            resolvedTags.append(tag)
        }

        return resolvedTags.sorted { $0.normalizedName < $1.normalizedName }
    }

    private func upsertTag(
        _ db: Database,
        name: String,
        normalizedName: String
    ) throws -> Tag {
        if let row = try Row.fetchOne(
            db,
            sql: "SELECT id AS t_id, name AS t_name, normalized_name AS t_normalized_name FROM tags WHERE normalized_name = ?",
            arguments: [normalizedName]
        ) {
            return try decodeTag(from: row, prefix: "t_")
        }

        let tag = Tag(id: UUID(), name: name, normalizedName: normalizedName)
        try db.execute(
            sql: "INSERT INTO tags (id, name, normalized_name) VALUES (?, ?, ?)",
            arguments: [tag.id.uuidString, tag.name, tag.normalizedName]
        )
        return tag
    }

    internal func cleanupOrphanTags(_ db: Database) throws {
        try db.execute(sql: """
            DELETE FROM tags
            WHERE NOT EXISTS (
                SELECT 1 FROM highlight_tags WHERE highlight_tags.tag_id = tags.id
            )
            """)
    }

    internal func upsertFTS(
        _ db: Database,
        highlightID: UUID,
        quote: String,
        note: String,
        sourceTitle: String
    ) throws {
        try deleteFTS(db, highlightID: highlightID)
        try db.execute(
            sql: """
            INSERT INTO highlights_fts (highlight_id, quote, note, source_title)
            VALUES (?, ?, ?, ?)
            """,
            arguments: [highlightID.uuidString, quote, note, sourceTitle]
        )
    }

    internal func deleteFTS(_ db: Database, highlightID: UUID) throws {
        try db.execute(
            sql: "DELETE FROM highlights_fts WHERE highlight_id = ?",
            arguments: [highlightID.uuidString]
        )
    }

    private func deleteFTSForSource(_ db: Database, sourceID: UUID) throws {
        try db.execute(
            sql: """
            DELETE FROM highlights_fts
            WHERE highlight_id IN (
                SELECT id FROM highlights WHERE source_id = ?
            )
            """,
            arguments: [sourceID.uuidString]
        )
    }

    private func refreshFTSForSource(
        _ db: Database,
        sourceID: UUID,
        sourceTitle: String
    ) throws {
        try deleteFTSForSource(db, sourceID: sourceID)
        try db.execute(
            sql: """
            INSERT INTO highlights_fts (highlight_id, quote, note, source_title)
            SELECT id, quote, note, ?
            FROM highlights
            WHERE source_id = ?
            """,
            arguments: [sourceTitle, sourceID.uuidString]
        )
    }

    internal func hydrateDetails(_ db: Database, rows: [Row]) throws -> [HighlightDetail] {
        guard !rows.isEmpty else {
            return []
        }

        var pairs: [(Highlight, Source)] = []
        pairs.reserveCapacity(rows.count)
        var highlightIDs: [String] = []
        highlightIDs.reserveCapacity(rows.count)

        for row in rows {
            let highlight = try decodeHighlight(from: row, prefix: "h_")
            let source = try decodeSource(from: row, prefix: "s_")
            pairs.append((highlight, source))
            highlightIDs.append(highlight.id.uuidString)
        }

        let tagsByHighlightID = try fetchTagsByHighlightID(db, highlightIDs: highlightIDs)

        return pairs.map { highlight, source in
            let tags = tagsByHighlightID[highlight.id.uuidString] ?? []
            return HighlightDetail(highlight: highlight, source: source, tags: tags)
        }
    }

    private func fetchTagsByHighlightID(
        _ db: Database,
        highlightIDs: [String]
    ) throws -> [String: [Tag]] {
        var result: [String: [Tag]] = [:]
        let chunkSize = 500

        var startIndex = 0
        while startIndex < highlightIDs.count {
            let endIndex = min(startIndex + chunkSize, highlightIDs.count)
            let chunk = Array(highlightIDs[startIndex..<endIndex])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql = """
                SELECT
                    ht.highlight_id AS ht_highlight_id,
                    t.id AS t_id,
                    t.name AS t_name,
                    t.normalized_name AS t_normalized_name
                FROM highlight_tags ht
                INNER JOIN tags t ON t.id = ht.tag_id
                WHERE ht.highlight_id IN (\(placeholders))
                ORDER BY t.normalized_name ASC
                """
            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(chunk))
            for row in rows {
                let highlightID: String = row["ht_highlight_id"]
                let tag = try decodeTag(from: row, prefix: "t_")
                result[highlightID, default: []].append(tag)
            }
            startIndex = endIndex
        }

        return result
    }

    // MARK: - Row Decoding

    private func decodeUUID(_ raw: String) throws -> UUID {
        guard let uuid = UUID(uuidString: raw) else {
            throw StorageError.invalidUUID(raw)
        }
        return uuid
    }

    private func decodeSource(from row: Row, prefix: String) throws -> Source {
        let rawID: String = row["\(prefix)id"]
        let rawKind: String = row["\(prefix)kind"]
        guard let kind = SourceKind(rawValue: rawKind) else {
            throw StorageError.invalidSourceKind(rawKind)
        }
        let createdAt: Double = row["\(prefix)created_at"]
        let updatedAt: Double = row["\(prefix)updated_at"]
        return Source(
            id: try decodeUUID(rawID),
            kind: kind,
            canonicalKey: row["\(prefix)canonical_key"],
            title: row["\(prefix)title"],
            url: row["\(prefix)url"],
            filePath: row["\(prefix)file_path"],
            fileBookmark: row["\(prefix)file_bookmark"],
            appName: row["\(prefix)app_name"],
            appBundleID: row["\(prefix)app_bundle_id"],
            createdAt: Date(timeIntervalSince1970: createdAt),
            updatedAt: Date(timeIntervalSince1970: updatedAt)
        )
    }

    private func decodeHighlight(from row: Row, prefix: String) throws -> Highlight {
        let rawID: String = row["\(prefix)id"]
        let rawSourceID: String = row["\(prefix)source_id"]
        let createdAt: Double = row["\(prefix)created_at"]
        let updatedAt: Double = row["\(prefix)updated_at"]
        return Highlight(
            id: try decodeUUID(rawID),
            sourceID: try decodeUUID(rawSourceID),
            quote: row["\(prefix)quote"],
            note: row["\(prefix)note"],
            createdAt: Date(timeIntervalSince1970: createdAt),
            updatedAt: Date(timeIntervalSince1970: updatedAt)
        )
    }

    private func decodeTag(from row: Row, prefix: String) throws -> Tag {
        let rawID: String = row["\(prefix)id"]
        return Tag(
            id: try decodeUUID(rawID),
            name: row["\(prefix)name"],
            normalizedName: row["\(prefix)normalized_name"]
        )
    }
}
