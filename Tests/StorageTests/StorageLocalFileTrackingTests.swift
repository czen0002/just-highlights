import AppLocalization
import Foundation
import GRDB
import os
import Testing
@testable import CoreModel
@testable import Storage

private final class StubLocalFileTracker: LocalFileTracking, Sendable {
    struct State: Sendable {
        var accessiblePaths: Set<String> = []
        var bookmarksByPath: [String: Data] = [:]
        var resolvedByBookmark: [Data: ResolvedLocalFile] = [:]
        var sameFilePairs: Set<String> = []
        var createBookmarkCallCount: Int = 0
        var onResolveBookmark: (@Sendable () -> Void)? = nil
    }

    private let state: OSAllocatedUnfairLock<State>

    init(initialState: State = State()) {
        self.state = OSAllocatedUnfairLock(initialState: initialState)
    }

    var createBookmarkCallCount: Int {
        state.withLock { $0.createBookmarkCallCount }
    }

    func update(_ body: @Sendable (inout State) -> Void) {
        state.withLock { body(&$0) }
    }

    func normalizePath(_ rawPath: String) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = (expanded as NSString).standardizingPath
        guard standardized.hasPrefix("/") else {
            return nil
        }
        return standardized
    }

    func isAccessibleLocalFile(atPath path: String) -> Bool {
        guard let normalized = normalizePath(path) else {
            return false
        }
        return state.withLock { $0.accessiblePaths.contains(normalized) }
    }

    func createBookmark(forPath path: String) -> Data? {
        guard let normalized = normalizePath(path) else {
            return nil
        }
        return state.withLock { state in
            state.createBookmarkCallCount += 1
            guard state.accessiblePaths.contains(normalized) else {
                return nil
            }
            return state.bookmarksByPath[normalized]
        }
    }

    func resolveBookmark(_ data: Data) -> ResolvedLocalFile? {
        let (resolved, hook) = state.withLock { ($0.resolvedByBookmark[data], $0.onResolveBookmark) }
        hook?()
        return resolved
    }

    func isSameFile(pathA: String, pathB: String) -> Bool {
        guard let normA = normalizePath(pathA),
              let normB = normalizePath(pathB) else {
            return false
        }
        if normA == normB {
            return true
        }
        let pairKey = Self.pairKey(normA, normB)
        return state.withLock { $0.sameFilePairs.contains(pairKey) }
    }

    static func pairKey(_ a: String, _ b: String) -> String {
        a < b ? "\(a)||\(b)" : "\(b)||\(a)"
    }
}

@Suite("Storage Local File Tracking")
struct StorageLocalFileTrackingTests {
    private func makeTemporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("JustHighlights-Task2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeTempPDF(in dir: URL, name: String, body: String = "%PDF-1.4\n%sample\n") throws -> URL {
        let fileURL = dir.appendingPathComponent(name, isDirectory: false)
        try Data(body.utf8).write(to: fileURL)
        return fileURL
    }

    private func makePDFCapturedSource(
        path: String,
        title: String,
        appName: String = "Preview",
        appBundleID: String = "com.apple.Preview"
    ) -> CapturedSource {
        CapturedSource(
            kind: .pdf,
            title: title,
            url: nil,
            filePath: path,
            appName: appName,
            appBundleID: appBundleID,
            canonicalKey: URLNormalizer.canonicalKey(
                kind: .pdf,
                url: nil,
                filePath: path,
                appBundleID: appBundleID,
                cleanedTitle: title
            )
        )
    }

