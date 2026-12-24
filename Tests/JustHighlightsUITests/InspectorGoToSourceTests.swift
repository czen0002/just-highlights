import AppKit
import AppLocalization
import Foundation
import SwiftUI
import Testing
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("Inspector Go to Source & Open File", .serialized)
@MainActor
struct InspectorGoToSourceTests {
    @Test("canGoToSource covers all filter and searchQuery combinations")
    func canGoToSourceCoversAllFilterAndSearchCombinations() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .pdf,
            title: "Book A.pdf",
            url: nil,
            filePath: "/books/BookA.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/BookA.pdf"
        )
        let sourceBInput = CapturedSource(
            kind: .web,
            title: "Article B",
            url: "https://example.com/b",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/b"
        )

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "Swift concurrency quote", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: ["swift"]
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "Web quote B", source: sourceBInput, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "Note B",
            tagNames: []
        )

        let sourceA = hA.source
        let sourceB = hB.source
        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        let tagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "swift" })?.id)

        vm.searchQuery = ""
        vm.filter = .all
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .annotated
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .unannotated
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .tag(tagID)
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .sources([sourceA.id, sourceB.id])
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .source(sourceB.id)
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .source(sourceA.id)
        vm.searchQuery = "swift"
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = .source(sourceA.id)
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == false)

        vm.filter = .source(sourceA.id)
        vm.searchQuery = "   \n\t "
        #expect(vm.canGoToSource(sourceID: sourceA.id) == false)

        vm.filter = .sources([sourceA.id])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == false)

        // Review Focus #4: single-source combined with tag, annotated, or unannotated stays enabled,
        // and focusHighlight resets to pure .source(sourceA.id).
        vm.filter = HighlightFilter(sourceIDs: [sourceA.id], tagIDs: [tagID])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = HighlightFilter(annotationScope: .annotated, sourceIDs: [sourceA.id])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = HighlightFilter(annotationScope: .annotated, sourceIDs: [sourceA.id], tagIDs: [tagID])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        #expect(vm.focusHighlight(id: hA.id) == true)
        #expect(vm.filter == .source(sourceA.id))
        #expect(vm.canGoToSource(sourceID: sourceA.id) == false)

        vm.filter = HighlightFilter(annotationScope: .unannotated, sourceIDs: [sourceA.id])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        vm.filter = HighlightFilter(annotationScope: .unannotated, sourceIDs: [sourceA.id], tagIDs: [tagID])
        vm.searchQuery = ""
        #expect(vm.canGoToSource(sourceID: sourceA.id) == true)

        #expect(vm.focusHighlight(id: hA.id) == true)
        #expect(vm.filter == .source(sourceA.id))
        #expect(vm.canGoToSource(sourceID: sourceA.id) == false)
    }

    @Test("focusHighlight emits and consumes sidebarScrollRequest across filters and search")
    func focusHighlightEmitsAndConsumesSidebarScrollRequestAcrossFilters() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .pdf,
            title: "Book A.pdf",
            url: nil,
            filePath: "/books/BookA.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/BookA.pdf"
        )
        let sourceBInput = CapturedSource(
            kind: .web,
            title: "Article B",
            url: "https://example.com/b",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/b"
        )

        let hA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Highlight A1 unannotated", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Highlight A2 annotated", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "Existing note",
            tagNames: []
        )
        let hB1 = try repo.saveCaptured(
            CapturedPayload(quote: "Highlight B1", source: sourceBInput, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        let sourceA = hA1.source
        let sourceB = hB1.source
        let vm = LibraryViewModel(repository: repo)

        // 1. From .unannotated
        vm.filter = .unannotated
        vm.reload()
        #expect(vm.focusHighlight(id: hA1.id) == true)
        #expect(vm.filter == .source(sourceA.id))
        #expect(vm.searchQuery == "")
        #expect(vm.selectedHighlightIDs == [hA1.id])
        #expect(vm.scrollRequest?.highlightID == hA1.id)
        #expect(vm.sidebarScrollRequest?.sourceID == sourceA.id)
        let firstRequestID = try #require(vm.sidebarScrollRequest?.id)

        // 2. From multi-source .sources([A, B]) with active searchQuery
        vm.filter = .sources([sourceA.id, sourceB.id])
        vm.searchQuery = "A1"
        vm.reload()
        #expect(vm.focusHighlight(id: hA1.id) == true)
        #expect(vm.filter == .source(sourceA.id))
        #expect(vm.searchQuery == "")
        #expect(vm.selectedHighlightIDs == [hA1.id])
        #expect(vm.sidebarScrollRequest?.sourceID == sourceA.id)
        let secondRequestID = try #require(vm.sidebarScrollRequest?.id)
        #expect(secondRequestID != firstRequestID)

        // 3. From .source(A) with active searchQuery
        vm.filter = .source(sourceA.id)
        vm.searchQuery = "A1"
        vm.reload()
        #expect(vm.highlights.count == 1)
        #expect(vm.focusHighlight(id: hA1.id) == true)
        #expect(vm.searchQuery == "")
        #expect(vm.highlights.count == 2)
        #expect(vm.selectedHighlightIDs == [hA1.id])
        #expect(vm.sidebarScrollRequest?.sourceID == sourceA.id)

        // 4. Consuming with mismatched ID preserves request; matching ID clears it
        let activeID = try #require(vm.sidebarScrollRequest?.id)
        vm.consumeSidebarScrollRequest(id: UUID())
        #expect(vm.sidebarScrollRequest?.id == activeID)

        vm.consumeSidebarScrollRequest(id: activeID)
        #expect(vm.sidebarScrollRequest == nil)
    }

    @Test("focusHighlight failure leaves filter, search, selection, and sidebarScrollRequest unchanged")
    func focusHighlightFailureLeavesSidebarScrollRequestUnchanged() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .web,
            title: "Article A",
            url: "https://example.com/a",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/a"
        )
        let hA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Keep me", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        #expect(vm.focusHighlight(id: hA1.id) == true)
        let existingScrollRequest = vm.scrollRequest
        let existingSidebarScrollRequest = vm.sidebarScrollRequest
        #expect(existingSidebarScrollRequest?.sourceID == hA1.source.id)

        vm.filter = .unannotated
        vm.searchQuery = "keep"
        vm.selectedHighlightIDs = [hA1.id]

        #expect(vm.focusHighlight(id: UUID()) == false)
        #expect(vm.filter == .unannotated)
        #expect(vm.searchQuery == "keep")
        #expect(vm.selectedHighlightIDs == [hA1.id])
        #expect(vm.scrollRequest == existingScrollRequest)
        #expect(vm.sidebarScrollRequest == existingSidebarScrollRequest)

        let throwingRepo = ThrowingFetchHighlightRepository(inner: repo)
        let throwingVM = LibraryViewModel(repository: throwingRepo)
        throwingVM.filter = .unannotated
        throwingVM.searchQuery = "keep"
        throwingVM.reload()
        #expect(throwingVM.sidebarScrollRequest == nil)

        #expect(throwingVM.focusHighlight(id: hA1.id) == false)
        #expect(throwingVM.filter == .unannotated)
        #expect(throwingVM.searchQuery == "keep")
        #expect(throwingVM.scrollRequest == nil)
        #expect(throwingVM.sidebarScrollRequest == nil)
    }

    @Test("performGoToSource flushes pending note from unannotated and aborts on flush failure")
    func performGoToSourceFlushesPendingNoteFromUnannotatedAndAbortsOnFlushFailure() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .web,
            title: "Article A",
            url: "https://example.com/a",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/a"
        )
        let h = try repo.saveCaptured(
            CapturedPayload(quote: "Unannotated quote", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        let vm = LibraryViewModel(repository: repo)
        vm.filter = .unannotated
        vm.reload()
        vm.selectedHighlightIDs = [h.id]

        let navigated = HighlightInspectorView.performGoToSource(
            highlightID: h.id,
            flushPendingEdits: {
                vm.updateHighlight(id: h.id, quote: h.highlight.quote, note: "Added note", tagNames: [])
                #expect(vm.highlights.isEmpty)
                return true
            },
            focusHighlight: { vm.focusHighlight(id: $0) }
        )

        #expect(navigated == true)
        #expect(vm.filter == .source(h.source.id))
        #expect(vm.selectedHighlightIDs == [h.id])
        #expect(vm.primarySelectedHighlight?.highlight.note == "Added note")
        #expect(vm.sidebarScrollRequest?.sourceID == h.source.id)

        vm.filter = .all
        vm.reload()
        if let req = vm.scrollRequest {
            vm.consumeScrollRequest(id: req.id)
        }
        if let req = vm.sidebarScrollRequest {
            vm.consumeSidebarScrollRequest(id: req.id)
        }

        var focusCalled = false
        let aborted = HighlightInspectorView.performGoToSource(
            highlightID: h.id,
            flushPendingEdits: { false },
            focusHighlight: { id in
                focusCalled = true
                return vm.focusHighlight(id: id)
            }
        )

        #expect(aborted == false)
        #expect(focusCalled == false)
        #expect(vm.filter == .all)
        #expect(vm.sidebarScrollRequest == nil)
    }

    @Test("inspector toolbar Go to Source button state and click behavior")
    func inspectorToolbarGoToSourceButtonStateAndClickBehavior() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .pdf,
            title: "Book A.pdf",
            url: nil,
            filePath: "/books/BookA.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/BookA.pdf"
        )
        let sourceBInput = CapturedSource(
            kind: .web,
            title: "Article B",
            url: "https://example.com/b",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/b"
        )

        let hA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Alpha A1 quote", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Beta A2 quote", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )
        let hB1 = try repo.saveCaptured(
            CapturedPayload(quote: "Gamma B1 A1 quote", source: sourceBInput, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        let sourceA = hA1.source
        let sourceB = hB1.source
        let vm = LibraryViewModel(repository: repo)
        vm.filter = .sources([sourceA.id, sourceB.id])
        vm.searchQuery = "A1"
        vm.reload()
        vm.selectedHighlightIDs = [hA1.id]

        let window = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm).environment(\.appLanguage, .en),
            size: NSSize(width: 360, height: 820)
        )
        defer { window.close() }

        // Verify exact SwiftUI toolbar button label & enabled state from view tree
        let initialButtons = inspectButtons(in: HighlightInspectorView(vm: vm), language: .en)
        #expect(initialButtons.contains(where: { $0.title == "Go to Source" && $0.isEnabled == true }))
        #expect(!initialButtons.contains(where: { $0.title == "Open Source" }))

        // Locate the rendered "Go to Source" button frame in the hosted NSWindow (2nd toolbar button after "Copy Text")
        let toolbarButtons = hostedToolbarButtonViews(in: window)
        #expect(toolbarButtons.count == 3)
        let goToSourceView = toolbarButtons[1]

        // Click the real rendered "Go to Source" button via AppKit mouse events
        clickViewCenter(goToSourceView, in: window)
        renderWindow(window)

        #expect(vm.filter == .source(sourceA.id))
        #expect(vm.searchQuery == "")
        #expect(vm.selectedHighlightIDs == [hA1.id])
        #expect(vm.scrollRequest?.highlightID == hA1.id)
        #expect(vm.sidebarScrollRequest?.sourceID == sourceA.id)

        // Verify disabled state in SwiftUI view tree and confirm clicking while disabled is a no-op
        let disabledButtons = inspectButtons(in: HighlightInspectorView(vm: vm), language: .en)
        #expect(disabledButtons.contains(where: { $0.title == "Go to Source" && $0.isEnabled == false }))
        if let req = vm.scrollRequest {
            vm.consumeScrollRequest(id: req.id)
        }
        if let req = vm.sidebarScrollRequest {
            vm.consumeSidebarScrollRequest(id: req.id)
        }
        clickViewCenter(goToSourceView, in: window)
        renderWindow(window)
        #expect(vm.scrollRequest == nil)
        #expect(vm.sidebarScrollRequest == nil)

        // Non-empty search query re-enables "Go to Source" and clicking clears search + emits scroll requests
        vm.searchQuery = "A1"
        renderWindow(window)

        let reenabledButtons = inspectButtons(in: HighlightInspectorView(vm: vm), language: .en)
        #expect(reenabledButtons.contains(where: { $0.title == "Go to Source" && $0.isEnabled == true }))
        clickViewCenter(goToSourceView, in: window)
        renderWindow(window)
        #expect(vm.searchQuery == "")
        #expect(vm.scrollRequest?.highlightID == hA1.id)
        #expect(vm.sidebarScrollRequest?.sourceID == sourceA.id)
    }

    @Test("inspector local file row replaces Reveal in Finder with 打开文件 while keeping web 打开链接")
    func inspectorLocalFileRowReplacesRevealWithOpenFileWhileKeepingWebOpenLink() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-open-file-test-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("Sample.pdf", isDirectory: false)
        try Data("%PDF-1.4\n".utf8).write(to: pdfURL)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let pdfSource = CapturedSource(
            kind: .pdf,
            title: "Sample.pdf",
            url: nil,
            filePath: pdfURL.path,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:\(pdfURL.path)"
        )
        let webSource = CapturedSource(
            kind: .web,
            title: "Web Article",
            url: "https://example.com/article",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/article"
        )

        let pdfHighlight = try repo.saveCaptured(
            CapturedPayload(quote: "PDF quote", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let webHighlight = try repo.saveCaptured(
            CapturedPayload(quote: "Web quote", source: webSource, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )

        var openedURLs: [URL] = []
        var revealedURLs: [URL] = []
        let vm = LibraryViewModel(
            repository: repo,
            onOpenURL: { url in openedURLs.append(url) },
            onRevealFile: { url in revealedURLs.append(url) }
        )
        vm.reload()
        vm.selectedHighlightIDs = [pdfHighlight.id]

        let window = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm).environment(\.appLanguage, .zhHans),
            size: NSSize(width: 360, height: 960)
        )
        defer { window.close() }

        // Verify exact SwiftUI button titles for PDF local file row
        let pdfButtons = inspectButtons(in: HighlightInspectorView(vm: vm), language: .zhHans)
        #expect(pdfButtons.contains(where: { $0.title == "打开文件" }))
        #expect(!pdfButtons.contains(where: { $0.title == "Reveal in Finder" }))

        let pdfLinkButtons = hostedLinkButtons(in: window)
        #expect(pdfLinkButtons.count == 1, "Expected local file link button (打开文件) in PDF inspector")
        let openFileButton = try #require(pdfLinkButtons.first)
        #expect(openFileButton.isEnabled == true)

        clickViewCenter(openFileButton, in: window)
        renderWindow(window)

        #expect(openedURLs.map { $0.resolvingSymlinksInPath() } == [pdfURL.resolvingSymlinksInPath()])
        #expect(revealedURLs.isEmpty)

        vm.selectedHighlightIDs = [webHighlight.id]
        renderWindow(window)

        let webButtons = inspectButtons(in: HighlightInspectorView(vm: vm), language: .zhHans)
        #expect(webButtons.contains(where: { $0.title == "打开链接" }))
        let webLinkButtons = hostedLinkButtons(in: window)
        #expect(webLinkButtons.count == 1, "Expected web URL link button (打开链接) in web inspector")
        #expect(webLinkButtons.first?.isEnabled == true)
    }

    @Test("SidebarView consumes pending sidebarScrollRequest on appear and on change")
    func sidebarViewConsumesPendingSidebarScrollRequestOnAppearAndChange() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceAInput = CapturedSource(
            kind: .pdf,
            title: "Book A.pdf",
            url: nil,
            filePath: "/books/BookA.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/BookA.pdf"
        )
        let sourceBInput = CapturedSource(
            kind: .web,
            title: "Article B",
            url: "https://example.com/b",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/b"
        )

        let hA1 = try repo.saveCaptured(
            CapturedPayload(quote: "Quote A1", source: sourceAInput, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let hB1 = try repo.saveCaptured(
            CapturedPayload(quote: "Quote B1", source: sourceBInput, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        #expect(vm.focusHighlight(id: hA1.id) == true)
        #expect(vm.sidebarScrollRequest?.sourceID == hA1.source.id)

        let window = makeHostedWindow(
            rootView: SidebarView(vm: vm),
            size: NSSize(width: 240, height: 600)
        )
        defer { window.close() }

        #expect(vm.sidebarScrollRequest == nil)

        #expect(vm.focusHighlight(id: hB1.id) == true)
        pumpMainRunLoop()
        window.layoutIfNeeded()
        pumpMainRunLoop()

        #expect(vm.sidebarScrollRequest == nil)
        #expect(vm.filter == .source(hB1.source.id))
    }

    // MARK: - Hosting & Inspection Helpers

    private struct InspectedSwiftUIButton {
        let title: String
        let isEnabled: Bool
    }

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.setContentSize(size)
        window.orderBack(nil)
        renderWindow(window)
        return window
    }

    private func renderWindow(_ window: NSWindow) {
        window.layoutIfNeeded()
        pumpMainRunLoop()
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        pumpMainRunLoop()
    }

    private func pumpMainRunLoop(duration: TimeInterval = 0.08) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }

    /// Returns enabled toolbar button proxies in left-to-right order inside `HighlightInspectorView`'s header bar.
    private func hostedToolbarButtonViews(in window: NSWindow) -> [NSView] {
        guard let rootView = window.contentView else { return [] }
        let rootHeight = rootView.bounds.height
        return descendants(of: rootView, matching: NSView.self)
            .filter { view in
                let typeName = String(describing: type(of: view))
                guard typeName.contains("KeyViewProxy") else { return false }
                let windowRect = view.convert(view.bounds, to: nil)
                let topDownMinY = rootHeight - windowRect.maxY
                return topDownMinY >= 0 && topDownMinY < MainWindowLayout.paneHeaderHeight
            }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
    }

    /// Returns rendered `.buttonStyle(.link)` AppKit buttons inside the hosted inspector view.
    private func hostedLinkButtons(in window: NSWindow) -> [NSButton] {
        guard let rootView = window.contentView else { return [] }
        return descendants(of: rootView, matching: NSButton.self)
            .sorted { $0.frame.minY < $1.frame.minY }
    }

    private func clickViewCenter(_ view: NSView, in window: NSWindow) {
        let centerInView = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let pointInWindow = view.convert(centerInView, to: nil)
        let timestamp = ProcessInfo.processInfo.systemUptime
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: pointInWindow,
            modifierFlags: [],
            timestamp: timestamp,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) {
            window.sendEvent(down)
        }
        if let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: pointInWindow,
            modifierFlags: [],
            timestamp: timestamp + 0.01,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) {
            window.sendEvent(up)
        }
    }

    private func inspectButtons(
        in view: @autoclosure () -> HighlightInspectorView,
        language: ResolvedLanguage
    ) -> [InspectedSwiftUIButton] {
        AppLocalization.withLanguage(language) {
            var results: [InspectedSwiftUIButton] = []
            collectSwiftUIButtons(in: view().body, isEnabled: true, depth: 0, into: &results)
            return results
        }
    }

    private func collectSwiftUIButtons(
        in value: Any,
        isEnabled: Bool,
        depth: Int,
        into results: inout [InspectedSwiftUIButton]
    ) {
        guard depth < 120 else { return }
        let typeName = String(describing: type(of: value))
        let mirror = Mirror(reflecting: value)

        if typeName.hasPrefix("ModifiedContent<") {
            var nextEnabled = isEnabled
            if let modifier = mirror.children.first(where: { $0.label == "modifier" })?.value {
                let modMirror = Mirror(reflecting: modifier)
                let keyPath = modMirror.children.first(where: { $0.label == "keyPath" })?.value as? WritableKeyPath<EnvironmentValues, Bool>
                if keyPath == \EnvironmentValues.isEnabled {
                    if let transform = modMirror.children.first(where: { $0.label == "transform" })?.value as? (inout Bool) -> Void {
                        transform(&nextEnabled)
                    } else if let valueBool = modMirror.children.first(where: { $0.label == "value" })?.value as? Bool {
                        nextEnabled = nextEnabled && valueBool
                    }
                }
            }
            if let content = mirror.children.first(where: { $0.label == "content" })?.value {
                collectSwiftUIButtons(in: content, isEnabled: nextEnabled, depth: depth + 1, into: &results)
            }
            return
        }

        if typeName.hasPrefix("Button<") {
            if let title = extractFirstTextString(in: value, depth: 0) {
                results.append(InspectedSwiftUIButton(title: title, isEnabled: isEnabled))
            }
            return
        }

        for child in mirror.children {
            collectSwiftUIButtons(in: child.value, isEnabled: isEnabled, depth: depth + 1, into: &results)
        }
    }

    private func extractFirstTextString(in value: Any, depth: Int) -> String? {
        guard depth < 24 else { return nil }
        if let text = value as? String, !text.isEmpty {
            return text
        }
        for child in Mirror(reflecting: value).children {
            if child.label == "action" { continue }
            if let found = extractFirstTextString(in: child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    private func descendants<T: NSView>(of view: NSView, matching type: T.Type) -> [T] {
        var result: [T] = []
        if let typed = view as? T {
            result.append(typed)
        }
        for subview in view.subviews {
            result.append(contentsOf: descendants(of: subview, matching: type))
        }
        return result
    }
}

private struct ThrowingFetchHighlightRepository: HighlightRepository, Sendable {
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
