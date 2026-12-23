import AppLocalization
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import Storage
@testable import JustHighlightsUI

@Suite("LibraryViewModel & Focus Board")
@MainActor
struct LibraryViewModelAndBoardTests {
    @Test("toggleSidebar flips isSidebarCollapsed deterministically")
    func toggleSidebarFlipsCollapsedState() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let vm = LibraryViewModel(repository: repo)

        #expect(vm.isSidebarCollapsed == false)

        vm.toggleSidebar()
        #expect(vm.isSidebarCollapsed == true)

        vm.toggleSidebar()
        #expect(vm.isSidebarCollapsed == false)
    }

    @Test("toggleBoardMode switches list and board while preserving isSidebarCollapsed")
    func boardModePreservesSidebarCollapsedState() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let vm = LibraryViewModel(repository: repo)
        vm.isSidebarCollapsed = false
        vm.isInspectorVisible = true

        vm.toggleBoardMode()
        #expect(vm.viewMode == .board)
        #expect(vm.isSidebarCollapsed == false)
        #expect(vm.isInspectorVisible == false)

        vm.toggleBoardMode()
        #expect(vm.viewMode == .list)
        #expect(vm.isSidebarCollapsed == false)
        #expect(vm.isInspectorVisible == true)

        // Collapse sidebar, then toggle Board <-> List: sidebar remains collapsed
        vm.toggleSidebar()
        #expect(vm.isSidebarCollapsed == true)

        vm.toggleBoardMode()
        #expect(vm.viewMode == .board)
        #expect(vm.isSidebarCollapsed == true)

        vm.toggleBoardMode()
        #expect(vm.viewMode == .list)
        #expect(vm.isSidebarCollapsed == true)
    }

    @Test("mergeDrag merges same-source cards with UndoManager undo/redo and rejects cross-source")
    func dragMergeUndoRedoAndCrossSourceGuard() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/b.pdf")
        let s2 = CapturedSource(kind: .web, title: "Web", url: "https://x.com", filePath: nil, appName: "Safari", appBundleID: "w", canonicalKey: "web:https://x.com")
        let a = try repo.saveCaptured(CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["t1"])
        let b = try repo.saveCaptured(CapturedPayload(quote: "Second", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["t2"])
        let other = try repo.saveCaptured(CapturedPayload(quote: "Other", source: s2, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        let undoManager = UndoManager()

        AppLocalization.withLanguage(.zhHans) {
            vm.mergeDrag(targetID: a.id, droppedID: other.id, undoManager: undoManager)
        }
        #expect(vm.bannerNotice == "仅支持合并同一来源的高亮")
        #expect(vm.highlights.count == 3)

        vm.mergeDrag(targetID: a.id, droppedID: b.id, undoManager: undoManager)
        #expect(vm.highlights.count == 2)
        #expect(vm.highlights.first(where: { $0.id == a.id })?.highlight.quote == "First\n\nSecond")

        undoManager.undo()
        #expect(vm.highlights.count == 3)
        #expect(vm.highlights.first(where: { $0.id == b.id })?.highlight.quote == "Second")

        undoManager.redo()
        #expect(vm.highlights.count == 2)
    }

    @Test("mergeSelected merges 3 highlights chronologically and supports undo")
    func multiSelectMergeAndUndo() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/b.pdf")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "P1", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "P2", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "P3", source: s1, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [h3.id, h1.id, h2.id]
        let undoManager = UndoManager()

        vm.mergeSelected(undoManager: undoManager)
        #expect(vm.highlights.count == 1)
        #expect(vm.highlights[0].highlight.quote == "P1\n\nP2\n\nP3")

        undoManager.undo()
        #expect(vm.highlights.count == 3)
    }

    @Test("sidebarSearchQuery filters sources and tags case-insensitively and returns full arrays when blank")
    func sidebarSearchFiltersSourcesAndTagsCaseInsensitively() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let pdfSource = CapturedSource(
            kind: .pdf,
            title: "The Elements of Typographic Style",
            url: nil,
            filePath: "/books/typographic.pdf",
            appName: "Preview",
            appBundleID: "preview",
            canonicalKey: "file:/books/typographic.pdf"
        )
        let webSource = CapturedSource(
            kind: .web,
            title: "Tools for Thought & Quiet Margins",
            url: "https://example.com/tools",
            filePath: nil,
            appName: "Safari",
            appBundleID: "safari",
            canonicalKey: "web:https://example.com/tools"
        )

        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Typography quote", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: ["Typography", "Craft"]
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Workflow quote", source: webSource, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: ["workflow", "calm-ui"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        #expect(vm.sidebarSearchQuery == "")
        #expect(vm.filteredSourcesForSidebar.count == 2)
        #expect(vm.filteredTagsForSidebar.count == 4)

        vm.sidebarSearchQuery = "   \n\t  "
        #expect(vm.filteredSourcesForSidebar.count == 2)
        #expect(vm.filteredTagsForSidebar.count == 4)

        vm.sidebarSearchQuery = "TYPO"
        #expect(vm.filteredSourcesForSidebar.map(\.source.title) == ["The Elements of Typographic Style"])
        #expect(vm.filteredTagsForSidebar.map(\.tag.normalizedName) == ["typography"])

        vm.sidebarSearchQuery = "#CALM"
        #expect(vm.filteredSourcesForSidebar.isEmpty)
        #expect(vm.filteredTagsForSidebar.map(\.tag.normalizedName) == ["calm-ui"])

        vm.sidebarSearchQuery = "quiet margins"
        #expect(vm.filteredSourcesForSidebar.map(\.source.title) == ["Tools for Thought & Quiet Margins"])
        #expect(vm.filteredTagsForSidebar.isEmpty)
    }

    @Test("reload filters across all, annotated, unannotated, source, tag, and searchQuery")
    func reloadFiltersAndSearch() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let pdfSource = CapturedSource(kind: .pdf, title: "DDIA.pdf", url: nil, filePath: "/books/DDIA.pdf", appName: "PDF Expert", appBundleID: "pdf", canonicalKey: "file:/books/DDIA.pdf")
        let webSource = CapturedSource(kind: .web, title: "Swift Concurrency", url: "https://swift.org", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://swift.org")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "Fault tolerance matters", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 100)), note: "Core principle", tagNames: ["architecture"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Actor isolation guarantees safety", source: webSource, capturedAt: Date(timeIntervalSince1970: 200)), note: "", tagNames: ["swift"])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "系统架构设计原则", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 300)), note: "", tagNames: ["architecture"])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        #expect(vm.counts == LibraryCounts(all: 3, annotated: 1, unannotated: 2))
        #expect(vm.counts.all == 3)
        #expect(vm.counts.annotated == 1)
        #expect(vm.counts.unannotated == 2)
        #expect(vm.sources.count == 2)
        #expect(vm.tags.count == 2)
        #expect(vm.highlights.count == 3)

        vm.filter = .annotated
        vm.reload()
        #expect(vm.highlights.map(\.id) == [h1.id])

        vm.filter = .unannotated
        vm.reload()
        #expect(Set(vm.highlights.map(\.id)) == Set([h2.id, h3.id]))

        vm.filter = .source(h1.source.id)
        vm.reload()
        #expect(Set(vm.highlights.map(\.id)) == Set([h1.id, h3.id]))

        let swiftTagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "swift" })?.id)
        vm.filter = .tag(swiftTagID)
        vm.reload()
        #expect(vm.highlights.map(\.id) == [h2.id])

        vm.filter = .all
        vm.searchQuery = "架构"
        vm.reload()
        #expect(vm.highlights.map(\.id) == [h3.id])
    }

    @Test("updateSelectedHighlight and deleteHighlight persist edits and notify mutation hook")
    func updateAndDeleteSelectedHighlight() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Article", url: "https://example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://example.com")
        let saved = try repo.saveCaptured(CapturedPayload(quote: "Original quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()
        vm.selectedHighlightIDs = [saved.id]
        #expect(vm.primarySelectedHighlight?.id == saved.id)

        vm.updateSelectedHighlight(quote: "Updated quote", note: "Added note", tagNames: ["reading", "swift"])
        #expect(mutationCount == 1)
        #expect(vm.primarySelectedHighlight?.highlight.quote == "Updated quote")
        #expect(vm.primarySelectedHighlight?.highlight.note == "Added note")
        #expect(vm.primarySelectedHighlight?.tags.map(\.normalizedName) == ["reading", "swift"])
        #expect(vm.counts == LibraryCounts(all: 1, annotated: 1, unannotated: 0))

        vm.deleteHighlight(id: saved.id)
        #expect(mutationCount == 2)
        #expect(vm.counts == .zero)
        #expect(vm.highlights.isEmpty)
        #expect(vm.selectedHighlightIDs.isEmpty)
        #expect(vm.primarySelectedHighlight == nil)
    }

    @Test("renameSource, mergeSources, and deleteSource update sources and active filter")
    func sourceManagementOperations() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Draft.pdf", url: nil, filePath: "/draft.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/draft.pdf")
        let s2 = CapturedSource(kind: .pdf, title: "Final.pdf", url: nil, filePath: "/final.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/final.pdf")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "From draft", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "From final", source: s2, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()

        vm.renameSource(id: h1.source.id, newTitle: "Renamed Draft.pdf")
        #expect(mutationCount == 1)
        #expect(vm.sources.first(where: { $0.id == h1.source.id })?.source.title == "Renamed Draft.pdf")

        vm.filter = .source(h1.source.id)
        vm.mergeSources(from: h1.source.id, into: h2.source.id)
        #expect(mutationCount == 2)
        #expect(vm.filter == .source(h2.source.id))
        #expect(vm.sources.count == 1)
        #expect(vm.highlights.count == 2)

        vm.deleteSource(id: h2.source.id)
        #expect(mutationCount == 3)
        #expect(vm.filter == .all)
        #expect(vm.sources.isEmpty)
        #expect(vm.highlights.isEmpty)
    }

    @Test("copyHighlightText copies verbatim quote, falls back to repository, and ignores missing IDs")
    func copyHighlightTextReturnsPlainQuote() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(
            kind: .web,
            title: "Swift Guide",
            url: "https://swift.org/guide",
            filePath: nil,
            appName: "Safari",
            appBundleID: "safari",
            canonicalKey: "web:https://swift.org/guide"
        )
        let multiParagraphQuote = "Value semantics simplify reasoning.\n\nKeep state local."
        let saved = try repo.saveCaptured(
            CapturedPayload(quote: multiParagraphQuote, source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "Remember structs",
            tagNames: ["swift", "design"]
        )

        var copiedTexts: [String] = []
        let vm = LibraryViewModel(repository: repo, onCopyText: { copiedTexts.append($0) })
        vm.reload()

        let copied = vm.copyHighlightText(id: saved.id)
        #expect(copied == multiParagraphQuote)
        #expect(copiedTexts == [multiParagraphQuote])

        // Filtered out from in-memory highlights: must still fall back to repository lookup
        vm.searchQuery = "no-such-match-xyz"
        vm.reload()
        #expect(vm.highlights.isEmpty)

        let fallbackCopied = vm.copyHighlightText(id: saved.id)
        #expect(fallbackCopied == multiParagraphQuote)
        #expect(copiedTexts == [multiParagraphQuote, multiParagraphQuote])

        // Missing ID returns nil and does not invoke pasteboard callback
        #expect(vm.copyHighlightText(id: UUID()) == nil)
        #expect(copiedTexts.count == 2)
    }

    @Test("mergeSelected rejects cross-source selection with exact notice")
    func mergeSelectedRejectsCrossSource() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/b.pdf")
        let s2 = CapturedSource(kind: .web, title: "Web", url: "https://x.com", filePath: nil, appName: "Safari", appBundleID: "w", canonicalKey: "web:https://x.com")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "One", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Two", source: s2, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [h1.id, h2.id]
        #expect(vm.canMergeSelected == false)

        let undoManager = UndoManager()
        AppLocalization.withLanguage(.zhHans) {
            vm.mergeSelected(undoManager: undoManager)
        }
        #expect(vm.bannerNotice == "仅支持合并同一来源的高亮")
        #expect(vm.highlights.count == 2)
        #expect(undoManager.canUndo == false)
    }

    @Test("updateSourceMetadata persists edited title, URL, and filePath")
    func updateSourceMetadataPersistsChanges() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .pdf, title: "Old.pdf", url: nil, filePath: "/old.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/old.pdf")
        let saved = try repo.saveCaptured(CapturedPayload(quote: "Quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: { mutationCount += 1 })
        vm.reload()
        vm.selectedHighlightIDs = [saved.id]

        vm.updateSourceMetadata(
            id: saved.source.id,
            title: "Updated.pdf",
            url: "https://example.com/updated",
            filePath: "/updated.pdf"
        )

        #expect(mutationCount == 1)
        #expect(vm.primarySelectedHighlight?.source.title == "Updated.pdf")
        #expect(vm.primarySelectedHighlight?.source.url == "https://example.com/updated")
        #expect(vm.primarySelectedHighlight?.source.filePath == "/updated.pdf")
    }

    @Test("exportSource and exportAllSources write Markdown files and set status banner")
    func exportSourceAndAllSources() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Export Test", url: "https://example.com/test", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://example.com/test")
        let saved = try repo.saveCaptured(CapturedPayload(quote: "Exportable quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "Good note", tagNames: ["docs"])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("JustHighlightsUITests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let singleFile = tempDir.appendingPathComponent("single.md")
        AppLocalization.withLanguage(.zhHans) {
            vm.exportSource(saved.source.id, to: singleFile)
        }
        #expect(FileManager.default.fileExists(atPath: singleFile.path))
        let singleContent = try String(contentsOf: singleFile, encoding: .utf8)
        #expect(singleContent.contains("> Exportable quote"))
        #expect(vm.bannerNotice == "已导出 single.md")

        let batchDir = tempDir.appendingPathComponent("batch", isDirectory: true)
        AppLocalization.withLanguage(.zhHans) {
            vm.exportAllSources(to: batchDir)
        }
        let exportedFiles = try FileManager.default.contentsOfDirectory(atPath: batchDir.path)
        #expect(exportedFiles == ["Export Test.md"])
        #expect(vm.bannerNotice == "已导出 1 个 Markdown 文件")
    }

    @Test("MainWindowSession keeps LibraryRevisionBridge paired with vm and suppresses only local revisions")
    func mainWindowSessionRevisionBridgeTracksLocalVsExternalRevisions() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Sync Article", url: "https://example.com/sync", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://example.com/sync")
        let saved = try repo.saveCaptured(CapturedPayload(quote: "Initial quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        let suiteName = "justhighlights.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        let stubAX = StubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: StubFrontmostAppProvider(),
            textExtractor: StubTextExtractor(),
            sourceResolver: StubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/test.sqlite"),
            accessibility: stubAX,
            hotkeyService: StubHotkeyService()
        )

        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        session.vm.selectedHighlightIDs = [saved.id]

        // Local mutation refreshes AppState (keeping MenuBar recentHighlights synced)
        // and records post-refresh revision so MainWindow avoids redundant reload.
        session.vm.updateSelectedHighlight(quote: "Edited locally", note: "Note", tagNames: ["sync"])
        #expect(appState.libraryRevision == 1)
        #expect(appState.recentHighlights.first?.highlight.quote == "Edited locally")
        #expect(session.revisionBridge.shouldReload(for: appState.libraryRevision) == false)

        // External refresh (e.g., global capture / QuickNote / another window) triggers reload.
        appState.refreshLibraryState()
        #expect(appState.libraryRevision == 2)
        #expect(session.revisionBridge.shouldReload(for: appState.libraryRevision) == true)

        // Back-to-back local mutations before SwiftUI processes onChange still suppress redundant reload.
        session.vm.renameSource(id: saved.source.id, newTitle: "Renamed 1")
        session.vm.renameSource(id: saved.source.id, newTitle: "Renamed 2")
        #expect(appState.libraryRevision == 4)
        #expect(session.revisionBridge.shouldReload(for: appState.libraryRevision) == false)

        // If an external refresh arrives after a local mutation before onChange drains, reload is required.
        session.vm.renameSource(id: saved.source.id, newTitle: "Renamed 3")
        appState.refreshLibraryState()
        #expect(appState.libraryRevision == 6)
        #expect(session.revisionBridge.shouldReload(for: appState.libraryRevision) == true)
    }

    @Test("updateHighlight by explicit ID edits target card in board mode without requiring selection")
    func boardQuickEditUpdatesTargetHighlightWithoutSelection() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .pdf, title: "Paper.pdf", url: nil, filePath: "/paper.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/paper.pdf")
        let first = try repo.saveCaptured(CapturedPayload(quote: "First quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["alpha"])
        let second = try repo.saveCaptured(CapturedPayload(quote: "Second quote", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: { mutationCount += 1 })
        vm.reload()
        vm.toggleBoardMode()
        vm.selectedHighlightIDs = [first.id]

        // Simulate double-clicking `second` in board mode while `first` is selected (or nothing is selected).
        vm.updateHighlight(
            id: second.id,
            quote: "Second quote edited",
            note: "Board quick note",
            tagNames: ["beta", "gamma"]
        )

        #expect(vm.viewMode == .board)
        #expect(mutationCount == 1)
        let refreshedFirst = try #require(vm.highlights.first(where: { $0.id == first.id }))
        let refreshedSecond = try #require(vm.highlights.first(where: { $0.id == second.id }))
        #expect(refreshedFirst.highlight.quote == "First quote")
        #expect(refreshedSecond.highlight.quote == "Second quote edited")
        #expect(refreshedSecond.highlight.note == "Board quick note")
        #expect(refreshedSecond.tags.map(\.normalizedName) == ["beta", "gamma"])

        // Also works with completely empty selection.
        vm.selectedHighlightIDs = []
        vm.updateHighlight(id: first.id, quote: "First edited", note: "Note 1", tagNames: ["alpha"])
        #expect(mutationCount == 2)
        #expect(vm.highlights.first(where: { $0.id == first.id })?.highlight.quote == "First edited")
    }

    @Test("mergeDrag ignores self-drop without setting bannerNotice or registering undo")
    func mergeDragIgnoresSelfDrop() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Doc", url: "https://example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://example.com")
        let card = try repo.saveCaptured(CapturedPayload(quote: "Solo card", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        let undoManager = UndoManager()

        vm.mergeDrag(targetID: card.id, droppedID: card.id, undoManager: undoManager)
        #expect(vm.bannerNotice == nil)
        #expect(vm.highlights.count == 1)
        #expect(vm.highlights[0].highlight.quote == "Solo card")
        #expect(undoManager.canUndo == false)
    }

    @Test("Merge and undo prune selectedHighlightIDs against active filter and searchQuery")
    func mergeAndUndoPruneSelectionUnderActiveFilterAndSearch() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/book.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/book.pdf")
        let annotated = try repo.saveCaptured(
            CapturedPayload(quote: "Alpha passage", source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "Existing note",
            tagNames: []
        )
        let unannotated = try repo.saveCaptured(
            CapturedPayload(quote: "Beta passage", source: src, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        let undoManager = UndoManager()

        // Merge while unfiltered: merged highlight keeps "Existing note" (annotated).
        vm.mergeDrag(targetID: annotated.id, droppedID: unannotated.id, undoManager: undoManager)
        #expect(vm.selectedHighlightIDs == [annotated.id])

        // Switch to .unannotated filter, then undo: only `unannotated` is visible, so `annotated` must not be selected.
        vm.filter = .unannotated
        vm.reload()
        #expect(vm.highlights.isEmpty)

        undoManager.undo()
        #expect(vm.highlights.map(\.id) == [unannotated.id])
        #expect(vm.selectedHighlightIDs == [unannotated.id])

        // Redo under .unannotated filter: merged highlight is annotated (invisible), so selection must be empty.
        undoManager.redo()
        #expect(vm.highlights.isEmpty)
        #expect(vm.selectedHighlightIDs.isEmpty)

        // Switch to searchQuery matching only "Beta", then undo: only `unannotated` matches and is selected.
        vm.filter = .all
        vm.searchQuery = "Beta"
        vm.reload()
        #expect(vm.highlights.map(\.id) == [annotated.id])

        undoManager.undo()
        #expect(vm.highlights.map(\.id) == [unannotated.id])
        #expect(vm.selectedHighlightIDs == [unannotated.id])
    }

    @Test("Merge undo registration does not strongly retain UndoManager in a cycle")
    func undoManagerDeallocatesWithoutRetainCycle() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/book.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/book.pdf")
        let a = try repo.saveCaptured(CapturedPayload(quote: "One", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let b = try repo.saveCaptured(CapturedPayload(quote: "Two", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        weak var weakUndoManager: UndoManager?
        autoreleasepool {
            let undoManager = UndoManager()
            weakUndoManager = undoManager
            vm.mergeDrag(targetID: a.id, droppedID: b.id, undoManager: undoManager)
            undoManager.undo()
        }
        #expect(weakUndoManager == nil)
    }

    @Test("updateHighlight and updateSourceMetadata ignore not-found errors only when ignoreNotFound is true")
    func ignoreNotFoundFlagForBackgroundFlushes() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        vm.updateHighlight(id: UUID(), quote: "Deleted", note: "", tagNames: [], ignoreNotFound: true)
        #expect(vm.bannerNotice == nil)

        vm.updateSourceMetadata(id: UUID(), title: "Deleted", url: nil, filePath: nil, ignoreNotFound: true)
        #expect(vm.bannerNotice == nil)

        AppLocalization.withLanguage(.zhHans) {
            vm.updateHighlight(id: UUID(), quote: "Deleted", note: "", tagNames: [], ignoreNotFound: false)
        }
        #expect(vm.bannerNotice == "保存高亮失败：找不到指定的高亮记录")
    }

    @Test("deleteHighlights removes cross-source selection, refreshes state, and fires onMutation once")
    func batchDeleteHighlightsUpdatesStateSelectionAndMutationOnce() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .web, title: "Site A", url: "https://a.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://a.example.com")
        let s2 = CapturedSource(kind: .pdf, title: "Doc B.pdf", url: nil, filePath: "/b.pdf", appName: "Preview", appBundleID: "preview", canonicalKey: "file:/b.pdf")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "A1", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "n1", tagNames: ["alpha"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "A2", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["alpha"])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "B1", source: s2, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: ["beta"])
        let h4 = try repo.saveCaptured(CapturedPayload(quote: "B2", source: s2, capturedAt: Date(timeIntervalSince1970: 40)), note: "n4", tagNames: ["beta"])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()
        vm.selectedHighlightIDs = [h1.id, h3.id, h4.id]

        vm.deleteHighlights(ids: [h1.id, h3.id])

        #expect(mutationCount == 1)
        #expect(vm.bannerNotice == nil)
        #expect(Set(vm.highlights.map(\.id)) == Set([h2.id, h4.id]))
        #expect(vm.selectedHighlightIDs == [h4.id])
        #expect(vm.counts == LibraryCounts(all: 2, annotated: 1, unannotated: 1))
        #expect(vm.sources.first(where: { $0.id == h1.source.id })?.highlightCount == 1)
        #expect(vm.sources.first(where: { $0.id == h3.source.id })?.highlightCount == 1)
    }

    @Test("deleteHighlights resets active tag filter when orphan tag is pruned and ignores empty set")
    func batchDeleteHighlightsResetsRemovedTagFilterAndIgnoresEmptySet() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Guide", url: "https://guide.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://guide.example.com")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "Tagged 1", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["ephemeral"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Tagged 2", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["ephemeral"])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "Other", source: src, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: ["keeper"])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()

        // Empty set does nothing and does not notify mutation hook
        vm.deleteHighlights(ids: [])
        #expect(mutationCount == 0)
        #expect(vm.highlights.count == 3)

        let ephemeralTagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "ephemeral" })?.id)
        vm.filter = .tag(ephemeralTagID)
        vm.reload()
        #expect(Set(vm.highlights.map(\.id)) == Set([h1.id, h2.id]))

        vm.selectedHighlightIDs = [h1.id, h2.id]
        vm.deleteHighlights(ids: [h1.id, h2.id])

        #expect(mutationCount == 1)
        #expect(vm.filter == .all)
        #expect(vm.tags.map(\.tag.normalizedName) == ["keeper"])
        #expect(vm.highlights.map(\.id) == [h3.id])
        #expect(vm.selectedHighlightIDs.isEmpty)
    }

    @Test("deleteHighlights sets error banner and preserves selection when repository throws")
    func batchDeleteHighlightsSetsBannerNoticeOnFailure() throws {
        let inner = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Guide", url: "https://fail.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://fail.example.com")
        let h1 = try inner.saveCaptured(CapturedPayload(quote: "Q1", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try inner.saveCaptured(CapturedPayload(quote: "Q2", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let failingRepo = FailingDeleteRepository(inner: inner)
        var mutationCount = 0
        let vm = LibraryViewModel(repository: failingRepo, onMutation: {
            mutationCount += 1
        })
        vm.reload()
        vm.selectedHighlightIDs = [h1.id, h2.id]

        AppLocalization.withLanguage(.zhHans) {
            vm.deleteHighlights(ids: [h1.id, h2.id])
        }

        #expect(mutationCount == 0)
        #expect(vm.bannerNotice?.hasPrefix("删除高亮失败：") == true)
        #expect(vm.selectedHighlightIDs == [h1.id, h2.id])
        #expect(vm.highlights.count == 2)
    }

    @Test("focusHighlight always switches to target source, clears search, selects highlight, and requests scroll")
    func focusHighlightSwitchesFromAllOtherSourceTagAndSearch() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(kind: .web, title: "Source A", url: "https://a.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://a.example.com")
        let sourceB = CapturedSource(kind: .web, title: "Source B", url: "https://b.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://b.example.com")

        let a1 = try repo.saveCaptured(CapturedPayload(quote: "Alpha quote", source: sourceA, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let b1 = try repo.saveCaptured(CapturedPayload(quote: "Beta quote", source: sourceB, capturedAt: Date(timeIntervalSince1970: 20)), note: "note", tagNames: ["reading"])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        // Starting from another source (Source B) + active search query
        vm.filter = .source(b1.source.id)
        vm.searchQuery = "Beta"
        vm.reload()
        vm.selectedHighlightIDs = [b1.id]

        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.searchQuery.isEmpty)
        #expect(vm.viewMode == .list)
        #expect(vm.isInspectorVisible == true)
        #expect(vm.selectedHighlightIDs == [a1.id])
        #expect(vm.primarySelectedHighlight?.id == a1.id)
        #expect(vm.scrollRequest?.highlightID == a1.id)

        // Starting from a tag filter that excludes a1
        let tagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "reading" })?.id)
        vm.filter = .tag(tagID)
        vm.reload()
        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.selectedHighlightIDs == [a1.id])

        // Starting from .all also switches to a1's source
        vm.filter = .all
        vm.reload()
        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.selectedHighlightIDs == [a1.id])
    }

    @Test("focusHighlight exits board mode, forces inspector visible, and refreshes PDF local file status")
    func focusHighlightFromBoardAndHiddenInspectorSwitchesToSourceSelectsAndRefreshesFileStatus() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let missingPDFPath = "/tmp/justhighlights-nonexistent-\(UUID().uuidString).pdf"
        let pdfSource = CapturedSource(kind: .pdf, title: "Paper.pdf", url: nil, filePath: missingPDFPath, appName: "Preview", appBundleID: "preview", canonicalKey: "file:\(missingPDFPath)")

        let saved = try repo.saveCaptured(CapturedPayload(quote: "PDF quote", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 50)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.isInspectorVisible = false
        vm.toggleBoardMode()
        #expect(vm.viewMode == .board)
        #expect(vm.isInspectorVisible == false)

        #expect(vm.focusHighlight(id: saved.id) == true)
        #expect(vm.viewMode == .list)
        #expect(vm.isInspectorVisible == true)
        #expect(vm.filter == .source(saved.source.id))
        #expect(vm.selectedHighlightIDs == [saved.id])
        #expect(vm.localFileStatus(for: saved.source.id) == .missing(lastKnownPath: missingPDFPath))
        #expect(vm.scrollRequest?.highlightID == saved.id)
    }

    @Test("consumeScrollRequest only clears matching scroll request ID")
    func focusHighlightScrollRequestConsumptionMatchesRequestID() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .app, title: "Notes", url: nil, filePath: nil, appName: "Notes", appBundleID: "notes", canonicalKey: "app:notes:Notes")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "One", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Two", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        #expect(vm.focusHighlight(id: h1.id) == true)
        let firstScroll = try #require(vm.scrollRequest)
        #expect(firstScroll.highlightID == h1.id)

        #expect(vm.focusHighlight(id: h2.id) == true)
        let secondScroll = try #require(vm.scrollRequest)
        #expect(secondScroll.highlightID == h2.id)
        #expect(secondScroll.id != firstScroll.id)

        vm.consumeScrollRequest(id: firstScroll.id)
        #expect(vm.scrollRequest == secondScroll)

        vm.consumeScrollRequest(id: secondScroll.id)
        #expect(vm.scrollRequest == nil)
    }

    @Test("focusHighlight returns false and preserves view state when highlight is missing or repository throws")
    func focusHighlightReturnsFalseWithoutMutatingStateWhenMissingOrFailing() throws {
        let inner = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Site", url: "https://site.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://site.example.com")
        let existing = try inner.saveCaptured(CapturedPayload(quote: "Surviving", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: inner)
        vm.filter = .unannotated
        vm.searchQuery = "Surviving"
        vm.isInspectorVisible = false
        vm.reload()
        vm.selectedHighlightIDs = [existing.id]

        #expect(vm.focusHighlight(id: UUID()) == false)
        #expect(vm.filter == .unannotated)
        #expect(vm.searchQuery == "Surviving")
        #expect(vm.isInspectorVisible == false)
        #expect(vm.selectedHighlightIDs == [existing.id])
        #expect(vm.scrollRequest == nil)
        #expect(vm.bannerNotice == nil)

        let failingVM = LibraryViewModel(repository: FailingFetchHighlightRepository(inner: inner))
        failingVM.filter = .unannotated
        failingVM.searchQuery = "Surviving"
        failingVM.isInspectorVisible = false
        failingVM.reload()
        failingVM.selectedHighlightIDs = [existing.id]

        AppLocalization.withLanguage(.zhHans) {
            #expect(failingVM.focusHighlight(id: existing.id) == false)
        }
        #expect(failingVM.filter == .unannotated)
        #expect(failingVM.searchQuery == "Surviving")
        #expect(failingVM.isInspectorVisible == false)
        #expect(failingVM.selectedHighlightIDs == [existing.id])
        #expect(failingVM.scrollRequest == nil)
        #expect(failingVM.bannerNotice?.hasPrefix("定位高亮失败：") == true)
    }

    @Test("Review Focus #4: reload pruning, mergeSources, and deleteSources preserve annotationScope == .annotated")
    func reloadPruningMergeAndDeleteSourcesPreserveAnnotatedScope() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(kind: .web, title: "Annotated Alpha", url: "https://a.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://a.example.com")
        let sourceB = CapturedSource(kind: .web, title: "Annotated Beta", url: "https://b.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://b.example.com")
        let sourceC = CapturedSource(kind: .web, title: "Annotated Gamma", url: "https://c.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://c.example.com")
        let sourceD = CapturedSource(kind: .web, title: "Annotated Delta", url: "https://d.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://d.example.com")

        let hA = try repo.saveCaptured(CapturedPayload(quote: "Quote A", source: sourceA, capturedAt: Date(timeIntervalSince1970: 100)), note: "Note A", tagNames: ["tag1", "tag2"])
        let hB = try repo.saveCaptured(CapturedPayload(quote: "Quote B", source: sourceB, capturedAt: Date(timeIntervalSince1970: 200)), note: "Note B", tagNames: ["tag1", "tag2"])
        let hC = try repo.saveCaptured(CapturedPayload(quote: "Quote C", source: sourceC, capturedAt: Date(timeIntervalSince1970: 300)), note: "Note C", tagNames: ["tag2"])
        let hD = try repo.saveCaptured(CapturedPayload(quote: "Quote D", source: sourceD, capturedAt: Date(timeIntervalSince1970: 400)), note: "Note D", tagNames: ["tag2"])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        #expect(vm.counts == LibraryCounts(all: 4, annotated: 4, unannotated: 0))

        let sA = hA.source.id
        let sB = hB.source.id
        let sC = hC.source.id
        let tag1 = try #require(vm.tags.first(where: { $0.tag.normalizedName == "tag1" })?.id)
        let tag2 = try #require(vm.tags.first(where: { $0.tag.normalizedName == "tag2" })?.id)

        // 1. reload() prunes externally deleted source and orphan tag while preserving .annotated
        vm.filter = HighlightFilter(annotationScope: .annotated, sourceIDs: [sA, sB], tagIDs: [tag1, tag2])
        vm.reload()
        try repo.deleteSource(id: sA)
        vm.reload()
        #expect(vm.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [sB], tagIDs: [tag1, tag2]))

        _ = try repo.updateHighlight(id: hB.id, quote: hB.highlight.quote, note: "Note B", tagNames: ["tag2"])
        vm.reload()
        #expect(vm.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [sB], tagIDs: [tag2]))

        // 2. mergeSources preserves .annotated and tagIDs
        vm.filter = HighlightFilter(annotationScope: .annotated, sourceIDs: [sB, sC], tagIDs: [tag2])
        vm.reload()
        vm.mergeSources(from: [sB, sC], into: sB)
        #expect(vm.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [sB], tagIDs: [tag2]))
        #expect(Set(vm.highlights.map(\.id)) == Set([hB.id, hC.id]))

        // 3. deleteSources preserves .annotated and tagIDs (sD still holds tag2)
        vm.deleteSources(ids: [sB])
        #expect(vm.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [], tagIDs: [tag2]))
        #expect(vm.highlights.map(\.id) == [hD.id])
        #expect(vm.counts == LibraryCounts(all: 1, annotated: 1, unannotated: 0))
    }
}

