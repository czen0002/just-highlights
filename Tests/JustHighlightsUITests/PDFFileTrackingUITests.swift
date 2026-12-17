import AppLocalization
import Foundation
import Testing
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("PDF File Tracking UI & ViewModel")
@MainActor
struct PDFFileTrackingUITests {
    private static let missingFileNotice = "本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。"
    private static let relocatedSuccessNotice = "已更新本地文件路径"
    private static let duplicateCanonicalKeyNotice = "该本地文件已对应另一个来源，请在左侧使用「合并到其他来源…」整合高亮"
    private static let invalidLocalFileNotice = "所选本地文件不存在或无法访问"

    private func makeTemporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("JustHighlights-Task3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeTempPDF(in dir: URL, name: String, body: String = "%PDF-1.4\n%sample\n") throws -> URL {
        let fileURL = dir.appendingPathComponent(name, isDirectory: false)
        try Data(body.utf8).write(to: fileURL)
        return fileURL.resolvingSymlinksInPath()
    }

    private func savePDFHighlight(
        in repo: SQLiteHighlightRepository,
        title: String,
        fileURL: URL?,
        quote: String = "Important excerpt"
    ) throws -> HighlightDetail {
        let path = fileURL?.path(percentEncoded: false)
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .pdf,
            url: nil,
            filePath: path,
            appBundleID: "com.apple.Preview",
            cleanedTitle: title
        )
        let source = CapturedSource(
            kind: .pdf,
            title: title,
            url: nil,
            filePath: path,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: canonicalKey
        )
        return try repo.saveCaptured(
            CapturedPayload(quote: quote, source: source, capturedAt: Date()),
            note: "",
            tagNames: []
        )
    }

    @Test("refreshLocalFileStatus auto-heals a moved PDF, updates cached status and source path without changing title")
    func refreshLocalFileStatusAutoHealsMovedPDF() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let originalURL = try writeTempPDF(in: dir, name: "Original.pdf")
        let movedDir = dir.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: movedDir, withIntermediateDirectories: true)
        let movedURL = movedDir.appendingPathComponent("Renamed.pdf", isDirectory: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detail = try savePDFHighlight(in: repo, title: "Original Title", fileURL: originalURL)

        try FileManager.default.moveItem(at: originalURL, to: movedURL)
        let expectedMovedPath = movedURL.resolvingSymlinksInPath().path(percentEncoded: false)

        var mutationCount = 0
        let vm = LibraryViewModel(
            repository: repo,
            onMutation: { mutationCount += 1 }
        )
        vm.reload()

        vm.refreshLocalFileStatus(for: detail.source.id)

        #expect(vm.localFileStatus(for: detail.source.id) == .available(path: expectedMovedPath))
        #expect(mutationCount == 1)
        #expect(vm.sources.first(where: { $0.id == detail.source.id })?.source.filePath == expectedMovedPath)
        #expect(vm.highlights.first(where: { $0.id == detail.id })?.source.filePath == expectedMovedPath)
        #expect(vm.sources.first(where: { $0.id == detail.source.id })?.source.title == "Original Title")
        #expect(vm.bannerNotice == nil)
    }

    @Test("openLocalFile and revealLocalFileInFinder report missing status and Chinese notice without invoking workspace callbacks")
    func openAndRevealMissingPDFSetsMissingStatusAndNoticeWithoutInvokingCallbacks() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdfURL = try writeTempPDF(in: dir, name: "WillDelete.pdf")
        let expectedLastKnownPath = pdfURL.path(percentEncoded: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detail = try savePDFHighlight(in: repo, title: "Deleted Paper", fileURL: pdfURL)
        let noPathDetail = try savePDFHighlight(in: repo, title: "Pathless PDF", fileURL: nil)

        try FileManager.default.removeItem(at: pdfURL)

        var openedURLs: [URL] = []
        var revealedURLs: [URL] = []
        let vm = LibraryViewModel(
            repository: repo,
            onOpenURL: { openedURLs.append($0) },
            onRevealFile: { revealedURLs.append($0) }
        )
        vm.reload()

        AppLocalization.withLanguage(.zhHans) {
            vm.openLocalFile(for: detail.source.id)
            #expect(openedURLs.isEmpty)
            #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: expectedLastKnownPath))
            #expect(vm.bannerNotice == Self.missingFileNotice)

            vm.dismissBanner()
            vm.revealLocalFileInFinder(for: detail.source.id)
            #expect(revealedURLs.isEmpty)
            #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: expectedLastKnownPath))
            #expect(vm.bannerNotice == Self.missingFileNotice)

            // Also cover .noFilePath fallback when clicking open/reveal on a source with no path.
            vm.dismissBanner()
            vm.openLocalFile(for: noPathDetail.source.id)
            #expect(openedURLs.isEmpty)
            #expect(vm.localFileStatus(for: noPathDetail.source.id) == .unknown)
            #expect(vm.bannerNotice == Self.missingFileNotice)

            vm.dismissBanner()
            vm.revealLocalFileInFinder(for: noPathDetail.source.id)
            #expect(revealedURLs.isEmpty)
            #expect(vm.localFileStatus(for: noPathDetail.source.id) == .unknown)
            #expect(vm.bannerNotice == Self.missingFileNotice)
        }
    }

    @Test("openLocalFile and revealLocalFileInFinder auto-heal moved PDFs and invoke callbacks with the new path")
    func openAndRevealMovedPDFAutoHealsAndInvokesCallbackWithNewPath() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdfA = try writeTempPDF(in: dir, name: "A.pdf")
        let pdfB = try writeTempPDF(in: dir, name: "B.pdf")
        let subDir = dir.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let movedA = subDir.appendingPathComponent("A-moved.pdf", isDirectory: false)
        let movedB = subDir.appendingPathComponent("B-moved.pdf", isDirectory: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detailA = try savePDFHighlight(in: repo, title: "Doc One", fileURL: pdfA, quote: "Quote A")
        let detailB = try savePDFHighlight(in: repo, title: "Doc Two", fileURL: pdfB, quote: "Quote B")

        try FileManager.default.moveItem(at: pdfA, to: movedA)
        try FileManager.default.moveItem(at: pdfB, to: movedB)
        let movedAPath = movedA.resolvingSymlinksInPath().path(percentEncoded: false)
        let movedBPath = movedB.resolvingSymlinksInPath().path(percentEncoded: false)

        var mutationCount = 0
        var openedURLs: [URL] = []
        var revealedURLs: [URL] = []
        let vm = LibraryViewModel(
            repository: repo,
            onMutation: { mutationCount += 1 },
            onOpenURL: { openedURLs.append($0) },
            onRevealFile: { revealedURLs.append($0) }
        )
        vm.reload()

        vm.openLocalFile(for: detailA.source.id)
        #expect(openedURLs == [URL(fileURLWithPath: movedAPath, isDirectory: false)])
        #expect(vm.localFileStatus(for: detailA.source.id) == .available(path: movedAPath))
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.filePath == movedAPath)
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.title == "Doc One")
        #expect(mutationCount == 1)
        #expect(vm.bannerNotice == nil)

        vm.revealLocalFileInFinder(for: detailB.source.id)
        #expect(revealedURLs == [URL(fileURLWithPath: movedBPath, isDirectory: false)])
        #expect(vm.localFileStatus(for: detailB.source.id) == .available(path: movedBPath))
        #expect(vm.sources.first(where: { $0.id == detailB.source.id })?.source.filePath == movedBPath)
        #expect(vm.sources.first(where: { $0.id == detailB.source.id })?.source.title == "Doc Two")
        #expect(mutationCount == 2)
        #expect(vm.bannerNotice == nil)
    }

    @Test("relocateSourceFile succeeds, preserves title, and surfaces duplicate source conflict and invalid path errors")
    func relocateSourceFileSucceedsAndHandlesDuplicateSourceConflict() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let oldURL = try writeTempPDF(in: dir, name: "Old.pdf")
        let relocatedURL = try writeTempPDF(in: dir, name: "Relocated.pdf")
        let otherURL = try writeTempPDF(in: dir, name: "Other.pdf")
        let expectedRelocatedPath = relocatedURL.path(percentEncoded: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detailA = try savePDFHighlight(in: repo, title: "Custom A", fileURL: oldURL, quote: "Quote A")
        _ = try savePDFHighlight(in: repo, title: "Other B", fileURL: otherURL, quote: "Quote B")

        try FileManager.default.removeItem(at: oldURL)

        var mutationCount = 0
        let vm = LibraryViewModel(
            repository: repo,
            onMutation: { mutationCount += 1 }
        )
        vm.reload()

        vm.refreshLocalFileStatus(for: detailA.source.id)
        #expect(vm.localFileStatus(for: detailA.source.id) == .missing(lastKnownPath: oldURL.path(percentEncoded: false)))

        AppLocalization.withLanguage(.zhHans) {
            vm.relocateSourceFile(id: detailA.source.id, to: relocatedURL)
        }
        #expect(vm.localFileStatus(for: detailA.source.id) == .available(path: expectedRelocatedPath))
        #expect(vm.bannerNotice == Self.relocatedSuccessNotice)
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.filePath == expectedRelocatedPath)
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.title == "Custom A")
        #expect(mutationCount == 1)

        // Duplicate canonical key conflict with source B.
        vm.dismissBanner()
        AppLocalization.withLanguage(.zhHans) {
            vm.relocateSourceFile(id: detailA.source.id, to: otherURL)
        }
        #expect(vm.bannerNotice == Self.duplicateCanonicalKeyNotice)
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.filePath == expectedRelocatedPath)
        #expect(vm.localFileStatus(for: detailA.source.id) == .available(path: expectedRelocatedPath))
        #expect(mutationCount == 1)

        // Invalid nonexistent target file.
        vm.dismissBanner()
        let nonexistentURL = dir.appendingPathComponent("DoesNotExist.pdf", isDirectory: false)
        AppLocalization.withLanguage(.zhHans) {
            vm.relocateSourceFile(id: detailA.source.id, to: nonexistentURL)
        }
        #expect(vm.bannerNotice == Self.invalidLocalFileNotice)
        #expect(vm.sources.first(where: { $0.id == detailA.source.id })?.source.filePath == expectedRelocatedPath)
        #expect(mutationCount == 1)
    }

    @Test("MainWindowContentView.isErrorNotice treats exported and updated notices as non-error")
    func mainWindowNoticeClassificationTreatsUpdatedAndExportedAsNonError() {
        #expect(MainWindowContentView.isErrorNotice(Self.relocatedSuccessNotice) == false)
        #expect(MainWindowContentView.isErrorNotice("已导出 Book.md") == false)
        #expect(MainWindowContentView.isErrorNotice("已导出 3 个 Markdown 文件") == false)
        #expect(MainWindowContentView.isErrorNotice(Self.missingFileNotice) == true)
        #expect(MainWindowContentView.isErrorNotice(Self.duplicateCanonicalKeyNotice) == true)
        #expect(MainWindowContentView.isErrorNotice("打开本地文件失败：权限不足") == true)
    }

    @Test("updateSourceMetadata returns Bool status, refreshes local file status, handles conflicts, and reload/delete/merge prune cache")
    func updateSourceMetadataRefreshesLocalFileStatusAndHandlesConflict() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let valid1 = try writeTempPDF(in: dir, name: "Valid1.pdf")
        let valid2 = try writeTempPDF(in: dir, name: "Valid2.pdf")
        let valid3 = try writeTempPDF(in: dir, name: "Valid3.pdf")
        let missingPath = dir.appendingPathComponent("Missing.pdf", isDirectory: false).path(percentEncoded: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detailA = try savePDFHighlight(in: repo, title: "Source A", fileURL: valid1, quote: "A")
        let detailB = try savePDFHighlight(in: repo, title: "Source B", fileURL: valid2, quote: "B")
        let detailC = try savePDFHighlight(in: repo, title: "Source C", fileURL: valid3, quote: "C")

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        // Empty title guard returns false without mutating.
        let emptyTitleSaved = vm.updateSourceMetadata(
            id: detailA.source.id,
            title: "   ",
            url: nil,
            filePath: missingPath
        )
        #expect(emptyTitleSaved == false)

        // Edit path to nonexistent file -> returns true and marks .missing
        let missingSaved = vm.updateSourceMetadata(
            id: detailA.source.id,
            title: "Source A",
            url: nil,
            filePath: missingPath
        )
        #expect(missingSaved == true)
        #expect(vm.localFileStatus(for: detailA.source.id) == .missing(lastKnownPath: missingPath))

        // Edit path back to valid file -> returns true and marks .available
        let validSaved = vm.updateSourceMetadata(
            id: detailA.source.id,
            title: "Source A",
            url: nil,
            filePath: valid1.path(percentEncoded: false)
        )
        #expect(validSaved == true)
        #expect(vm.localFileStatus(for: detailA.source.id) == .available(path: valid1.path(percentEncoded: false)))

        // Clear path -> returns true and marks .unknown
        let clearedSaved = vm.updateSourceMetadata(
            id: detailA.source.id,
            title: "Source A",
            url: nil,
            filePath: ""
        )
        #expect(clearedSaved == true)
        #expect(vm.localFileStatus(for: detailA.source.id) == .unknown)

        // Colliding path -> returns false and sets friendly Chinese notice without extra prefix
        vm.dismissBanner()
        let conflictSaved = AppLocalization.withLanguage(.zhHans) {
            vm.updateSourceMetadata(
                id: detailA.source.id,
                title: "Source A",
                url: nil,
                filePath: valid2.path(percentEncoded: false)
            )
        }
        #expect(conflictSaved == false)
        #expect(vm.bannerNotice == Self.duplicateCanonicalKeyNotice)

        // Restore status on A, B, and C, then verify reload(), mergeSources, and deleteSource prune sourceFileStatuses.
        #expect(
            vm.updateSourceMetadata(
                id: detailA.source.id,
                title: "Source A",
                url: nil,
                filePath: valid1.path(percentEncoded: false)
            ) == true
        )
        vm.refreshLocalFileStatus(for: detailB.source.id)
        vm.refreshLocalFileStatus(for: detailC.source.id)
        #expect(vm.sourceFileStatuses[detailA.source.id] != nil)
        #expect(vm.sourceFileStatuses[detailB.source.id] != nil)
        #expect(vm.sourceFileStatuses[detailC.source.id] != nil)

        // Direct external deletion in repository + reload() prunes stale cached status.
        try repo.deleteSource(id: detailC.source.id)
        vm.reload()
        #expect(vm.sourceFileStatuses[detailC.source.id] == nil)
        #expect(vm.localFileStatus(for: detailC.source.id) == .unknown)

        vm.mergeSources(from: detailA.source.id, into: detailB.source.id)
        #expect(vm.sourceFileStatuses[detailA.source.id] == nil)
        #expect(vm.localFileStatus(for: detailA.source.id) == .unknown)

        vm.deleteSource(id: detailB.source.id)
        #expect(vm.sourceFileStatuses[detailB.source.id] == nil)
        #expect(vm.localFileStatus(for: detailB.source.id) == .unknown)
    }

    @Test("Relative local file path resolves as missing on refresh/open/reveal without invoking callbacks or CWD panel directory")
    func relativeFilePathResolvesAsMissingAndIgnoresRelativeInitialDirectory() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let validPDF = try writeTempPDF(in: dir, name: "Book.pdf")
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let detail = try savePDFHighlight(in: repo, title: "Relative Path Doc", fileURL: validPDF, quote: "Excerpt")

        var openedURLs: [URL] = []
        var revealedURLs: [URL] = []
        let vm = LibraryViewModel(
            repository: repo,
            onOpenURL: { openedURLs.append($0) },
            onRevealFile: { revealedURLs.append($0) }
        )
        vm.reload()

        // Edit path to a relative path -> status immediately becomes .missing(lastKnownPath: "docs/a.pdf")
        let updated = vm.updateSourceMetadata(
            id: detail.source.id,
            title: "Relative Path Doc",
            url: nil,
            filePath: "docs/a.pdf"
        )
        #expect(updated == true)
        #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: "docs/a.pdf"))

        // Explicit passive refresh keeps .missing(lastKnownPath: "docs/a.pdf")
        vm.refreshLocalFileStatus(for: detail.source.id)
        #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: "docs/a.pdf"))

        // Open and Reveal keep .missing(lastKnownPath: "docs/a.pdf"), show missing notice, and do not invoke callbacks
        AppLocalization.withLanguage(.zhHans) {
            vm.openLocalFile(for: detail.source.id)
            #expect(openedURLs.isEmpty)
            #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: "docs/a.pdf"))
            #expect(vm.bannerNotice == Self.missingFileNotice)

            vm.dismissBanner()
            vm.revealLocalFileInFinder(for: detail.source.id)
            #expect(revealedURLs.isEmpty)
            #expect(vm.localFileStatus(for: detail.source.id) == .missing(lastKnownPath: "docs/a.pdf"))
            #expect(vm.bannerNotice == Self.missingFileNotice)
        }

        // LibraryFilePanels ignores relative or empty paths and uses parent directory only for absolute existing dirs
        #expect(LibraryFilePanels.initialDirectoryURL(for: "docs/a.pdf") == nil)
        #expect(LibraryFilePanels.initialDirectoryURL(for: "   ") == nil)
        #expect(LibraryFilePanels.initialDirectoryURL(for: nil) == nil)
        #expect(
            LibraryFilePanels.initialDirectoryURL(for: validPDF.path(percentEncoded: false))?.path(percentEncoded: false)
                == dir.path(percentEncoded: false)
        )
    }

    @Test("reload invalidates stale path status and reloadAfterExternalChange refreshes moved or restored PDFs")
    func reloadAndExternalChangeRefreshStaleMissingStatusForMovedOrRestoredPDF() throws {
        let dir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let trashDir = dir.appendingPathComponent(".Trash", isDirectory: true)
        let archiveDir = dir.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archiveDir, withIntermediateDirectories: true)

        let originalURL = try writeTempPDF(in: dir, name: "A.pdf")
        let originalPath = originalURL.path(percentEncoded: false)
        let trashedURL = trashDir.appendingPathComponent("A.pdf", isDirectory: false)
        let movedURL = archiveDir.appendingPathComponent("B.pdf", isDirectory: false)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let firstHighlight = try savePDFHighlight(in: repo, title: "Tracked Book", fileURL: originalURL, quote: "H1")

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [firstHighlight.id]

        // 1. Trash A.pdf so the source is cached as .missing(lastKnownPath: originalPath).
        try FileManager.default.moveItem(at: originalURL, to: trashedURL)
        vm.refreshLocalFileStatus(for: firstHighlight.source.id)
        #expect(vm.localFileStatus(for: firstHighlight.source.id) == .missing(lastKnownPath: originalPath))

        // Restore A.pdf to a new location Archive/B.pdf and capture a new highlight via saveCaptured (auto-merged into S1).
        try FileManager.default.moveItem(at: trashedURL, to: movedURL)
        let movedPath = movedURL.resolvingSymlinksInPath().path(percentEncoded: false)
        let movedCapture = try savePDFHighlight(in: repo, title: "B.pdf", fileURL: movedURL, quote: "H2")
        #expect(movedCapture.source.id == firstHighlight.source.id)
        #expect(movedCapture.source.filePath == movedPath)

        // Plain reload() must drop the stale .missing(originalPath) cache entry because stored filePath changed.
        vm.reload()
        #expect(vm.sourceFileStatuses[firstHighlight.source.id] == nil)
        #expect(vm.localFileStatus(for: firstHighlight.source.id) == .unknown)

        // reloadAfterExternalChange() refreshes the selected PDF source directly to .available(movedPath).
        vm.reloadAfterExternalChange()
        #expect(vm.localFileStatus(for: firstHighlight.source.id) == .available(path: movedPath))
        #expect(vm.sources.first(where: { $0.id == firstHighlight.source.id })?.source.title == "Tracked Book")

        // 2. Trash Archive/B.pdf so status becomes .missing(lastKnownPath: movedPath), then restore to the SAME path.
        let trashedAgainURL = trashDir.appendingPathComponent("B.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: movedURL, to: trashedAgainURL)
        vm.refreshLocalFileStatus(for: firstHighlight.source.id)
        #expect(vm.localFileStatus(for: firstHighlight.source.id) == .missing(lastKnownPath: movedPath))

        try FileManager.default.moveItem(at: trashedAgainURL, to: movedURL)
        let restoredCapture = try savePDFHighlight(in: repo, title: "B.pdf", fileURL: movedURL, quote: "H3")
        #expect(restoredCapture.source.id == firstHighlight.source.id)
        #expect(vm.selectedHighlightIDs == [firstHighlight.id])

        // Even though source.id and source.filePath are unchanged, reloadAfterExternalChange() refreshes to .available.
        vm.reloadAfterExternalChange()
        #expect(vm.localFileStatus(for: firstHighlight.source.id) == .available(path: movedPath))
    }
}
