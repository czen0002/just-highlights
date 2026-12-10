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
        #expect(counts.all == 2)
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
        #expect(counts.all == 1)
        #expect(counts.unannotated == 0)
    }

    @Test("Empty counts, default database URL, and not-found errors behave deterministically")
    func emptyCountsDefaultPathAndErrors() throws {
        let defaultURL = try DatabaseManager.defaultDatabaseURL()
        #expect(defaultURL.path(percentEncoded: false).hasSuffix("/Library/Application Support/JustHighlights/library.sqlite"))

        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let counts = try repo.fetchCounts()
        #expect(counts.all == 0)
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
        #expect(try repo.fetchCounts() == (all: 1, unannotated: 1))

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
}