private struct StubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct StubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct StubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct StubSourceResolver: SourceResolving, Sendable {
    func resolve(app: FrontmostAppInfo) -> CapturedSource {
        CapturedSource(
            kind: .app,
            title: app.name,
            url: nil,
            filePath: nil,
            appName: app.name,
            appBundleID: app.bundleID,
            canonicalKey: "app:\(app.bundleID):\(app.name)"
        )
    }
}

private struct StubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}

private struct FailingDeleteRepository: HighlightRepository, Sendable {
    private enum SimulatedFailure: Error, LocalizedError, Sendable {
        case deleteFailed

        var errorDescription: String? {
            "模拟删除失败"
        }
    }

    let inner: any HighlightRepository

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.saveCaptured(payload, note: note, tagNames: tagNames)
    }

    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail] {
        try inner.fetchHighlights(filter: filter, searchQuery: searchQuery)
    }

    func fetchHighlight(id: UUID) throws -> HighlightDetail? {
        try inner.fetchHighlight(id: id)
    }

    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail] {
        try inner.fetchRecentHighlights(limit: limit)
    }

    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.updateHighlight(id: id, quote: quote, note: note, tagNames: tagNames)
    }

    func deleteHighlight(id: UUID) throws {
        throw SimulatedFailure.deleteFailed
    }

    func deleteHighlights(ids: Set<UUID>) throws {
        throw SimulatedFailure.deleteFailed
    }

    func deleteHighlightAndPruneEmptySource(id: UUID) throws {
        try inner.deleteHighlightAndPruneEmptySource(id: id)
    }

    func fetchSourceSummaries() throws -> [SourceSummary] {
        try inner.fetchSourceSummaries()
    }

    func fetchTagSummaries() throws -> [TagSummary] {
        try inner.fetchTagSummaries()
    }

    func fetchCounts() throws -> LibraryCounts {
        try inner.fetchCounts()
    }

    func renameSource(id: UUID, newTitle: String) throws {
        try inner.renameSource(id: id, newTitle: newTitle)
    }

    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws {
        try inner.updateSourceMetadata(id: id, title: title, url: url, filePath: filePath)
    }

    func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution {
        try inner.resolveLocalFile(sourceID: sourceID)
    }

    func relocateSourceFile(id: UUID, newPath: String) throws -> Source {
        try inner.relocateSourceFile(id: id, newPath: newPath)
    }

    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceID, into: targetSourceID)
    }

    func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceIDs, into: targetSourceID)
    }

    func deleteSource(id: UUID) throws {
        try inner.deleteSource(id: id)
    }

    func deleteSources(ids: Set<UUID>) throws {
        try inner.deleteSources(ids: ids)
    }

    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsDrag(targetID: targetID, droppedID: droppedID)
    }

    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsSelection(ids: ids)
    }

    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail] {
        try inner.restoreMergeSnapshot(snapshot)
    }
}

