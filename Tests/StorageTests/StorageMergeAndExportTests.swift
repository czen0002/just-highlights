import Foundation
import GRDB
import Testing
@testable import CoreModel
@testable import Storage

@Suite("Storage Merge Undo & Markdown Export")
struct StorageMergeAndExportTests {
    @Test("Drag merge and snapshot restore round-trip preserves IDs, notes, tags, timestamps, and FTS5")
    func dragMergeAndRestoreRoundTrip() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .pdf, title: "DDIA.pdf", url: nil, filePath: "/ddia.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/ddia.pdf")

        let a = try repo.saveCaptured(CapturedPayload(quote: "AlphaClause", source: src, capturedAt: Date(timeIntervalSince1970: 100)), note: "NoteA", tagNames: ["t1"])
        let b = try repo.saveCaptured(CapturedPayload(quote: "BetaClause", source: src, capturedAt: Date(timeIntervalSince1970: 200)), note: "NoteB", tagNames: ["t2"])

        let (merged, snapshot) = try repo.mergeHighlightsDrag(targetID: b.id, droppedID: a.id)
        #expect(merged.id == b.id)
        #expect(merged.highlight.quote == "BetaClause\n\nAlphaClause")
        #expect(merged.highlight.note == "NoteB\n\nNoteA")
        #expect(Set(merged.tags.map(\.normalizedName)) == ["t1", "t2"])
        #expect(try repo.fetchCounts().all == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaClause").count == 1)

        let restored = try repo.restoreMergeSnapshot(snapshot)
        #expect(restored.count == 2)
        #expect(try repo.fetchCounts().all == 2)
        let restoredA = try #require(try repo.fetchHighlight(id: a.id))
        let restoredB = try #require(try repo.fetchHighlight(id: b.id))
        #expect(restoredA.highlight.quote == "AlphaClause")
        #expect(restoredA.highlight.note == "NoteA")
        #expect(restoredA.highlight.createdAt == a.highlight.createdAt)
        #expect(restoredA.highlight.updatedAt == a.highlight.updatedAt)
        #expect(restoredA.tags.map(\.normalizedName) == ["t1"])
        #expect(restoredB.highlight.quote == "BetaClause")
        #expect(restoredB.highlight.note == "NoteB")
        #expect(restoredB.highlight.createdAt == b.highlight.createdAt)
        #expect(restoredB.highlight.updatedAt == b.highlight.updatedAt)
        #expect(restoredB.tags.map(\.normalizedName) == ["t2"])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaClause").map(\.id) == [a.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BetaClause").map(\.id) == [b.id])

        // Verify FTS5 has exact row count (no ghost rows) and redo merge works identically.
        let ftsCountAfterRestore = try db.dbWriter.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM highlights_fts")
        }
        #expect(ftsCountAfterRestore == 2)

        let (redone, _) = try repo.mergeHighlightsDrag(targetID: b.id, droppedID: a.id)
        #expect(redone.id == b.id)
        #expect(redone.highlight.quote == "BetaClause\n\nAlphaClause")
        #expect(redone.highlight.note == "NoteB\n\nNoteA")
        #expect(Set(redone.tags.map(\.normalizedName)) == ["t1", "t2"])
        let ftsCountAfterRedo = try db.dbWriter.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM highlights_fts")
        }
        #expect(ftsCountAfterRedo == 1)
    }

    @Test("Multi-select merge of 3 highlights uses chronological order and rejects cross-source")
    func multiSelectAndCrossSourceRejection() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(kind: .web, title: "S1", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "S2", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")

        let h3 = try repo.saveCaptured(CapturedPayload(quote: "Third", source: s1, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Second", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])
        let other = try repo.saveCaptured(CapturedPayload(quote: "Other", source: s2, capturedAt: Date(timeIntervalSince1970: 40)), note: "", tagNames: [])

        #expect(throws: MergeError.differentSources) {
            try repo.mergeHighlightsDrag(targetID: h1.id, droppedID: other.id)
        }

        let (merged, snapshot) = try repo.mergeHighlightsSelection(ids: [h3.id, h1.id, h2.id])
        #expect(merged.id == h1.id)
        #expect(merged.highlight.quote == "First\n\nSecond\n\nThird")
        _ = try repo.restoreMergeSnapshot(snapshot)
        #expect(try repo.fetchHighlights(filter: .source(h1.source.id), searchQuery: "").count == 3)
    }

    @Test("ExportService writes collision-free Markdown files for sources with duplicate titles")
    func exportAllCollisionFree() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(kind: .web, title: "README / Guide", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "README / Guide", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")
        _ = try repo.saveCaptured(CapturedPayload(quote: "One", source: s1, capturedAt: Date()), note: "", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Two", source: s2, capturedAt: Date()), note: "", tagNames: [])

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("jh-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let urls = try ExportService.exportAllSources(from: repo, to: tmpDir)
        #expect(urls.count == 2)
        #expect(Set(urls.map(\.lastPathComponent)).count == 2)
        let contents = try urls.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(contents.contains("> One") && contents.contains("> Two"))
    }

    @Test("Merge rejects missing IDs, duplicate IDs, insufficient selection, and cross-source selection without mutating state")
    func mergeValidationErrors() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(kind: .web, title: "S1", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "S2", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "Quote1", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "N1", tagNames: ["t1"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Quote2", source: s2, capturedAt: Date(timeIntervalSince1970: 20)), note: "N2", tagNames: ["t2"])
        let missingID = UUID()

        #expect(throws: MergeError.duplicateHighlightIDs) {
            try repo.mergeHighlightsDrag(targetID: h1.id, droppedID: h1.id)
        }
        #expect(throws: StorageError.highlightNotFound(missingID)) {
            try repo.mergeHighlightsDrag(targetID: missingID, droppedID: h1.id)
        }
        #expect(throws: StorageError.highlightNotFound(missingID)) {
            try repo.mergeHighlightsDrag(targetID: h1.id, droppedID: missingID)
        }

        #expect(throws: MergeError.insufficientHighlights) {
            try repo.mergeHighlightsSelection(ids: [])
        }
        #expect(throws: MergeError.insufficientHighlights) {
            try repo.mergeHighlightsSelection(ids: [h1.id])
        }
        #expect(throws: MergeError.duplicateHighlightIDs) {
            try repo.mergeHighlightsSelection(ids: [h1.id, h1.id])
        }
        #expect(throws: StorageError.highlightNotFound(missingID)) {
            try repo.mergeHighlightsSelection(ids: [h1.id, missingID])
        }
        #expect(throws: MergeError.differentSources) {
            try repo.mergeHighlightsSelection(ids: [h1.id, h2.id])
        }

        #expect(try repo.fetchCounts().all == 2)
        #expect(try repo.fetchHighlight(id: h1.id)?.highlight.quote == "Quote1")
        #expect(try repo.fetchHighlight(id: h2.id)?.highlight.quote == "Quote2")
    }

    @Test("Restoring snapshot after editing merged highlight and deleting a snapshot tag succeeds without FK errors and re-indexes FTS5")
    func restoreAfterEditAndDeletedTag() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .pdf, title: "Systems.pdf", url: nil, filePath: "/systems.pdf", appName: "Preview", appBundleID: "com.apple.Preview", canonicalKey: "file:/systems.pdf")

        let a = try repo.saveCaptured(
            CapturedPayload(quote: "AlphaUniquePhrase", source: src, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "AlphaNoteToken",
            tagNames: ["keep-tag"]
        )
        let b = try repo.saveCaptured(
            CapturedPayload(quote: "BetaUniquePhrase", source: src, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "BetaNoteToken",
            tagNames: ["deleted-tag"]
        )

        let (merged, snapshot) = try repo.mergeHighlightsDrag(targetID: b.id, droppedID: a.id)
        #expect(merged.id == b.id)

        // Edit the merged highlight: change quote/note, drop "deleted-tag" (which orphans & deletes it), add "temp-tag".
        _ = try repo.updateHighlight(
            id: merged.id,
            quote: "EditedMergedPhrase",
            note: "EditedMergedNote",
            tagNames: ["keep-tag", "temp-tag"]
        )
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "EditedMergedPhrase").map(\.id) == [merged.id])

        // Undo merge via snapshot — must not fail with FK error for "deleted-tag".
        let restored = try repo.restoreMergeSnapshot(snapshot)
        #expect(restored.count == 2)
        #expect(try repo.fetchCounts().all == 2)

        let restoredA = try #require(try repo.fetchHighlight(id: a.id))
        let restoredB = try #require(try repo.fetchHighlight(id: b.id))
        #expect(restoredA.highlight == a.highlight)
        #expect(restoredB.highlight == b.highlight)
        #expect(restoredA.tags.map(\.normalizedName) == ["keep-tag"])
        #expect(restoredB.tags.isEmpty)

        // Orphaned "temp-tag" added after merge should be cleaned up.
        #expect(try repo.fetchTagSummaries().map(\.tag.normalizedName) == ["keep-tag"])

        // FTS5 must find each restored highlight individually and no longer match the post-merge edit.
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaUniquePhrase").map(\.id) == [a.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaNoteToken").map(\.id) == [a.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BetaUniquePhrase").map(\.id) == [b.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "BetaNoteToken").map(\.id) == [b.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "EditedMergedPhrase").isEmpty)

        // If the source is deleted externally before an undo, restore throws sourceNotFound cleanly.
        try repo.deleteSource(id: a.source.id)
        #expect(throws: StorageError.sourceNotFound(a.source.id)) {
            _ = try repo.restoreMergeSnapshot(snapshot)
        }
    }

    @Test("ExportService.exportSource writes formatted Markdown for a single source and throws on missing source")
    func exportSingleSourceAndMissingSource() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(
            kind: .web,
            title: "Swift Concurrency Notes",
            url: "https://example.com/concurrency",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/concurrency"
        )

        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "Second quote", source: src, capturedAt: Date(timeIntervalSince1970: 2000)),
            note: "Second note",
            tagNames: ["actors"]
        )
        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "First quote", source: src, capturedAt: Date(timeIntervalSince1970: 1000)),
            note: "First note",
            tagNames: ["swift"]
        )

        let exportDate = Date(timeIntervalSince1970: 1_700_000_000)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("jh-single-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let fileURL = tmpDir.appendingPathComponent("nested/export.md")

        try ExportService.exportSource(h1.source.id, from: repo, to: fileURL, exportedAt: exportDate)

        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let expected = MarkdownExporter.formatSource(
            h2.source,
            highlights: [h1, h2],
            exportedAt: exportDate
        )
        #expect(content == expected)
        #expect(content.contains("title: \"Swift Concurrency Notes\""))
        #expect(content.contains("exported_at: \"2023-11-14T22:13:20Z\""))
        #expect(!content.contains(" · "))
        #expect(content.contains("> First quote\n\n**Note:** First note\n\n`#swift`\n\n---\n\n> Second quote\n\n**Note:** Second note\n\n`#actors`\n"))
        #expect(content.contains("> First quote"))
        #expect(content.contains("> Second quote"))

        let missingSourceID = UUID()
        #expect(throws: StorageError.sourceNotFound(missingSourceID)) {
            try ExportService.exportSource(missingSourceID, from: repo, to: fileURL, exportedAt: exportDate)
        }
    }

    @Test("ExportService.exportAllSources handles empty library and case-colliding unsafe titles")
    func exportAllEmptyAndCaseCollision() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let emptyDir = FileManager.default.temporaryDirectory.appendingPathComponent("jh-empty-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: emptyDir) }
        let emptyURLs = try ExportService.exportAllSources(from: repo, to: emptyDir)
        #expect(emptyURLs.isEmpty)
        #expect(FileManager.default.fileExists(atPath: emptyDir.path(percentEncoded: false)))

        let s1 = CapturedSource(kind: .web, title: "Guide: Part/1", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "guide: part/1", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")
        _ = try repo.saveCaptured(CapturedPayload(quote: "Upper", source: s1, capturedAt: Date(timeIntervalSince1970: 100)), note: "", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Lower", source: s2, capturedAt: Date(timeIntervalSince1970: 200)), note: "", tagNames: [])

        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("jh-case-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: outDir) }
        let urls = try ExportService.exportAllSources(from: repo, to: outDir)
        #expect(urls.count == 2)
        #expect(Set(urls.map { $0.lastPathComponent.lowercased() }).count == 2)
        for url in urls {
            #expect(url.pathExtension == "md")
            #expect(!url.lastPathComponent.contains("/"))
            #expect(!url.lastPathComponent.contains(":"))
        }
        let joined = try urls.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(joined.contains("> Upper") && joined.contains("> Lower"))
    }

    @Test("ExportService.exportSources writes only selected subset with safe deduplicated filenames")
    func exportSourcesWritesOnlySelectedSubsetWithSafeDeduplicatedFileNames() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let sA = CapturedSource(
            kind: .web,
            title: "Same Title",
            url: "https://same-a.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://same-a.example.com"
        )
        let sB = CapturedSource(
            kind: .web,
            title: "Same Title",
            url: "https://same-b.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://same-b.example.com"
        )
        let sC = CapturedSource(
            kind: .web,
            title: "Excluded Title",
            url: "https://excluded.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://excluded.example.com"
        )

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "Quote from A", source: sA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "Quote from B", source: sB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Quote from Excluded C", source: sC, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("jh-subset-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: baseDir) }

        // Empty set returns [] and does not create directory
        let emptyDir = baseDir.appendingPathComponent("empty", isDirectory: true)
        let emptyURLs = try ExportService.exportSources([], from: repo, to: emptyDir)
        #expect(emptyURLs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: emptyDir.path(percentEncoded: false)))

        // Nonexistent IDs only returns [] and does not create directory
        let missingOnlyDir = baseDir.appendingPathComponent("missing-only", isDirectory: true)
        let missingOnlyURLs = try ExportService.exportSources([UUID()], from: repo, to: missingOnlyDir)
        #expect(missingOnlyURLs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: missingOnlyDir.path(percentEncoded: false)))

        // Selected subset {A, B, nonexistent} writes 2 deduplicated .md files and excludes C
        let outDir = baseDir.appendingPathComponent("selected", isDirectory: true)
        let urls = try ExportService.exportSources([hA.source.id, hB.source.id, UUID()], from: repo, to: outDir)
        #expect(urls.count == 2)
        #expect(Set(urls.map { $0.lastPathComponent.lowercased() }).count == 2)
        for url in urls {
            #expect(url.pathExtension == "md")
            #expect(url.deletingLastPathComponent().standardizedFileURL == outDir.standardizedFileURL)
        }

        let fileContents = try urls.map { try String(contentsOf: $0, encoding: .utf8) }
        for content in fileContents {
            #expect(!content.contains("Excluded Title"))
            #expect(!content.contains("Quote from Excluded C"))
        }
        let joined = fileContents.joined(separator: "\n")
        #expect(joined.contains("> Quote from A"))
        #expect(joined.contains("> Quote from B"))
    }
}