    @Test("saveCaptured creates bookmark for new PDF and backfills legacy v1 sources on capture or resolve")
    func saveCapturedCreatesBookmarkAndBackfillsLegacyV1Source() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        // 1. Fresh capture persists non-nil fileBookmark
        let freshPDF = try writeTempPDF(in: tempDir, name: "Fresh.pdf")
        let freshPath = freshPDF.path(percentEncoded: false)
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Fresh quote",
                source: makePDFCapturedSource(path: freshPath, title: "Fresh.pdf"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "",
            tagNames: []
        )
        #expect(saved.source.fileBookmark != nil)
        let fetched = try #require(try repo.fetchHighlight(id: saved.id))
        #expect(fetched.source.fileBookmark == saved.source.fileBookmark)
        let summary = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == saved.source.id }))
        #expect(summary.source.fileBookmark == saved.source.fileBookmark)

        // 2. Legacy v1 source (file_bookmark = NULL) backfills on re-capture
        let legacyCapturePDF = try writeTempPDF(in: tempDir, name: "LegacyCapture.pdf")
        let legacyCapturePath = legacyCapturePDF.path(percentEncoded: false)
        let legacyCaptureID = UUID()
        let legacyCaptureKey = URLNormalizer.canonicalKey(
            kind: .pdf,
            url: nil,
            filePath: legacyCapturePath,
            appBundleID: "com.apple.Preview",
            cleanedTitle: "LegacyCapture.pdf"
        )
        try db.dbWriter.write { database in
            try database.execute(
                sql: """
                INSERT INTO sources (
                    id, kind, canonical_key, title, url, file_path, file_bookmark,
                    app_name, app_bundle_id, created_at, updated_at
                ) VALUES (?, 'pdf', ?, ?, NULL, ?, NULL, 'Preview', 'com.apple.Preview', 100.0, 100.0)
                """,
                arguments: [legacyCaptureID.uuidString, legacyCaptureKey, "LegacyCapture.pdf", legacyCapturePath]
            )
        }

        let recapped = try repo.saveCaptured(
            CapturedPayload(
                quote: "Second highlight",
                source: makePDFCapturedSource(path: legacyCapturePath, title: "LegacyCapture.pdf"),
                capturedAt: Date(timeIntervalSince1970: 100.0)
            ),
            note: "",
            tagNames: []
        )
        #expect(recapped.source.id == legacyCaptureID)
        #expect(recapped.source.fileBookmark != nil)
        let legacyCaptureSummary = try #require(
            try repo.fetchSourceSummaries().first(where: { $0.id == legacyCaptureID })
        )
        #expect(legacyCaptureSummary.source.fileBookmark != nil)

        // 3. Legacy v1 source (file_bookmark = NULL) backfills on resolveLocalFile without mutating updatedAt
        let legacyResolvePDF = try writeTempPDF(in: tempDir, name: "LegacyResolve.pdf")
        let legacyResolvePath = legacyResolvePDF.path(percentEncoded: false)
        let legacyResolveID = UUID()
        let legacyResolveKey = URLNormalizer.canonicalKey(
            kind: .pdf,
            url: nil,
            filePath: legacyResolvePath,
            appBundleID: "com.apple.Preview",
            cleanedTitle: "LegacyResolve.pdf"
        )
        try db.dbWriter.write { database in
            try database.execute(
                sql: """
                INSERT INTO sources (
                    id, kind, canonical_key, title, url, file_path, file_bookmark,
                    app_name, app_bundle_id, created_at, updated_at
                ) VALUES (?, 'pdf', ?, ?, NULL, ?, NULL, 'Preview', 'com.apple.Preview', 200.0, 250.0)
                """,
                arguments: [legacyResolveID.uuidString, legacyResolveKey, "LegacyResolve.pdf", legacyResolvePath]
            )
        }

        let resolution = try repo.resolveLocalFile(sourceID: legacyResolveID)
        guard case .available(let resolvedPath) = resolution else {
            Issue.record("Expected .available, got \(resolution)")
            return
        }
        #expect(LiveLocalFileTracker().isSameFile(pathA: resolvedPath, pathB: legacyResolvePath))

        let legacyResolveSummary = try #require(
            try repo.fetchSourceSummaries().first(where: { $0.id == legacyResolveID })
        )
        #expect(legacyResolveSummary.source.fileBookmark != nil)
        #expect(legacyResolveSummary.source.updatedAt == Date(timeIntervalSince1970: 250.0))
    }

    @Test("resolveLocalFile tracks real moved and renamed PDF while preserving title and highlights")
    func resolveLocalFileTracksRealMovedAndRenamedPDFPreservingTitle() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        let originalURL = try writeTempPDF(in: tempDir, name: "OriginalPaper.pdf")
        let originalPath = originalURL.path(percentEncoded: false)
        let originalUpdatedAt = Date(timeIntervalSince1970: 1_700_000_100)

        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Core theorem",
                source: makePDFCapturedSource(path: originalPath, title: "Custom Title"),
                capturedAt: originalUpdatedAt
            ),
            note: "Keep this note",
            tagNames: ["math"]
        )

        let movedDir = tempDir.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let movedURL = movedDir.appendingPathComponent("RenamedPaper.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)
        let movedPath = movedURL.path(percentEncoded: false)

        let resolution = try repo.resolveLocalFile(sourceID: saved.source.id)
        guard case .relocated(let oldPath, let newPath) = resolution else {
            Issue.record("Expected .relocated, got \(resolution)")
            return
        }
        #expect(oldPath == tracker.normalizePath(originalPath))
        #expect(tracker.isSameFile(pathA: newPath, pathB: movedPath))

        let summaries = try repo.fetchSourceSummaries()
        #expect(summaries.count == 1)
        let updatedSource = summaries[0].source
        #expect(updatedSource.id == saved.source.id)
        #expect(updatedSource.title == "Custom Title")
        #expect(updatedSource.filePath == newPath)
        #expect(updatedSource.canonicalKey == "file:\(newPath)")
        #expect(updatedSource.updatedAt == originalUpdatedAt)

        let fetched = try #require(try repo.fetchHighlight(id: saved.id))
        #expect(fetched.highlight.quote == "Core theorem")
        #expect(fetched.highlight.note == "Keep this note")
        #expect(fetched.tags.map(\.normalizedName) == ["math"])

        let secondResolution = try repo.resolveLocalFile(sourceID: saved.source.id)
        #expect(secondResolution == .available(path: newPath))
    }

    @Test("saveCaptured after moving and renaming PDF merges into existing source and preserves title")
    func saveCapturedAfterMoveAndRenameMergesIntoExistingSourcePreservingTitle() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        // Add an unrelated live PDF so fast-filter skips it cleanly
        let unrelatedURL = try writeTempPDF(in: tempDir, name: "UnrelatedLive.pdf")
        let unrelatedSaved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Unrelated quote",
                source: makePDFCapturedSource(path: unrelatedURL.path(percentEncoded: false), title: "Unrelated Book"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_050)
            ),
            note: "",
            tagNames: []
        )

        let originalURL = try writeTempPDF(in: tempDir, name: "BookV1.pdf")
        let first = try repo.saveCaptured(
            CapturedPayload(
                quote: "Chapter 1 highlight",
                source: makePDFCapturedSource(path: originalURL.path(percentEncoded: false), title: "Original Book"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "",
            tagNames: []
        )

        let movedDir = tempDir.appendingPathComponent("Sorted", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let movedURL = movedDir.appendingPathComponent("BookV2_Renamed.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)
        let movedPath = movedURL.path(percentEncoded: false)
        let expectedMovedPath = try #require(tracker.normalizePath(movedPath))

        let second = try repo.saveCaptured(
            CapturedPayload(
                quote: "Chapter 2 highlight",
                source: makePDFCapturedSource(path: movedPath, title: "BookV2_Renamed.pdf"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_200)
            ),
            note: "After move",
            tagNames: []
        )

        #expect(second.source.id == first.source.id)
        #expect(second.source.title == "Original Book")
        #expect(second.source.filePath == expectedMovedPath)
        #expect(second.source.canonicalKey == "file:\(expectedMovedPath)")
        #expect(second.source.fileBookmark != nil)
        #expect(second.source.createdAt == first.source.createdAt)
        #expect(second.source.updatedAt == Date(timeIntervalSince1970: 1_700_000_200))

        let summaries = try repo.fetchSourceSummaries()
        #expect(summaries.count == 2)
        let mergedSummary = try #require(summaries.first(where: { $0.id == first.source.id }))
        #expect(mergedSummary.highlightCount == 2)
        #expect(mergedSummary.source.title == "Original Book")

        let unrelatedSummary = try #require(summaries.first(where: { $0.id == unrelatedSaved.source.id }))
        #expect(unrelatedSummary.highlightCount == 1)
        #expect(unrelatedSummary.source.title == "Unrelated Book")
    }

    @Test("resolveLocalFile handles atomic save-and-replace at same path and refreshes bookmark without mutating updatedAt")
    func resolveLocalFileHandlesAtomicSaveReplaceAtSamePath() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        let pdfURL = try writeTempPDF(in: tempDir, name: "Atomic.pdf", body: "%PDF-1.4\n%v1\n")
        let pdfPath = pdfURL.path(percentEncoded: false)
        let normalizedPDFPath = try #require(tracker.normalizePath(pdfPath))
        let capturedAt = Date(timeIntervalSince1970: 1_700_000_300)

        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Atomic quote",
                source: makePDFCapturedSource(path: pdfPath, title: "Atomic Book"),
                capturedAt: capturedAt
            ),
            note: "",
            tagNames: []
        )
        #expect(saved.source.fileBookmark != nil)

        // Atomically replace the file at the exact same path so its inode changes
        let replacementURL = try writeTempPDF(in: tempDir, name: "Atomic.replacement.pdf", body: "%PDF-1.4\n%v2-annotated\n")
        try FileManager.default.removeItem(at: pdfURL)
        try FileManager.default.moveItem(at: replacementURL, to: pdfURL)

        let firstResolution = try repo.resolveLocalFile(sourceID: saved.source.id)
        #expect(firstResolution == .available(path: normalizedPDFPath))

        let afterReplace = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == saved.source.id }))
        #expect(afterReplace.source.updatedAt == capturedAt)
        #expect(afterReplace.source.fileBookmark != nil)

        // Moving the replaced file afterwards MUST still track via the refreshed bookmark!
        let movedDir = tempDir.appendingPathComponent("AfterAtomic", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let movedURL = movedDir.appendingPathComponent("AtomicMoved.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: pdfURL, to: movedURL)

        let afterMoveResolution = try repo.resolveLocalFile(sourceID: saved.source.id)
        guard case .relocated(let oldPath, let newPath) = afterMoveResolution else {
            Issue.record("Expected .relocated after moving atomically replaced PDF, got \(afterMoveResolution)")
            return
        }
        #expect(oldPath == normalizedPDFPath)
        #expect(tracker.isSameFile(pathA: newPath, pathB: movedURL.path(percentEncoded: false)))
    }

    @Test("resolveLocalFile reports missing on delete and trash while preserving highlights, search, and export")
    func resolveLocalFileReportsMissingOnDeleteAndTrashPreservingHighlights() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        // 1. Real deleted temp PDF
        let deletedURL = try writeTempPDF(in: tempDir, name: "WillDelete.pdf")
        let deletedPath = deletedURL.path(percentEncoded: false)
        let normalizedDeletedPath = try #require(tracker.normalizePath(deletedPath))

        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Preserved deleted quote",
                source: makePDFCapturedSource(path: deletedPath, title: "Deleted Paper"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_400)
            ),
            note: "Important margin note",
            tagNames: ["keep"]
        )

        try FileManager.default.removeItem(at: deletedURL)

        let missingResult = try repo.resolveLocalFile(sourceID: saved.source.id)
        #expect(missingResult == .missing(lastKnownPath: normalizedDeletedPath))

        // Highlight, note, tags, FTS search, and export remain intact
        let fetched = try #require(try repo.fetchHighlight(id: saved.id))
        #expect(fetched.highlight.quote == "Preserved deleted quote")
        #expect(fetched.highlight.note == "Important margin note")
        #expect(fetched.tags.map(\.normalizedName) == ["keep"])

        let searchResults = try repo.fetchHighlights(filter: .all, searchQuery: "Preserved deleted")
        #expect(searchResults.map(\.id) == [saved.id])

        let exportURL = tempDir.appendingPathComponent("ExportedDeletedPaper.md", isDirectory: false)
        try ExportService.exportSource(saved.source.id, from: repo, to: exportURL)
        let markdown = try String(contentsOf: exportURL, encoding: .utf8)
        #expect(markdown.contains("Preserved deleted quote"))
        #expect(markdown.contains("Important margin note"))

        // 2. Stubbed Trash scenario (bookmark resolves to nil because file is in Trash)
        let trashedPath = "/Users/example/Documents/Trashed.pdf"
        let bookmarkData = Data("trashed-bookmark".utf8)
        let stubTracker = StubLocalFileTracker(
            initialState: .init(
                accessiblePaths: [trashedPath],
                bookmarksByPath: [trashedPath: bookmarkData],
                resolvedByBookmark: [bookmarkData: ResolvedLocalFile(path: trashedPath, isStale: false)]
            )
        )
        let stubRepo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: stubTracker)
        let trashedSaved = try stubRepo.saveCaptured(
            CapturedPayload(
                quote: "Trashed quote",
                source: makePDFCapturedSource(path: trashedPath, title: "Trashed Paper"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_450)
            ),
            note: "",
            tagNames: []
        )

        // Simulate moving to Trash: path no longer accessible and resolveBookmark rejects Trash with nil
        stubTracker.update { state in
            state.accessiblePaths.remove(trashedPath)
            state.resolvedByBookmark.removeValue(forKey: bookmarkData)
        }

        let trashedResult = try stubRepo.resolveLocalFile(sourceID: trashedSaved.source.id)
        #expect(trashedResult == .missing(lastKnownPath: trashedPath))
        #expect(try stubRepo.fetchHighlight(id: trashedSaved.id)?.highlight.quote == "Trashed quote")

        // 3. Web source without filePath returns .noFilePath; unknown ID throws sourceNotFound
        let webSaved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Web quote",
                source: CapturedSource(
                    kind: .web,
                    title: "Web Page",
                    url: "https://example.com/article",
                    filePath: nil,
                    appName: "Safari",
                    appBundleID: "com.apple.Safari",
                    canonicalKey: "web:https://example.com/article"
                ),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_460)
            ),
            note: "",
            tagNames: []
        )
        #expect(try repo.resolveLocalFile(sourceID: webSaved.source.id) == .noFilePath)

        let unknownID = UUID()
        #expect(throws: StorageError.sourceNotFound(unknownID)) {
            _ = try repo.resolveLocalFile(sourceID: unknownID)
        }
    }

    @Test("resolveLocalFile auto-heal handles canonical_key collision gracefully without throwing")
    func resolveLocalFileAutoHealHandlesCanonicalKeyCollisionGracefully() throws {
        let db = try DatabaseManager.openInMemory()
        let pathA = "/Users/example/Docs/A.pdf"
        let pathB = "/Users/example/Docs/B.pdf"
        let bmA = Data("bm-a".utf8)
        let bmB = Data("bm-b".utf8)
        let bmARefreshed = Data("bm-a-refreshed".utf8)

        let stubTracker = StubLocalFileTracker(
            initialState: .init(
                accessiblePaths: [pathA, pathB],
                bookmarksByPath: [pathA: bmA, pathB: bmB],
                resolvedByBookmark: [
                    bmA: ResolvedLocalFile(path: pathA, isStale: false),
                    bmB: ResolvedLocalFile(path: pathB, isStale: false)
                ]
            )
        )
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: stubTracker)

        let detailA = try repo.saveCaptured(
            CapturedPayload(
                quote: "Quote A",
                source: makePDFCapturedSource(path: pathA, title: "Source A"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
            ),
            note: "",
            tagNames: []
        )
        let detailB = try repo.saveCaptured(
            CapturedPayload(
                quote: "Quote B",
                source: makePDFCapturedSource(path: pathB, title: "Source B"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_510)
            ),
            note: "",
            tagNames: []
        )

        // Now pathA disappears and bmA resolves to pathB (already owned by Source B)
        stubTracker.update { state in
            state.accessiblePaths.remove(pathA)
            state.resolvedByBookmark[bmA] = ResolvedLocalFile(path: pathB, isStale: true)
            state.bookmarksByPath[pathB] = bmARefreshed
        }

        let resolution = try repo.resolveLocalFile(sourceID: detailA.source.id)
        #expect(resolution == .relocated(oldPath: pathA, newPath: pathB))

        let summaries = try repo.fetchSourceSummaries()
        let updatedA = try #require(summaries.first(where: { $0.id == detailA.source.id })?.source)
        let intactB = try #require(summaries.first(where: { $0.id == detailB.source.id })?.source)

        #expect(updatedA.filePath == pathB)
        #expect(updatedA.fileBookmark == bmARefreshed)
        #expect(updatedA.canonicalKey == detailA.source.canonicalKey)
        #expect(updatedA.title == "Source A")

        #expect(intactB.filePath == pathB)
        #expect(intactB.canonicalKey == detailB.source.canonicalKey)
        #expect(intactB.fileBookmark == bmB)
    }

    @Test("relocateSourceFile updates path, bookmark, canonicalKey preserving title and rejects invalid or colliding paths")
    func relocateSourceFileUpdatesPathBookmarkKeyAndRejectsCollisionOrInvalidPath() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        let fileA = try writeTempPDF(in: tempDir, name: "SourceA.pdf")
        let fileB = try writeTempPDF(in: tempDir, name: "SourceB.pdf")
        let fileC = try writeTempPDF(in: tempDir, name: "SourceC.pdf")

        let detailA = try repo.saveCaptured(
            CapturedPayload(
                quote: "Highlight A",
                source: makePDFCapturedSource(path: fileA.path(percentEncoded: false), title: "Paper A Title"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_600)
            ),
            note: "",
            tagNames: []
        )
        let detailB = try repo.saveCaptured(
            CapturedPayload(
                quote: "Highlight B",
                source: makePDFCapturedSource(path: fileB.path(percentEncoded: false), title: "Paper B Title"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_610)
            ),
            note: "",
            tagNames: []
        )

        // Delete fileA to simulate missing source
        try FileManager.default.removeItem(at: fileA)

        // 1. Missing/invalid path throws invalidLocalFilePath with exact Chinese description
        let missingPath = tempDir.appendingPathComponent("NonExistent.pdf").path(percentEncoded: false)
        StorageTestLocalizationLock.withLanguage(.zhHans) {
            do {
                _ = try repo.relocateSourceFile(id: detailA.source.id, newPath: missingPath)
                Issue.record("Expected invalidLocalFilePath error")
            } catch let error as StorageError {
                #expect(error == .invalidLocalFilePath(missingPath))
                #expect(error.errorDescription == "所选本地文件不存在或无法访问")
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }

        // 2. Collision with Source B throws duplicateSourceCanonicalKey with exact Chinese description, no mutation
        let normalizedB = try #require(tracker.normalizePath(fileB.path(percentEncoded: false)))
        StorageTestLocalizationLock.withLanguage(.zhHans) {
            do {
                _ = try repo.relocateSourceFile(id: detailA.source.id, newPath: fileB.path(percentEncoded: false))
                Issue.record("Expected duplicateSourceCanonicalKey error")
            } catch let error as StorageError {
                #expect(error == .duplicateSourceCanonicalKey("file:\(normalizedB)"))
                #expect(error.errorDescription == "该本地文件已对应另一个来源，请在左侧使用「合并到其他来源…」整合高亮")
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }

        let afterConflictA = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == detailA.source.id })?.source)
        let afterConflictB = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == detailB.source.id })?.source)
        #expect(afterConflictA.filePath == detailA.source.filePath)
        #expect(afterConflictA.canonicalKey == detailA.source.canonicalKey)
        #expect(afterConflictB.filePath == detailB.source.filePath)
        #expect(afterConflictB.canonicalKey == detailB.source.canonicalKey)

        // 3. Valid new PDF succeeds and preserves title
        let normalizedC = try #require(tracker.normalizePath(fileC.path(percentEncoded: false)))
        let relocated = try repo.relocateSourceFile(id: detailA.source.id, newPath: fileC.path(percentEncoded: false))
        #expect(relocated.id == detailA.source.id)
        #expect(relocated.title == "Paper A Title")
        #expect(relocated.filePath == normalizedC)
        #expect(relocated.canonicalKey == "file:\(normalizedC)")
        let relocatedBookmark = try #require(relocated.fileBookmark)
        let resolvedRelocated = try #require(tracker.resolveBookmark(relocatedBookmark))
        #expect(tracker.isSameFile(pathA: resolvedRelocated.path, pathB: normalizedC))

        // 4. Unknown source throws sourceNotFound
        let unknownID = UUID()
        #expect(throws: StorageError.sourceNotFound(unknownID)) {
            _ = try repo.relocateSourceFile(id: unknownID, newPath: fileC.path(percentEncoded: false))
        }
    }

    @Test("updateSourceMetadata syncs bookmark and canonicalKey for PDF path changes and preserves them on title-only edits")
    func updateSourceMetadataSyncsBookmarkAndCanonicalKeyForPDFChanges() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        let pdf1 = try writeTempPDF(in: tempDir, name: "Meta1.pdf")
        let pdf2 = try writeTempPDF(in: tempDir, name: "Meta2.pdf")
        let pdf3 = try writeTempPDF(in: tempDir, name: "Meta3.pdf")

        let detail1 = try repo.saveCaptured(
            CapturedPayload(
                quote: "Meta quote 1",
                source: makePDFCapturedSource(path: pdf1.path(percentEncoded: false), title: "Meta One"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_700)
            ),
            note: "",
            tagNames: []
        )
        let detail2 = try repo.saveCaptured(
            CapturedPayload(
                quote: "Meta quote 2",
                source: makePDFCapturedSource(path: pdf2.path(percentEncoded: false), title: "Meta Two"),
                capturedAt: Date(timeIntervalSince1970: 1_700_000_710)
            ),
            note: "",
            tagNames: []
        )

        // 1. Title-only edit preserves fileBookmark and canonicalKey and refreshes FTS
        let originalBookmark = try #require(detail1.source.fileBookmark)
        let originalKey = detail1.source.canonicalKey
        try repo.updateSourceMetadata(
            id: detail1.source.id,
            title: "Meta One Edited",
            url: nil,
            filePath: detail1.source.filePath
        )
        let afterTitleEdit = try #require(try repo.fetchHighlight(id: detail1.id)?.source)
        #expect(afterTitleEdit.title == "Meta One Edited")
        #expect(afterTitleEdit.fileBookmark == originalBookmark)
        #expect(afterTitleEdit.canonicalKey == originalKey)
        let ftsAfterTitleEdit = try repo.fetchHighlights(filter: .all, searchQuery: "Meta One Edited")
        #expect(ftsAfterTitleEdit.map(\.id) == [detail1.id])

        // 2. Editing PDF path to another valid file updates filePath, fileBookmark, and canonicalKey
        let normalized3 = try #require(tracker.normalizePath(pdf3.path(percentEncoded: false)))
        try repo.updateSourceMetadata(
            id: detail1.source.id,
            title: "Meta One Edited",
            url: nil,
            filePath: pdf3.path(percentEncoded: false)
        )
        let afterPathEdit = try #require(try repo.fetchHighlight(id: detail1.id)?.source)
        #expect(afterPathEdit.filePath == normalized3)
        #expect(afterPathEdit.canonicalKey == "file:\(normalized3)")
        let updatedBookmark = try #require(afterPathEdit.fileBookmark)
        let resolvedUpdated = try #require(tracker.resolveBookmark(updatedBookmark))
        #expect(tracker.isSameFile(pathA: resolvedUpdated.path, pathB: normalized3))

        // 2b. Editing PDF path to a non-existent absolute path clears fileBookmark while syncing canonicalKey & FTS
        let nonexistentPath = tempDir.appendingPathComponent("TypedMissing.pdf").path(percentEncoded: false)
        let normalizedNonexistent = try #require(tracker.normalizePath(nonexistentPath))
        try repo.updateSourceMetadata(
            id: detail1.source.id,
            title: "Typed Missing Paper",
            url: nil,
            filePath: nonexistentPath
        )
        let afterMissingEdit = try #require(try repo.fetchHighlight(id: detail1.id)?.source)
        #expect(afterMissingEdit.title == "Typed Missing Paper")
        #expect(afterMissingEdit.filePath == normalizedNonexistent)
        #expect(afterMissingEdit.fileBookmark == nil)
        #expect(afterMissingEdit.canonicalKey == "file:\(normalizedNonexistent)")
        let ftsAfterMissingEdit = try repo.fetchHighlights(filter: .all, searchQuery: "Typed Missing Paper")
        #expect(ftsAfterMissingEdit.map(\.id) == [detail1.id])

        // Restore valid path before collision test
        try repo.updateSourceMetadata(
            id: detail1.source.id,
            title: "Meta One Edited",
            url: nil,
            filePath: pdf3.path(percentEncoded: false)
        )

        // 3. Editing PDF path to collide with Source 2 throws duplicateSourceCanonicalKey without mutation
        let normalized2 = try #require(tracker.normalizePath(pdf2.path(percentEncoded: false)))
        #expect(throws: StorageError.duplicateSourceCanonicalKey("file:\(normalized2)")) {
            try repo.updateSourceMetadata(
                id: detail1.source.id,
                title: "Should Not Apply",
                url: nil,
                filePath: pdf2.path(percentEncoded: false)
            )
        }
        let afterRejectedEdit = try #require(try repo.fetchHighlight(id: detail1.id)?.source)
        #expect(afterRejectedEdit.title == "Meta One Edited")
        #expect(afterRejectedEdit.filePath == normalized3)
        #expect(afterRejectedEdit.canonicalKey == "file:\(normalized3)")
        #expect(try repo.fetchHighlight(id: detail2.id)?.source.filePath == detail2.source.filePath)

        // 4. Clearing PDF path to nil clears fileBookmark and updates canonicalKey to fallback when non-colliding
        try repo.updateSourceMetadata(
            id: detail1.source.id,
            title: "Shared Fallback Title",
            url: nil,
            filePath: nil
        )
        let afterClear = try #require(try repo.fetchHighlight(id: detail1.id)?.source)
        #expect(afterClear.filePath == nil)
        #expect(afterClear.fileBookmark == nil)
        #expect(afterClear.canonicalKey == "app:com.apple.Preview:Shared Fallback Title")

        // 5. Clearing PDF path when fallback key collides with Source 1 succeeds and preserves Source 2's canonicalKey
        let source2KeyBeforeClear = detail2.source.canonicalKey
        try repo.updateSourceMetadata(
            id: detail2.source.id,
            title: "Shared Fallback Title",
            url: nil,
            filePath: "   "
        )
        let afterCollidingClear = try #require(try repo.fetchHighlight(id: detail2.id)?.source)
        #expect(afterCollidingClear.title == "Shared Fallback Title")
        #expect(afterCollidingClear.filePath == nil)
        #expect(afterCollidingClear.fileBookmark == nil)
        #expect(afterCollidingClear.canonicalKey == source2KeyBeforeClear)
    }

    @Test("resolveLocalFile performs steady-state checks without writes and does not clobber concurrent relocation")
    func resolveLocalFileSteadyStateAndConcurrentRelocationSafety() throws {
        let db = try DatabaseManager.openInMemory()
        let pathOld = "/Users/example/Docs/Old.pdf"
        let pathAutoHealed = "/Users/example/Docs/AutoHealed.pdf"
        let pathManualRelocate = "/Users/example/Docs/ManualRelocate.pdf"
        let bmOld = Data("bm-old".utf8)
        let bmManual = Data("bm-manual".utf8)

        let stubTracker = StubLocalFileTracker(
            initialState: .init(
                accessiblePaths: [pathOld, pathManualRelocate],
                bookmarksByPath: [pathOld: bmOld, pathManualRelocate: bmManual],
                resolvedByBookmark: [
                    bmOld: ResolvedLocalFile(path: pathOld, isStale: false),
                    bmManual: ResolvedLocalFile(path: pathManualRelocate, isStale: false)
                ]
            )
        )
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: stubTracker)
        let capturedAt = Date(timeIntervalSince1970: 1_700_000_800)

        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Steady quote",
                source: makePDFCapturedSource(path: pathOld, title: "Steady Paper"),
                capturedAt: capturedAt
            ),
            note: "",
            tagNames: []
        )
        let callsAfterSave = stubTracker.createBookmarkCallCount

        // 1. Steady-state resolveLocalFile does not regenerate bookmark or mutate updatedAt
        let steady = try repo.resolveLocalFile(sourceID: saved.source.id)
        #expect(steady == .available(path: pathOld))
        #expect(stubTracker.createBookmarkCallCount == callsAfterSave)
        let steadySource = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == saved.source.id })?.source)
        #expect(steadySource.fileBookmark == bmOld)
        #expect(steadySource.updatedAt == capturedAt)

        // 2. Bookmark resolution runs outside dbWriter.write and does not clobber a concurrent relocateSourceFile
        let sourceID = saved.source.id
        stubTracker.update { state in
            state.accessiblePaths.remove(pathOld)
            state.resolvedByBookmark[bmOld] = ResolvedLocalFile(path: pathAutoHealed, isStale: false)
            state.onResolveBookmark = {
                // This executes while resolveBookmark is running; succeeds only because no DB lock is held
                _ = try? repo.relocateSourceFile(id: sourceID, newPath: pathManualRelocate)
            }
        }

        let resolution = try repo.resolveLocalFile(sourceID: sourceID)
        #expect(resolution == .available(path: pathManualRelocate))

        let latestSource = try #require(try repo.fetchSourceSummaries().first(where: { $0.id == sourceID })?.source)
        #expect(latestSource.filePath == pathManualRelocate)
        #expect(latestSource.fileBookmark == bmManual)
        #expect(latestSource.canonicalKey == "file:\(pathManualRelocate)")
    }

    @Test("hasDuplicateHighlight matches moved and renamed PDF via bookmark without mutating DB")
    func hasDuplicateHighlightMatchesMovedPDFViaBookmarkReadOnly() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: tracker)

        let originalURL = try writeTempPDF(in: tempDir, name: "OriginalReadOnly.pdf")
        let originalPath = originalURL.path(percentEncoded: false)
        let capturedAt = Date(timeIntervalSince1970: 1_700_000_900)

        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Moved PDF quote",
                source: makePDFCapturedSource(path: originalPath, title: "OriginalReadOnly.pdf"),
                capturedAt: capturedAt
            ),
            note: "",
            tagNames: []
        )
        let originalBookmark = try #require(saved.source.fileBookmark)

        let movedDir = tempDir.appendingPathComponent("Relocated", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let movedURL = movedDir.appendingPathComponent("RenamedReadOnly.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)
        let movedSource = makePDFCapturedSource(
            path: movedURL.path(percentEncoded: false),
            title: "RenamedReadOnly.pdf"
        )

        #expect(try repo.hasDuplicateHighlight(for: movedSource, quote: "Moved PDF quote") == true)
        #expect(try repo.hasDuplicateHighlight(for: movedSource, quote: "Brand new quote") == false)

        // Verify read-only: source row in DB was NOT mutated by hasDuplicateHighlight
        let summaryAfterCheck = try #require(
            try repo.fetchSourceSummaries().first(where: { $0.id == saved.source.id })
        )
        #expect(summaryAfterCheck.source.filePath == saved.source.filePath)
        #expect(summaryAfterCheck.source.canonicalKey == saved.source.canonicalKey)
        #expect(summaryAfterCheck.source.fileBookmark == originalBookmark)
        #expect(summaryAfterCheck.source.updatedAt == capturedAt)
    }

    @Test("hasDuplicateHighlight preserves canonical_key precedence and resolves bookmarks outside SQLite locks")
    func hasDuplicateHighlightCanonicalKeyPrecedenceAndLockFreeBookmarkResolution() throws {
        let db = try DatabaseManager.openInMemory()
        let pathA = "/Users/example/Docs/SourceA.pdf"
        let pathB = "/Users/example/Docs/SourceB.pdf"
        let bmA = Data("bm-source-a".utf8)
        let bmB = Data("bm-source-b".utf8)

        let stubTracker = StubLocalFileTracker(
            initialState: .init(
                accessiblePaths: [pathA, pathB],
                bookmarksByPath: [pathA: bmA, pathB: bmB],
                resolvedByBookmark: [
                    bmA: ResolvedLocalFile(path: pathA, isStale: false),
                    bmB: ResolvedLocalFile(path: pathB, isStale: false)
                ]
            )
        )
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter, fileTracker: stubTracker)

        let savedA = try repo.saveCaptured(
            CapturedPayload(
                quote: "Quote in A",
                source: makePDFCapturedSource(path: pathA, title: "Source A"),
                capturedAt: Date(timeIntervalSince1970: 1_700_001_000)
            ),
            note: "",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(
                quote: "Quote in B",
                source: makePDFCapturedSource(path: pathB, title: "Source B"),
                capturedAt: Date(timeIntervalSince1970: 1_700_001_010)
            ),
            note: "",
            tagNames: []
        )

        // 1. Canonical key precedence: pathB already matches Source B, so even if bmA resolves to pathB,
        //    checking pathB for "Quote in A" must NOT fall back to Source A via bookmark.
        stubTracker.update { state in
            state.accessiblePaths.remove(pathA)
            state.resolvedByBookmark[bmA] = ResolvedLocalFile(path: pathB, isStale: false)
        }
        let sourceAtPathB = makePDFCapturedSource(path: pathB, title: "Source B")
        #expect(try repo.hasDuplicateHighlight(for: sourceAtPathB, quote: "Quote in A") == false)
        #expect(try repo.hasDuplicateHighlight(for: sourceAtPathB, quote: "Quote in B") == true)

        // 2. Bookmark resolution runs outside any SQLite lock and never creates new bookmarks
        let movedPath = "/Users/example/Docs/MovedA.pdf"
        let callsBeforeCheck = stubTracker.createBookmarkCallCount
        let writeSucceededDuringResolve = OSAllocatedUnfairLock(initialState: false)
        stubTracker.update { state in
            state.accessiblePaths.insert(movedPath)
            state.resolvedByBookmark[bmA] = ResolvedLocalFile(path: movedPath, isStale: true)
            state.onResolveBookmark = {
                // Performing a DB write inside resolveBookmark succeeds only if no SQLite lock is held
                if (try? repo.renameSource(id: savedA.source.id, newTitle: "Renamed During Resolve")) != nil {
                    writeSucceededDuringResolve.withLock { $0 = true }
                }
            }
        }

        let movedSourceA = makePDFCapturedSource(path: movedPath, title: "MovedA.pdf")
        #expect(try repo.hasDuplicateHighlight(for: movedSourceA, quote: "Quote in A") == true)
        #expect(writeSucceededDuringResolve.withLock { $0 } == true)
        #expect(stubTracker.createBookmarkCallCount == callsBeforeCheck)
    }
}