private struct FailingFetchHighlightRepository: HighlightRepository, Sendable {
    private enum SimulatedFailure: Error, LocalizedError, Sendable {
        case fetchFailed

        var errorDescription: String? {
            "模拟读取失败"
        }
    }

    let inner: any HighlightRepository

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.saveCaptured(payload, note: note, tagNames: tagNames)
    }

    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail] {
        try inner.fetchHighlights(filter: filter, searchQuery: searchQuery)
    }

    func fetchHighlight(id: UUID) throws -> HighlightDetail? {
        throw SimulatedFailure.fetchFailed
    }

    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail] {
        try inner.fetchRecentHighlights(limit: limit)
    }

    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.updateHighlight(id: id, quote: quote, note: note, tagNames: tagNames)
    }

    func deleteHighlight(id: UUID) throws {
        try inner.deleteHighlight(id: id)
    }

    func deleteHighlights(ids: Set<UUID>) throws {
        try inner.deleteHighlights(ids: ids)
    }

    func deleteHighlightAndPruneEmptySource(id: UUID) throws {
        try inner.deleteHighlightAndPruneEmptySource(id: id)
    }

    func fetchSourceSummaries() throws -> [SourceSummary] {
        try inner.fetchSourceSummaries()
    }

    func fetchTagSummaries() throws -> [TagSummary] {
        try inner.fetchTagSummaries()
    }

    func fetchCounts() throws -> LibraryCounts {
        try inner.fetchCounts()
    }

    func renameSource(id: UUID, newTitle: String) throws {
        try inner.renameSource(id: id, newTitle: newTitle)
    }

    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws {
        try inner.updateSourceMetadata(id: id, title: title, url: url, filePath: filePath)
    }

    func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution {
        try inner.resolveLocalFile(sourceID: sourceID)
    }

    func relocateSourceFile(id: UUID, newPath: String) throws -> Source {
        try inner.relocateSourceFile(id: id, newPath: newPath)
    }

    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceID, into: targetSourceID)
    }

    func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceIDs, into: targetSourceID)
    }

    func deleteSource(id: UUID) throws {
        try inner.deleteSource(id: id)
    }

    func deleteSources(ids: Set<UUID>) throws {
        try inner.deleteSources(ids: ids)
    }

    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsDrag(targetID: targetID, droppedID: droppedID)
    }

    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsSelection(ids: ids)
    }

    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail] {
        try inner.restoreMergeSnapshot(snapshot)
    }
}
