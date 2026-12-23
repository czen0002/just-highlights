import Foundation
import GRDB
import Testing
@testable import CoreModel
@testable import Storage

@Suite("Storage CRUD & Source Grouping")
struct StorageCRUDTests {
    @Test("Captures with same canonicalKey merge into one source and maintain counts")
    func sourceAutoGrouping() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(
            kind: .web,
            title: "Post",
            url: "https://a.com/p",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://a.com/p"
        )

        let d1 = try repo.saveCaptured(
            CapturedPayload(quote: "Q1", source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: ["#Swift"]
        )
        let d2 = try repo.saveCaptured(
            CapturedPayload(quote: "Q2", source: src, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "Has note",
            tagNames: ["swift", "macOS"]
        )

        #expect(d1.source.id == d2.source.id)
        let sources = try repo.fetchSourceSummaries()
        #expect(sources.count == 1)
        #expect(sources[0].highlightCount == 2)
        let counts = try repo.fetchCounts()
        #expect(counts == LibraryCounts(all: 2, annotated: 1, unannotated: 1))
        #expect(counts.all == 2)
        #expect(counts.annotated == 1)
        #expect(counts.unannotated == 1)
        let tags = try repo.fetchTagSummaries()
        #expect(tags.map(\.tag.normalizedName).sorted() == ["macos", "swift"])
    }

    @Test("Update highlight, rename source, merge two sources, and cascade delete")
    func editAndMergeSources() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let sA = CapturedSource(
            kind: .pdf,
            title: "Old.pdf",
            url: nil,
            filePath: "/a.pdf",
            appName: "Skim",
            appBundleID: "skim",
            canonicalKey: "file:/a.pdf"
        )
        let sB = CapturedSource(
            kind: .pdf,
            title: "New.pdf",
            url: nil,
            filePath: "/b.pdf",
            appName: "Skim",
            appBundleID: "skim",
            canonicalKey: "file:/b.pdf"
        )

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "QA", source: sA, capturedAt: Date()),
            note: "",
            tagNames: ["t1"]
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "QB", source: sB, capturedAt: Date()),
            note: "",
            tagNames: ["t2"]
        )

        let updated = try repo.updateHighlight(id: hA.id, quote: "QA-edited", note: "NoteA", tagNames: ["t3"])
        #expect(updated.highlight.quote == "QA-edited")
        #expect(updated.tags.map(\.normalizedName) == ["t3"])

        try repo.renameSource(id: hB.source.id, newTitle: "Renamed.pdf")
        try repo.mergeSources(from: hA.source.id, into: hB.source.id)

        let sources = try repo.fetchSourceSummaries()
        #expect(sources.count == 1)
        #expect(sources[0].source.title == "Renamed.pdf")
        #expect(sources[0].highlightCount == 2)

        try repo.deleteSource(id: hB.source.id)
        #expect(try repo.fetchCounts().all == 0)
    }

    @Test("Filters, single fetch, recent highlights, and tag normalization with orphan cleanup")
    func filtersRecentAndTagLifecycle() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(
            kind: .web,
            title: "Article 1",
            url: "https://example.com/1",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/1"
        )
        let s2 = CapturedSource(
            kind: .app,
            title: "Notes",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Notes"
        )

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: ["  #Swift ", "swift", "", "###", "Design"]
        )
        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "Second", source: s2, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "Annotated",
            tagNames: ["design"]
        )
        let h3 = try repo.saveCaptured(
            CapturedPayload(quote: "Third", source: s1, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "   ",
            tagNames: []
        )

        #expect(try repo.fetchHighlight(id: h2.id)?.highlight.quote == "Second")
        #expect(try repo.fetchHighlight(id: UUID()) == nil)

        let all = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(all.map(\.id) == [h3.id, h2.id, h1.id])

        let unannotated = try repo.fetchHighlights(filter: .unannotated, searchQuery: "")
        #expect(Set(unannotated.map(\.id)) == Set([h1.id, h3.id]))

        let annotated = try repo.fetchHighlights(filter: .annotated, searchQuery: "")
        #expect(annotated.map(\.id) == [h2.id])

        let bySource = try repo.fetchHighlights(filter: .source(h1.source.id), searchQuery: "")
        #expect(bySource.map(\.id) == [h3.id, h1.id])

        let designTag = try #require(h1.tags.first(where: { $0.normalizedName == "design" }))
        let byTag = try repo.fetchHighlights(filter: .tag(designTag.id), searchQuery: "")
        #expect(byTag.map(\.id) == [h2.id, h1.id])

        let recent = try repo.fetchRecentHighlights(limit: 2)
        #expect(recent.map(\.id) == [h3.id, h2.id])
        #expect(try repo.fetchRecentHighlights(limit: 0).isEmpty)

        // Delete h1 -> "swift" tag becomes orphan and must be cleaned up, while "design" stays for h2
        try repo.deleteHighlight(id: h1.id)
        #expect(try repo.fetchHighlight(id: h1.id) == nil)
        let remainingTags = try repo.fetchTagSummaries()
        #expect(remainingTags.map(\.tag.normalizedName) == ["design"])
        #expect(remainingTags[0].highlightCount == 1)

        // Delete s2 -> cascades h2 and cleans up orphan "design" tag
        try repo.deleteSource(id: h2.source.id)
        #expect(try repo.fetchTagSummaries().isEmpty)
    }

    @Test("Metadata updates, self-merge safety, and FTS5 sync across all write operations")
    func metadataSelfMergeAndFTSSync() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(
            kind: .web,
            title: "Original Title",
            url: "https://old.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://old.example.com"
        )
        let s2 = CapturedSource(
            kind: .web,
            title: "Target Title",
            url: "https://target.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://target.example.com"
        )

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "Alpha quote", source: s1, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "Initial note",
            tagNames: []
        )
        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "Beta quote", source: s2, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )

        func ftsRow(for id: UUID) throws -> (quote: String, note: String, sourceTitle: String)? {
            try db.dbWriter.read { db in
                try Row.fetchOne(
                    db,
                    sql: "SELECT quote, note, source_title FROM highlights_fts WHERE highlight_id = ?",
                    arguments: [id.uuidString]
                ).map { ($0["quote"], $0["note"], $0["source_title"]) }
            }
        }

        let initialFTS = try #require(try ftsRow(for: h1.id))
        #expect(initialFTS.quote == "Alpha quote")
        #expect(initialFTS.note == "Initial note")
        #expect(initialFTS.sourceTitle == "Original Title")

        // updateHighlight refreshes FTS quote and note
        _ = try repo.updateHighlight(id: h1.id, quote: "Alpha edited", note: "Updated note", tagNames: [])
        let editedFTS = try #require(try ftsRow(for: h1.id))
        #expect(editedFTS.quote == "Alpha edited")
        #expect(editedFTS.note == "Updated note")
        #expect(editedFTS.sourceTitle == "Original Title")

        // renameSource refreshes FTS source_title
        try repo.renameSource(id: h1.source.id, newTitle: "Renamed Title")
        #expect(try ftsRow(for: h1.id)?.sourceTitle == "Renamed Title")

        // updateSourceMetadata updates fields and refreshes FTS source_title
        try repo.updateSourceMetadata(
            id: h1.source.id,
            title: "Edited Metadata Title",
            url: "https://new.example.com",
            filePath: "/tmp/file.pdf"
        )
        let refreshedH1 = try #require(try repo.fetchHighlight(id: h1.id))
        #expect(refreshedH1.source.title == "Edited Metadata Title")
        #expect(refreshedH1.source.url == "https://new.example.com")
        #expect(refreshedH1.source.filePath == "/tmp/file.pdf")
        #expect(try ftsRow(for: h1.id)?.sourceTitle == "Edited Metadata Title")

        // Merging a source into itself must be a safe no-op
        try repo.mergeSources(from: h1.source.id, into: h1.source.id)
        #expect(try repo.fetchHighlight(id: h1.id) != nil)
        #expect(try repo.fetchSourceSummaries().count == 2)

        // Merging s1 into s2 updates FTS source_title of migrated highlights
        try repo.mergeSources(from: h1.source.id, into: h2.source.id)
        #expect(try ftsRow(for: h1.id)?.sourceTitle == "Target Title")

        // Deleting a highlight removes its FTS row
        try repo.deleteHighlight(id: h1.id)
        #expect(try ftsRow(for: h1.id) == nil)
        #expect(try ftsRow(for: h2.id) != nil)

        // Deleting a source removes remaining FTS rows
        try repo.deleteSource(id: h2.source.id)
        #expect(try ftsRow(for: h2.id) == nil)
    }

    @Test("On-disk database creates parent directory, enables WAL and foreign keys, and persists data")
    func onDiskDatabaseSetup() throws {
        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("JustHighlightsTests-\(UUID().uuidString)", isDirectory: true)
        let dbURL = baseDir
            .appendingPathComponent("nested", isDirectory: true)
            .appendingPathComponent("library.sqlite")
        defer { try? FileManager.default.removeItem(at: baseDir) }

        do {
            let db = try DatabaseManager.openOnDisk(at: dbURL)
            let (journalMode, foreignKeys) = try db.dbWriter.read { db -> (String, Int) in
                let mode = try String.fetchOne(db, sql: "PRAGMA journal_mode") ?? ""
                let fk = try Int.fetchOne(db, sql: "PRAGMA foreign_keys") ?? 0
                return (mode, fk)
            }
            #expect(journalMode.lowercased() == "wal")
            #expect(foreignKeys == 1)

            let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
            let src = CapturedSource(
                kind: .app,
                title: "Disk Test",
                url: nil,
                filePath: nil,
                appName: "TextEdit",
                appBundleID: "com.apple.TextEdit",
                canonicalKey: "app:com.apple.TextEdit:Disk Test"
            )
            _ = try repo.saveCaptured(
                CapturedPayload(quote: "Persisted quote", source: src, capturedAt: Date(timeIntervalSince1970: 50)),
                note: "Persisted note",
                tagNames: ["disk"]
            )
        }

        // Reopen and verify persistence
        let reopened = try DatabaseManager.openOnDisk(at: dbURL)
        let repo = SQLiteHighlightRepository(dbWriter: reopened.dbWriter)
        let counts = try repo.fetchCounts()
        #expect(counts == LibraryCounts(all: 1, annotated: 1, unannotated: 0))
        #expect(counts.all == 1)
        #expect(counts.annotated == 1)
        #expect(counts.unannotated == 0)
    }

    @Test("Empty counts, default database URL, and not-found errors behave deterministically")
    func emptyCountsDefaultPathAndErrors() throws {
        let defaultURL = try DatabaseManager.defaultDatabaseURL()
        #expect(defaultURL.path(percentEncoded: false).hasSuffix("/Library/Application Support/JustHighlights/library.sqlite"))

        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let counts = try repo.fetchCounts()
        #expect(counts == .zero)
        #expect(counts.all == 0)
        #expect(counts.annotated == 0)
        #expect(counts.unannotated == 0)

        let missingHighlightID = UUID()
        #expect(throws: StorageError.highlightNotFound(missingHighlightID)) {
            _ = try repo.updateHighlight(id: missingHighlightID, quote: "Q", note: "", tagNames: [])
        }

        let missingSourceID = UUID()
        #expect(throws: StorageError.sourceNotFound(missingSourceID)) {
            try repo.renameSource(id: missingSourceID, newTitle: "New")
        }
        #expect(throws: StorageError.sourceNotFound(missingSourceID)) {
            try repo.updateSourceMetadata(id: missingSourceID, title: "New", url: nil, filePath: nil)
        }
        #expect(throws: StorageError.sourceNotFound(missingSourceID)) {
            try repo.mergeSources(from: missingSourceID, into: missingSourceID)
        }
    }

    @Test("deleteHighlights removes same-source and cross-source highlights, syncs FTS5, cleans orphan tags, keeps sources, and is idempotent")
    func batchDeleteHighlightsTransactionsFTSAndOrphanTags() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let s1 = CapturedSource(
            kind: .web,
            title: "Source One",
            url: "https://one.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://one.example.com"
        )
        let s2 = CapturedSource(
            kind: .pdf,
            title: "Source Two",
            url: nil,
            filePath: "/tmp/two.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/two.pdf"
        )

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "One alpha", source: s1, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "note 1",
            tagNames: ["orphan-a", "shared"]
        )
        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "One beta", source: s1, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: ["orphan-b"]
        )
        let h3 = try repo.saveCaptured(
            CapturedPayload(quote: "Two gamma", source: s2, capturedAt: Date(timeIntervalSince1970: 30)),
            note: "note 3",
            tagNames: ["orphan-c", "shared"]
        )
        let h4 = try repo.saveCaptured(
            CapturedPayload(quote: "Two delta", source: s2, capturedAt: Date(timeIntervalSince1970: 40)),
            note: "",
            tagNames: ["shared", "survivor"]
        )

        // Empty set is a safe no-op
        try repo.deleteHighlights(ids: [])
        #expect(try repo.fetchCounts().all == 4)

        // Delete h1, h2 (all of s1), h3 (part of s2), plus a nonexistent UUID
        try repo.deleteHighlights(ids: [h1.id, h2.id, h3.id, UUID()])

        #expect(try repo.fetchHighlight(id: h1.id) == nil)
        #expect(try repo.fetchHighlight(id: h2.id) == nil)
        #expect(try repo.fetchHighlight(id: h3.id) == nil)
        #expect(try repo.fetchHighlight(id: h4.id)?.id == h4.id)
        #expect(try repo.fetchCounts() == LibraryCounts(all: 1, annotated: 0, unannotated: 1))

        // Both sources stay present (s1 now has highlightCount == 0)
        let sourceSummaries = try repo.fetchSourceSummaries()
        #expect(sourceSummaries.count == 2)
        #expect(sourceSummaries.first(where: { $0.id == h1.source.id })?.highlightCount == 0)
        #expect(sourceSummaries.first(where: { $0.id == h4.source.id })?.highlightCount == 1)

        // Orphan tags removed; shared and survivor tags preserved
        let remainingTags = try repo.fetchTagSummaries()
        #expect(Set(remainingTags.map(\.tag.normalizedName)) == Set(["shared", "survivor"]))
        #expect(remainingTags.first(where: { $0.tag.normalizedName == "shared" })?.highlightCount == 1)

        // FTS5 rows cleared for deleted highlights and preserved for h4
        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == Set([h4.id.uuidString]))
    }

    @Test("deleteHighlights chunks batches larger than 500 IDs cleanly in one transaction")
    func batchDeleteHighlightsChunksOver500IDs() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let src = CapturedSource(
            kind: .app,
            title: "Bulk Source",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Bulk Source"
        )

        var savedIDs: [UUID] = []
        savedIDs.reserveCapacity(505)
        for index in 0..<505 {
            let saved = try repo.saveCaptured(
                CapturedPayload(
                    quote: "Quote \(index)",
                    source: src,
                    capturedAt: Date(timeIntervalSince1970: TimeInterval(index))
                ),
                note: "",
                tagNames: []
            )
            savedIDs.append(saved.id)
        }

        let idsToDelete = Set(savedIDs.prefix(503))
        let expectedRemaining = Set(savedIDs.suffix(2))

        try repo.deleteHighlights(ids: idsToDelete)

        let remaining = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(Set(remaining.map(\.id)) == expectedRemaining)

        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == Set(expectedRemaining.map(\.uuidString)))
    }

    @Test("fetchHighlights supports multi-source filter, empty sources, search combination, and HighlightFilter helpers")
    func fetchHighlightsSupportsMultiSourceFilterAndEmptySources() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Source A",
            url: "https://a.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://a.example.com"
        )
        let sB = CapturedSource(
            kind: .web,
            title: "Source B",
            url: "https://b.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://b.example.com"
        )
        let sC = CapturedSource(
            kind: .web,
            title: "Source C",
            url: "https://c.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://c.example.com"
        )

        let hA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Alpha sharedkeyword entry", source: sA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "Beta unique entry", source: sB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )
        let hC = try repo.saveCaptured(
            CapturedPayload(quote: "Gamma sharedkeyword entry", source: sC, capturedAt: Date(timeIntervalSince1970: 250)),
            note: "",
            tagNames: []
        )
        let hA2 = try repo.saveCaptured(
            CapturedPayload(quote: "Alpha newer entry", source: sA, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        let aID = hA1.source.id
        let bID = hB.source.id
        let cID = hC.source.id

        #expect(HighlightFilter.forSources([]) == .all)
        #expect(HighlightFilter.forSources([aID]) == .source(aID))
        #expect(HighlightFilter.forSources([aID, bID]) == .sources([aID, bID]))

        #expect(HighlightFilter.all.selectedSourceIDs.isEmpty)
        #expect(HighlightFilter.unannotated.selectedSourceIDs.isEmpty)
        #expect(HighlightFilter.tag(UUID()).selectedSourceIDs.isEmpty)
        #expect(HighlightFilter.source(aID).selectedSourceIDs == [aID])
        #expect(HighlightFilter.sources([aID, bID]).selectedSourceIDs == [aID, bID])
        #expect(HighlightFilter.sources([]).selectedSourceIDs.isEmpty)

        // Multi-source union returns A and B highlights ordered by created_at DESC, id DESC
        let abHighlights = try repo.fetchHighlights(filter: .sources([aID, bID]), searchQuery: "")
        #expect(abHighlights.map(\.id) == [hA2.id, hB.id, hA1.id])

        // Single-element .sources([cID]) also works cleanly
        let singleViaSources = try repo.fetchHighlights(filter: .sources([cID]), searchQuery: "")
        #expect(singleViaSources.map(\.id) == [hC.id])

        // Multi-source combined with FTS5 search excludes matches from C
        let searched = try repo.fetchHighlights(filter: .sources([aID, bID]), searchQuery: "sharedkeyword")
        #expect(searched.map(\.id) == [hA1.id])

        // Empty .sources([]) unifies with .all and returns all highlights
        #expect(HighlightFilter.sources([]) == .all)
        let emptySourcesResult = try repo.fetchHighlights(filter: .sources([]), searchQuery: "")
        #expect(emptySourcesResult.map(\.id) == [hA2.id, hC.id, hB.id, hA1.id])
    }

    @Test("HighlightFilter orthogonal helpers and SQLite 3D intersection queries")
    func highlightFilterOrthogonalHelpersAndSQLite3DQueries() throws {
        let src1 = UUID()
        let src2 = UUID()
        let tag1 = UUID()
        let tag2 = UUID()

        // Base states and accessors
        let allFilter = HighlightFilter.all
        #expect(allFilter == HighlightFilter())
        #expect(allFilter.annotationScope == .all)
        #expect(allFilter.sourceIDs.isEmpty)
        #expect(allFilter.tagIDs.isEmpty)
        #expect(allFilter.selectedSourceIDs.isEmpty)
        #expect(allFilter.selectedTagIDs.isEmpty)
        #expect(allFilter.isAll)
        #expect(!allFilter.hasActiveFilters)

        let unannotatedFilter = HighlightFilter.unannotated
        #expect(unannotatedFilter.annotationScope == .unannotated)
        #expect(!unannotatedFilter.isAll)
        #expect(unannotatedFilter.hasActiveFilters)

        let annotatedFilter = HighlightFilter.annotated
        #expect(annotatedFilter.annotationScope == .annotated)
        #expect(annotatedFilter.selectedSourceIDs.isEmpty)
        #expect(annotatedFilter.selectedTagIDs.isEmpty)
        #expect(!annotatedFilter.isAll)
        #expect(annotatedFilter.hasActiveFilters)
        #expect(HighlightFilter.all.togglingAnnotated() == .annotated)
        #expect(HighlightFilter.annotated.togglingAnnotated() == .all)

        #expect(HighlightFilter.sources([]) == .all)
        #expect(HighlightFilter.forSources([]) == .all)
        #expect(HighlightFilter.tags([]) == .all)
        #expect(HighlightFilter.source(src1) == HighlightFilter(sourceIDs: [src1]))
        #expect(HighlightFilter.sources([src1, src2]) == HighlightFilter(sourceIDs: [src1, src2]))
        #expect(HighlightFilter.forSources([src1, src2]) == HighlightFilter(sourceIDs: [src1, src2]))
        #expect(HighlightFilter.tag(tag1) == HighlightFilter(tagIDs: [tag1]))
        #expect(HighlightFilter.tags([tag1, tag2]) == HighlightFilter(tagIDs: [tag1, tag2]))

        // Pure orthogonal transforms preserve other dimensions
        let composed = HighlightFilter.all
            .togglingUnannotated()
            .settingSources([src1, src2])
            .togglingTag(tag1)
            .togglingTag(tag2)
        #expect(composed.annotationScope == .unannotated)
        #expect(composed.sourceIDs == [src1, src2])
        #expect(composed.selectedSourceIDs == [src1, src2])
        #expect(composed.tagIDs == [tag1, tag2])
        #expect(composed.selectedTagIDs == [tag1, tag2])
        #expect(!composed.isAll)
        #expect(composed.hasActiveFilters)

        let afterToggleUnannotatedOff = composed.togglingUnannotated()
        #expect(afterToggleUnannotatedOff.annotationScope == .all)
        #expect(afterToggleUnannotatedOff.sourceIDs == [src1, src2])
        #expect(afterToggleUnannotatedOff.tagIDs == [tag1, tag2])

        // Direct .unannotated -> .annotated switch preserves sourceIDs and tagIDs
        let switchedToAnnotated = composed.togglingAnnotated()
        #expect(switchedToAnnotated.annotationScope == .annotated)
        #expect(switchedToAnnotated.sourceIDs == [src1, src2])
        #expect(switchedToAnnotated.tagIDs == [tag1, tag2])
        #expect(!switchedToAnnotated.isAll)
        #expect(switchedToAnnotated.hasActiveFilters)

        // Toggling .annotated off returns to .all while preserving sourceIDs and tagIDs
        let afterToggleAnnotatedOff = switchedToAnnotated.togglingAnnotated()
        #expect(afterToggleAnnotatedOff.annotationScope == .all)
        #expect(afterToggleAnnotatedOff.sourceIDs == [src1, src2])
        #expect(afterToggleAnnotatedOff.tagIDs == [tag1, tag2])

        // Direct .annotated -> .unannotated switch preserves sourceIDs and tagIDs
        let switchedBackToUnannotated = switchedToAnnotated.togglingUnannotated()
        #expect(switchedBackToUnannotated.annotationScope == .unannotated)
        #expect(switchedBackToUnannotated.sourceIDs == [src1, src2])
        #expect(switchedBackToUnannotated.tagIDs == [tag1, tag2])

        let afterClearAnnotatedScope = switchedToAnnotated.clearingAnnotationScope()
        #expect(afterClearAnnotatedScope.annotationScope == .all)
        #expect(afterClearAnnotatedScope.sourceIDs == [src1, src2])
        #expect(afterClearAnnotatedScope.tagIDs == [tag1, tag2])

        let afterClearScope = composed.clearingAnnotationScope()
        #expect(afterClearScope.annotationScope == .all)
        #expect(afterClearScope.sourceIDs == [src1, src2])
        #expect(afterClearScope.tagIDs == [tag1, tag2])

        let afterClearSources = composed.clearingSources()
        #expect(afterClearSources.annotationScope == .unannotated)
        #expect(afterClearSources.sourceIDs.isEmpty)
        #expect(afterClearSources.tagIDs == [tag1, tag2])

        let afterToggleTag1Off = composed.togglingTag(tag1)
        #expect(afterToggleTag1Off.annotationScope == .unannotated)
        #expect(afterToggleTag1Off.sourceIDs == [src1, src2])
        #expect(afterToggleTag1Off.tagIDs == [tag2])

        let afterClearTags = composed.clearingTags()
        #expect(afterClearTags.annotationScope == .unannotated)
        #expect(afterClearTags.sourceIDs == [src1, src2])
        #expect(afterClearTags.tagIDs.isEmpty)

        let backToAll = composed
            .clearingAnnotationScope()
            .clearingSources()
            .clearingTags()
        #expect(backToAll == .all)
        #expect(backToAll.isAll)
        #expect(!backToAll.hasActiveFilters)

        // SQLite 3D intersection queries across 3 sources, 3 tags, annotated/unannotated, English + CJK
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Source A",
            url: "https://a.3d.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://a.3d.example.com"
        )
        let sB = CapturedSource(
            kind: .pdf,
            title: "Source B",
            url: nil,
            filePath: "/tmp/b-3d.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/b-3d.pdf"
        )
        let sC = CapturedSource(
            kind: .app,
            title: "Source C",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Source C"
        )

        let hA_both_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 architecture", source: sA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: ["#AI", "#paper"]
        )
        let hA_onlyAI_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 partial AI", source: sA, capturedAt: Date(timeIntervalSince1970: 110)),
            note: "",
            tagNames: ["#AI"]
        )
        let hA_onlyPaper_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 partial paper", source: sA, capturedAt: Date(timeIntervalSince1970: 120)),
            note: "",
            tagNames: ["#paper"]
        )
        let hA_both_annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 annotated", source: sA, capturedAt: Date(timeIntervalSince1970: 130)),
            note: "Important takeaway",
            tagNames: ["#AI", "#paper"]
        )
        let hB_both_unannotated_en = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer attention paper notes", source: sB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: " \t\n\r ",
            tagNames: ["#AI", "#paper", "#swift"]
        )
        let hB_both_unannotated_cjk = try repo.saveCaptured(
            CapturedPayload(quote: "智能检索系统设计", source: sB, capturedAt: Date(timeIntervalSince1970: 210)),
            note: "",
            tagNames: ["#AI", "#paper"]
        )
        let hB_onlySwift_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Swift concurrency guide", source: sB, capturedAt: Date(timeIntervalSince1970: 220)),
            note: "",
            tagNames: ["#swift"]
        )
        let hC_both_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 from source C", source: sC, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: ["#AI", "#paper"]
        )

        let aID = hA_both_unannotated.source.id
        let bID = hB_both_unannotated_en.source.id
        let cID = hC_both_unannotated.source.id

        let tagSummaries = try repo.fetchTagSummaries()
        let aiTagID = try #require(tagSummaries.first(where: { $0.tag.normalizedName == "ai" })?.id)
        let paperTagID = try #require(tagSummaries.first(where: { $0.tag.normalizedName == "paper" })?.id)
        let swiftTagID = try #require(tagSummaries.first(where: { $0.tag.normalizedName == "swift" })?.id)

        // Single source + single tag
        let singleSourceSingleTag = try repo.fetchHighlights(
            filter: HighlightFilter(sourceIDs: [aID], tagIDs: [aiTagID]),
            searchQuery: ""
        )
        #expect(singleSourceSingleTag.map(\.id) == [
            hA_both_annotated.id,
            hA_onlyAI_unannotated.id,
            hA_both_unannotated.id
        ])

        // Multi-source OR + single tag
        let multiSourceSingleTag = try repo.fetchHighlights(
            filter: HighlightFilter(sourceIDs: [aID, bID], tagIDs: [paperTagID]),
            searchQuery: ""
        )
        #expect(multiSourceSingleTag.map(\.id) == [
            hB_both_unannotated_cjk.id,
            hB_both_unannotated_en.id,
            hA_both_annotated.id,
            hA_onlyPaper_unannotated.id,
            hA_both_unannotated.id
        ])

        // Multi-tag AND excludes partial-tag matches (#AI only or #paper only)
        let multiTagAND = try repo.fetchHighlights(
            filter: .tags([aiTagID, paperTagID]),
            searchQuery: ""
        )
        #expect(multiTagAND.map(\.id) == [
            hC_both_unannotated.id,
            hB_both_unannotated_cjk.id,
            hB_both_unannotated_en.id,
            hA_both_annotated.id,
            hA_both_unannotated.id
        ])
        #expect(!multiTagAND.map(\.id).contains(hA_onlyAI_unannotated.id))
        #expect(!multiTagAND.map(\.id).contains(hA_onlyPaper_unannotated.id))
        #expect(!multiTagAND.map(\.id).contains(hB_onlySwift_unannotated.id))

        // Three-tag AND narrows strictly to highlights having all 3 tags
        let tripleTagAND = try repo.fetchHighlights(
            filter: .tags([aiTagID, paperTagID, swiftTagID]),
            searchQuery: ""
        )
        #expect(tripleTagAND.map(\.id) == [hB_both_unannotated_en.id])

        // Full 3D intersection: unannotated + multi-source OR (sA, sB) + multi-tag AND (#AI, #paper)
        let full3DFilter = HighlightFilter(
            annotationScope: .unannotated,
            sourceIDs: [aID, bID],
            tagIDs: [aiTagID, paperTagID]
        )
        let full3D = try repo.fetchHighlights(filter: full3DFilter, searchQuery: "")
        #expect(full3D.map(\.id) == [
            hB_both_unannotated_cjk.id,
            hB_both_unannotated_en.id,
            hA_both_unannotated.id
        ])
        #expect(!full3D.map(\.id).contains(hA_both_annotated.id))
        #expect(!full3D.map(\.id).contains(hA_onlyAI_unannotated.id))
        #expect(!full3D.map(\.id).contains(hA_onlyPaper_unannotated.id))
        #expect(!full3D.map(\.id).contains(hC_both_unannotated.id))

        // Full 3D intersection + FTS5 (>=3-char English) search
        let full3DFtsEnglish = try repo.fetchHighlights(filter: full3DFilter, searchQuery: "Transformer")
        #expect(full3DFtsEnglish.map(\.id) == [
            hB_both_unannotated_en.id,
            hA_both_unannotated.id
        ])

        // Full 3D intersection + FTS5 (>=3-char CJK) search
        let full3DFtsCJK = try repo.fetchHighlights(filter: full3DFilter, searchQuery: "人工智能")
        #expect(full3DFtsCJK.map(\.id) == [hA_both_unannotated.id])

        // Full 3D intersection + 2-char CJK LIKE search (excludes partial-tag rows, annotated row, and sC)
        let full3DLikeCJK = try repo.fetchHighlights(filter: full3DFilter, searchQuery: "智能")
        #expect(full3DLikeCJK.map(\.id) == [
            hB_both_unannotated_cjk.id,
            hA_both_unannotated.id
        ])

        // Full 3D intersection + combined FTS5 & LIKE search
        let full3DCombined = try repo.fetchHighlights(filter: full3DFilter, searchQuery: "Transformer 智能")
        #expect(full3DCombined.map(\.id) == [hA_both_unannotated.id])

        // Confirm sC is included when selected instead
        let sourceCFilter = HighlightFilter(
            annotationScope: .unannotated,
            sourceIDs: [cID],
            tagIDs: [aiTagID, paperTagID]
        )
        #expect(try repo.fetchHighlights(filter: sourceCFilter, searchQuery: "智能").map(\.id) == [hC_both_unannotated.id])
    }

    @Test("deleteSources deletes multiple sources in one transaction, clears FTS5, prunes orphan tags, and is idempotent")
    func batchDeleteSourcesTransactionsFTSAndOrphanTags() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Alpha Source",
            url: "https://alpha.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://alpha.example.com"
        )
        let sB = CapturedSource(
            kind: .pdf,
            title: "Beta Source",
            url: nil,
            filePath: "/tmp/beta.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/beta.pdf"
        )
        let sC = CapturedSource(
            kind: .app,
            title: "Gamma Source",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Gamma Source"
        )

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "AlphaOnlyPhrase", source: sA, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: ["onlyA", "shared"]
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "BetaOnlyPhrase", source: sB, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: ["onlyB"]
        )
        let hC = try repo.saveCaptured(
            CapturedPayload(quote: "GammaSurvivorPhrase", source: sC, capturedAt: Date(timeIntervalSince1970: 30)),
            note: "Keep",
            tagNames: ["shared"]
        )

        // Empty set is a safe no-op
        try repo.deleteSources(ids: [])
        #expect(try repo.fetchSourceSummaries().count == 3)
        #expect(try repo.fetchCounts().all == 3)

        // Delete A, B, and a nonexistent ID
        try repo.deleteSources(ids: [hA.source.id, hB.source.id, UUID()])

        let remainingSources = try repo.fetchSourceSummaries()
        #expect(remainingSources.map(\.id) == [hC.source.id])

        let remainingHighlights = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(remainingHighlights.map(\.id) == [hC.id])

        let remainingTags = try repo.fetchTagSummaries()
        #expect(remainingTags.map(\.tag.normalizedName) == ["shared"])
        #expect(remainingTags[0].highlightCount == 1)

        // FTS5 search reflects deleted and surviving sources
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaOnlyPhrase").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BetaOnlyPhrase").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "GammaSurvivorPhrase").map(\.id) == [hC.id])

        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == [hC.id.uuidString])
    }

    @Test("deleteSources chunks batches larger than 500 source IDs cleanly in one transaction")
    func batchDeleteSourcesChunksOver500IDs() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        var sourceIDs: [UUID] = []
        var highlightIDs: [UUID] = []
        sourceIDs.reserveCapacity(505)
        highlightIDs.reserveCapacity(505)

        for index in 0..<505 {
            let src = CapturedSource(
                kind: .web,
                title: "Bulk Source \(index)",
                url: "https://bulk.example.com/\(index)",
                filePath: nil,
                appName: "Safari",
                appBundleID: "com.apple.Safari",
                canonicalKey: "web:https://bulk.example.com/\(index)"
            )
            let saved = try repo.saveCaptured(
                CapturedPayload(
                    quote: "BulkSourceToken\(index)",
                    source: src,
                    capturedAt: Date(timeIntervalSince1970: TimeInterval(index))
                ),
                note: "",
                tagNames: []
            )
            sourceIDs.append(saved.source.id)
            highlightIDs.append(saved.id)
        }

        let idsToDelete = Set(sourceIDs.prefix(503))
        let expectedRemainingSourceIDs = Set(sourceIDs.suffix(2))
        let expectedRemainingHighlightIDs = Set(highlightIDs.suffix(2))

        try repo.deleteSources(ids: idsToDelete)

        let remainingSources = try repo.fetchSourceSummaries()
        #expect(Set(remainingSources.map(\.id)) == expectedRemainingSourceIDs)

        let remainingHighlights = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(Set(remainingHighlights.map(\.id)) == expectedRemainingHighlightIDs)

        // Verify FTS finds remaining and excludes deleted
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BulkSourceToken0").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BulkSourceToken502").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BulkSourceToken503").count == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BulkSourceToken504").count == 1)

        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == Set(expectedRemainingHighlightIDs.map(\.uuidString)))
    }

    @Test("mergeSources(from:into:) moves highlights, refreshes FTS5, validates inputs, and rolls back atomically")
    func batchMergeSourcesMovesHighlightsUpdatesFTSAndValidatesInputs() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Alpha Source",
            url: "https://alpha.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://alpha.example.com"
        )
        let sB = CapturedSource(
            kind: .web,
            title: "Beta Source",
            url: "https://beta.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://beta.example.com"
        )
        let sC = CapturedSource(
            kind: .web,
            title: "Gamma Source",
            url: "https://gamma.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://gamma.example.com"
        )

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "firstPassage", source: sA, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: []
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "secondPassage", source: sB, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )
        let hC = try repo.saveCaptured(
            CapturedPayload(quote: "thirdPassage", source: sC, capturedAt: Date(timeIntervalSince1970: 30)),
            note: "",
            tagNames: []
        )

        let aID = hA.source.id
        let bID = hB.source.id
        let cID = hC.source.id
        let missingID = UUID()

        // Atomic rollback: mixing an existing source with a missing source must throw and leave everything untouched
        #expect(throws: StorageError.sourceNotFound(missingID)) {
            try repo.mergeSources(from: [aID, missingID], into: cID)
        }
        #expect(try repo.fetchSourceSummaries().count == 3)
        #expect(try repo.fetchHighlight(id: hA.id)?.source.id == aID)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Alpha Source").map(\.id) == [hA.id])

        // Missing target throws even when from == [missingID] or from == []
        #expect(throws: StorageError.sourceNotFound(missingID)) {
            try repo.mergeSources(from: [missingID], into: missingID)
        }
        #expect(throws: StorageError.sourceNotFound(missingID)) {
            try repo.mergeSources(from: [], into: missingID)
        }

        // Self-only merge and empty-source merge into existing target are safe no-ops
        try repo.mergeSources(from: [cID], into: cID)
        try repo.mergeSources(from: [], into: cID)
        #expect(try repo.fetchSourceSummaries().count == 3)

        // Batch merge {A, B, C} -> C
        try repo.mergeSources(from: [aID, bID, cID], into: cID)

        let summaries = try repo.fetchSourceSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].id == cID)
        #expect(summaries[0].highlightCount == 3)

        let allHighlights = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(Set(allHighlights.map(\.id)) == [hA.id, hB.id, hC.id])
        #expect(allHighlights.allSatisfy { $0.source.id == cID })

        // FTS5 source_title updated for all migrated highlights with no stale rows
        let gammaMatches = try repo.fetchHighlights(filter: .all, searchQuery: "Gamma Source")
        #expect(Set(gammaMatches.map(\.id)) == [hA.id, hB.id, hC.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Alpha Source").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Beta Source").isEmpty)

        let ftsSourceTitles: [String: String] = try db.dbWriter.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT highlight_id, source_title FROM highlights_fts")
            var map: [String: String] = [:]
            for row in rows {
                map[row["highlight_id"]] = row["source_title"]
            }
            return map
        }
        #expect(ftsSourceTitles.count == 3)
        #expect(ftsSourceTitles[hA.id.uuidString] == "Gamma Source")
        #expect(ftsSourceTitles[hB.id.uuidString] == "Gamma Source")
        #expect(ftsSourceTitles[hC.id.uuidString] == "Gamma Source")
    }

    @Test("hasDuplicateHighlight matches same source and quote, isolates different quotes/sources, and clears after deletion")
    func hasDuplicateHighlightMatchesCanonicalKeyAndClearsOnDelete() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sourceA = CapturedSource(
            kind: .web,
            title: "Article A",
            url: "https://example.com/a",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/a"
        )
        let sourceB = CapturedSource(
            kind: .web,
            title: "Article B",
            url: "https://example.com/b",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/b"
        )

        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Shared quote") == false)

        let savedA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Shared quote", source: sourceA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let savedA2 = try repo.saveCaptured(
            CapturedPayload(quote: "Second quote", source: sourceA, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )

        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Shared quote") == true)
        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Second quote") == true)
        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Different quote") == false)
        #expect(try repo.hasDuplicateHighlight(for: sourceB, quote: "Shared quote") == false)

        // Direct single deletion clears duplicate for that quote only
        try repo.deleteHighlight(id: savedA1.id)
        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Shared quote") == false)
        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Second quote") == true)

        // Batch deletion clears remaining highlight
        try repo.deleteHighlights(ids: [savedA2.id])
        #expect(try repo.hasDuplicateHighlight(for: sourceA, quote: "Second quote") == false)
    }

    @Test("LibraryCounts and .annotated scope treat empty and whitespace-only notes as unannotated regardless of tags")
    func libraryCountsAndAnnotatedScopeWhitespaceAndTagSemantics() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        #expect(try repo.fetchCounts() == .zero)

        let src = CapturedSource(
            kind: .web,
            title: "Semantics Article",
            url: "https://semantics.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://semantics.example.com"
        )

        let hEmptyTagged = try repo.saveCaptured(
            CapturedPayload(quote: "Empty note with tags", source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: ["#important", "#tagged"]
        )
        let hSpacesTagged = try repo.saveCaptured(
            CapturedPayload(quote: "Spaces note with tags", source: src, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "   ",
            tagNames: ["#spaces"]
        )
        let hMixedWhitespace = try repo.saveCaptured(
            CapturedPayload(quote: "Mixed whitespace note", source: src, capturedAt: Date(timeIntervalSince1970: 30)),
            note: "\t\n\r ",
            tagNames: []
        )
        let hDirectNote = try repo.saveCaptured(
            CapturedPayload(quote: "Direct note quote", source: src, capturedAt: Date(timeIntervalSince1970: 40)),
            note: "Direct note",
            tagNames: []
        )
        let hPaddedNote = try repo.saveCaptured(
            CapturedPayload(quote: "Padded note quote", source: src, capturedAt: Date(timeIntervalSince1970: 50)),
            note: "  real note\n",
            tagNames: ["#annotated"]
        )

        let counts = try repo.fetchCounts()
        #expect(counts == LibraryCounts(all: 5, annotated: 2, unannotated: 3))
        #expect(counts.annotated + counts.unannotated == counts.all)

        let annotated = try repo.fetchHighlights(filter: .annotated, searchQuery: "")
        #expect(annotated.map(\.id) == [hPaddedNote.id, hDirectNote.id])

        let unannotated = try repo.fetchHighlights(filter: .unannotated, searchQuery: "")
        #expect(unannotated.map(\.id) == [hMixedWhitespace.id, hSpacesTagged.id, hEmptyTagged.id])

        // Transitioning empty -> non-empty and non-empty -> whitespace-only updates counts and scope queries atomically
        _ = try repo.updateHighlight(id: hEmptyTagged.id, quote: hEmptyTagged.highlight.quote, note: "  added note\t", tagNames: ["#important"])
        let afterAddNote = try repo.fetchCounts()
        #expect(afterAddNote == LibraryCounts(all: 5, annotated: 3, unannotated: 2))
        #expect(afterAddNote.annotated + afterAddNote.unannotated == afterAddNote.all)
        #expect(try repo.fetchHighlights(filter: .annotated, searchQuery: "").map(\.id) == [hPaddedNote.id, hDirectNote.id, hEmptyTagged.id])

        _ = try repo.updateHighlight(id: hDirectNote.id, quote: hDirectNote.highlight.quote, note: "\r\n\t ", tagNames: ["#now-unannotated"])
        let afterClearNote = try repo.fetchCounts()
        #expect(afterClearNote == LibraryCounts(all: 5, annotated: 2, unannotated: 3))
        #expect(afterClearNote.annotated + afterClearNote.unannotated == afterClearNote.all)
        #expect(try repo.fetchHighlights(filter: .annotated, searchQuery: "").map(\.id) == [hPaddedNote.id, hEmptyTagged.id])
        #expect(Set(try repo.fetchHighlights(filter: .unannotated, searchQuery: "").map(\.id)) == Set([hDirectNote.id, hMixedWhitespace.id, hSpacesTagged.id]))
    }

    @Test("SQLite 3D intersection with annotated scope, multi-source OR, multi-tag AND, and FTS5/LIKE search")
    func annotatedScope3DIntersectionAndSearch() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Annotated Source A",
            url: "https://a.annotated3d.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://a.annotated3d.example.com"
        )
        let sB = CapturedSource(
            kind: .pdf,
            title: "Annotated Source B",
            url: nil,
            filePath: "/tmp/b-annotated3d.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/b-annotated3d.pdf"
        )
        let sC = CapturedSource(
            kind: .app,
            title: "Annotated Source C",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Annotated Source C"
        )

        let hA_both_annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 architecture", source: sA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "Core architecture insight",
            tagNames: ["#AI", "#paper"]
        )
        let hA_onlyAI_annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 partial AI", source: sA, capturedAt: Date(timeIntervalSince1970: 110)),
            note: "Missing paper tag",
            tagNames: ["#AI"]
        )
        let hA_onlyPaper_annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 partial paper", source: sA, capturedAt: Date(timeIntervalSince1970: 120)),
            note: "Missing AI tag",
            tagNames: ["#paper"]
        )
        let hA_both_unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 unannotated", source: sA, capturedAt: Date(timeIntervalSince1970: 130)),
            note: "",
            tagNames: ["#AI", "#paper"]
        )
        let hB_both_annotated_en = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer attention paper notes", source: sB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "  padded note\n",
            tagNames: ["#AI", "#paper", "#swift"]
        )
        let hB_both_annotated_cjk = try repo.saveCaptured(
            CapturedPayload(quote: "智能检索系统设计", source: sB, capturedAt: Date(timeIntervalSince1970: 210)),
            note: "中文批注",
            tagNames: ["#AI", "#paper"]
        )
        let hB_both_whitespace = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 智能 whitespace", source: sB, capturedAt: Date(timeIntervalSince1970: 220)),
            note: " \t\n\r ",
            tagNames: ["#AI", "#paper"]
        )
        let hC_both_annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Transformer 人工智能 from source C", source: sC, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "Source C insight",
            tagNames: ["#AI", "#paper"]
        )

        let aID = hA_both_annotated.source.id
        let bID = hB_both_annotated_en.source.id
        let cID = hC_both_annotated.source.id

        let tagSummaries = try repo.fetchTagSummaries()
        let aiTagID = try #require(tagSummaries.first(where: { $0.tag.normalizedName == "ai" })?.id)
        let paperTagID = try #require(tagSummaries.first(where: { $0.tag.normalizedName == "paper" })?.id)

        let counts = try repo.fetchCounts()
        #expect(counts == LibraryCounts(all: 8, annotated: 6, unannotated: 2))

        let full3DAnnotatedFilter = HighlightFilter(
            annotationScope: .annotated,
            sourceIDs: [aID, bID],
            tagIDs: [aiTagID, paperTagID]
        )

        // 3D intersection: annotated + (sA OR sB) + (#AI AND #paper)
        let full3D = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "")
        #expect(full3D.map(\.id) == [
            hB_both_annotated_cjk.id,
            hB_both_annotated_en.id,
            hA_both_annotated.id
        ])
        #expect(!full3D.map(\.id).contains(hA_both_unannotated.id))
        #expect(!full3D.map(\.id).contains(hB_both_whitespace.id))
        #expect(!full3D.map(\.id).contains(hA_onlyAI_annotated.id))
        #expect(!full3D.map(\.id).contains(hA_onlyPaper_annotated.id))
        #expect(!full3D.map(\.id).contains(hC_both_annotated.id))

        // FTS5 English (>=3 chars)
        let ftsEnglish = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "Transformer")
        #expect(ftsEnglish.map(\.id) == [
            hB_both_annotated_en.id,
            hA_both_annotated.id
        ])

        // FTS5 CJK (>=3 chars)
        let ftsCJK = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "人工智能")
        #expect(ftsCJK.map(\.id) == [hA_both_annotated.id])

        // LIKE CJK (2 chars)
        let likeCJK = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "智能")
        #expect(likeCJK.map(\.id) == [
            hB_both_annotated_cjk.id,
            hA_both_annotated.id
        ])

        // LIKE short English (2 chars)
        let likeShortEn = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "Tr")
        #expect(likeShortEn.map(\.id) == [
            hB_both_annotated_en.id,
            hA_both_annotated.id
        ])

        // Combined FTS5 + LIKE
        let combined = try repo.fetchHighlights(filter: full3DAnnotatedFilter, searchQuery: "Transformer 智能")
        #expect(combined.map(\.id) == [hA_both_annotated.id])

        // Source C selected instead
        let sourceCAnnotatedFilter = HighlightFilter(
            annotationScope: .annotated,
            sourceIDs: [cID],
            tagIDs: [aiTagID, paperTagID]
        )
        #expect(try repo.fetchHighlights(filter: sourceCAnnotatedFilter, searchQuery: "智能").map(\.id) == [hC_both_annotated.id])
    }
}
