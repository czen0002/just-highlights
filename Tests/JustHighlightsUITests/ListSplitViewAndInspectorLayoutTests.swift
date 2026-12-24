import AppKit
import AppLocalization
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("List SplitView & Inspector Adaptive Layout", .serialized)
@MainActor
struct ListSplitViewAndInspectorLayoutTests {
    @Test("Large screen (2560pt) HSplitView defaults balanced (~50/50), supports bidirectional drag past 560pt, and preserves balance on sidebar toggle")
    func largeScreenSplitViewDefaultsBalancedAndSupportsBidirectionalDrag() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let largeSize = NSSize(width: 2560, height: 780)

        // 1. Expanded sidebar at 2560 × 780: initial split is balanced (~50/50) and strictly > 560pt (> 1000pt)
        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        session.vm.isSidebarCollapsed = false

        let window = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: largeSize
        )
        defer { window.close() }

        let splitView = try #require(
            locateMasterDetailSplitView(in: window),
            "Expected Master-Detail HSplitView at 2560 × 780"
        )
        #expect(splitView.arrangedSubviews.count == 2)

        let initialListWidth = splitView.arrangedSubviews[0].bounds.width
        let initialInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            abs(initialListWidth - initialInspectorWidth) <= 4,
            "Expected ~50/50 default split at 2560pt expanded, got list=\(initialListWidth)pt inspector=\(initialInspectorWidth)pt"
        )
        #expect(
            initialListWidth > 560 && initialListWidth > 1000,
            "Expected initial list pane > 1000pt (unlocked from 560pt cap), got \(initialListWidth)pt"
        )

        // 2. Drag divider right to 1600pt -> list pane widens >= 1580pt while inspector >= inspectorMinWidth
        splitView.setPosition(1600, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let widenedListWidth = splitView.arrangedSubviews[0].bounds.width
        let narrowedInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            widenedListWidth >= 1580,
            "Expected list pane >= 1580pt after dragging divider to 1600pt, got \(widenedListWidth)pt"
        )
        #expect(
            narrowedInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt, got \(narrowedInspectorWidth)pt"
        )

        // 3. Drag divider right past max -> inspector clamps cleanly to >= inspectorMinWidth (420pt)
        splitView.setPosition(splitView.bounds.width - 100, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let maxDragInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            maxDragInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector clamped >= \(MainWindowLayout.inspectorMinWidth)pt on over-drag right, got \(maxDragInspectorWidth)pt"
        )

        // 4. Drag divider left past min -> list pane clamps cleanly to [320, 330]
        splitView.setPosition(200, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let minDragListWidth = splitView.arrangedSubviews[0].bounds.width
        #expect(
            minDragListWidth >= MainWindowLayout.highlightListMinWidth && minDragListWidth <= 330,
            "Expected list pane clamped in [\(MainWindowLayout.highlightListMinWidth), 330]pt on over-drag left, got \(minDragListWidth)pt"
        )

        // 5. Fresh 2560 × 780 window: toggling sidebar collapsed widens split symmetrically (~50/50, both > 1200pt)
        // and dragging right to 1750pt widens list >= 1730pt while keeping inspector >= 420pt
        let freshSession = MainWindowSession(appState: appState)
        freshSession.vm.reload()
        freshSession.vm.isSidebarCollapsed = false

        let freshWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: freshSession.vm,
                revisionBridge: freshSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: largeSize
        )
        defer { freshWindow.close() }

        let freshExpandedSplit = try #require(locateMasterDetailSplitView(in: freshWindow))
        let freshExpandedListWidth = freshExpandedSplit.arrangedSubviews[0].bounds.width
        let freshExpandedInspectorWidth = freshExpandedSplit.arrangedSubviews[1].bounds.width
        let freshExpandedSplitWidth = freshExpandedSplit.bounds.width
        #expect(abs(freshExpandedListWidth - freshExpandedInspectorWidth) <= 4)

        freshSession.vm.toggleSidebar()
        #expect(freshSession.vm.isSidebarCollapsed == true)
        relayout(freshWindow)

        let freshCollapsedSplit = try #require(locateMasterDetailSplitView(in: freshWindow))
        #expect(freshCollapsedSplit.bounds.width > freshExpandedSplitWidth + 200)
        let collapsedListWidth = freshCollapsedSplit.arrangedSubviews[0].bounds.width
        let collapsedInspectorWidth = freshCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(collapsedListWidth - collapsedInspectorWidth) <= 4,
            "Expected ~50/50 split after collapsing sidebar at 2560pt, got list=\(collapsedListWidth)pt inspector=\(collapsedInspectorWidth)pt"
        )
        #expect(
            collapsedListWidth > 1200 && collapsedInspectorWidth > 1200,
            "Expected both panes > 1200pt when sidebar collapsed at 2560pt, got list=\(collapsedListWidth)pt inspector=\(collapsedInspectorWidth)pt"
        )

        freshCollapsedSplit.setPosition(1750, ofDividerAt: 0)
        freshCollapsedSplit.layoutSubtreeIfNeeded()
        relayout(freshWindow)

        let collapsedDraggedListWidth = freshCollapsedSplit.arrangedSubviews[0].bounds.width
        let collapsedDraggedInspectorWidth = freshCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            collapsedDraggedListWidth >= 1730,
            "Expected list pane >= 1730pt after dragging divider to 1750pt when collapsed, got \(collapsedDraggedListWidth)pt"
        )
        #expect(
            collapsedDraggedInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt after collapsed drag, got \(collapsedDraggedInspectorWidth)pt"
        )
    }

    @Test("MacBook (1440pt) and minimum (1000pt) widths support bidirectional drag, balanced sidebar toggle, and inspectorMinWidth protection")
    func macBookAndMinimumWidthSplitViewSupportBidirectionalDragAndSidebarToggle() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        // MARK: 1440 × 780 (MacBook width)
        let macBookSize = NSSize(width: 1440, height: 780)
        let macBookSession = MainWindowSession(appState: appState)
        macBookSession.vm.reload()
        macBookSession.vm.isSidebarCollapsed = false

        let macBookWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: macBookSession.vm,
                revisionBridge: macBookSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: macBookSize
        )
        defer { macBookWindow.close() }

        let macBookSplit = try #require(
            locateMasterDetailSplitView(in: macBookWindow),
            "Expected Master-Detail HSplitView at 1440 × 780"
        )
        #expect(macBookSplit.arrangedSubviews.count == 2)

        let macBookInitList = macBookSplit.arrangedSubviews[0].bounds.width
        let macBookInitInspector = macBookSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookInitList - macBookInitInspector) <= 4,
            "Expected ~50/50 split at 1440pt expanded, got list=\(macBookInitList)pt inspector=\(macBookInitInspector)pt"
        )
        #expect(
            macBookInitList > 560 && macBookInitInspector > 560,
            "Expected both panes > 560pt at 1440pt expanded, got list=\(macBookInitList)pt inspector=\(macBookInitInspector)pt"
        )

        // Drag right to 720 -> list >= 700, inspector >= 420
        macBookSplit.setPosition(720, ofDividerAt: 0)
        macBookSplit.layoutSubtreeIfNeeded()
        relayout(macBookWindow)

        let macBookDragRightList = macBookSplit.arrangedSubviews[0].bounds.width
        let macBookDragRightInspector = macBookSplit.arrangedSubviews[1].bounds.width
        #expect(
            macBookDragRightList >= 700,
            "Expected list pane >= 700pt after dragging to 720pt at 1440pt, got \(macBookDragRightList)pt"
        )
        #expect(
            macBookDragRightInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt at 1440pt drag right, got \(macBookDragRightInspector)pt"
        )

        // Drag left to 360 -> list <= 380 and >= 320
        macBookSplit.setPosition(360, ofDividerAt: 0)
        macBookSplit.layoutSubtreeIfNeeded()
        relayout(macBookWindow)

        let macBookDragLeftList = macBookSplit.arrangedSubviews[0].bounds.width
        #expect(
            macBookDragLeftList >= MainWindowLayout.highlightListMinWidth && macBookDragLeftList <= 380,
            "Expected list pane in [\(MainWindowLayout.highlightListMinWidth), 380]pt after dragging to 360pt, got \(macBookDragLeftList)pt"
        )

        // Fresh 1440 × 780 window for clean sidebar toggle balance verification
        let freshMacBookSession = MainWindowSession(appState: appState)
        freshMacBookSession.vm.reload()
        freshMacBookSession.vm.isSidebarCollapsed = false

        let freshMacBookWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: freshMacBookSession.vm,
                revisionBridge: freshMacBookSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: macBookSize
        )
        defer { freshMacBookWindow.close() }

        freshMacBookSession.vm.toggleSidebar()
        #expect(freshMacBookSession.vm.isSidebarCollapsed == true)
        relayout(freshMacBookWindow)

        let macBookCollapsedSplit = try #require(locateMasterDetailSplitView(in: freshMacBookWindow))
        let macBookCollapsedList = macBookCollapsedSplit.arrangedSubviews[0].bounds.width
        let macBookCollapsedInspector = macBookCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookCollapsedList - macBookCollapsedInspector) <= 4,
            "Expected ~50/50 split when collapsed at 1440pt, got list=\(macBookCollapsedList)pt inspector=\(macBookCollapsedInspector)pt"
        )
        #expect(
            macBookCollapsedList > 700 && macBookCollapsedInspector > 700,
            "Expected both panes > 700pt when collapsed at 1440pt, got list=\(macBookCollapsedList)pt inspector=\(macBookCollapsedInspector)pt"
        )

        freshMacBookSession.vm.toggleSidebar()
        #expect(freshMacBookSession.vm.isSidebarCollapsed == false)
        relayout(freshMacBookWindow)

        let macBookReexpandedSplit = try #require(locateMasterDetailSplitView(in: freshMacBookWindow))
        let macBookReexpandedList = macBookReexpandedSplit.arrangedSubviews[0].bounds.width
        let macBookReexpandedInspector = macBookReexpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookReexpandedList - macBookReexpandedInspector) <= 4,
            "Expected ~50/50 split when re-expanded at 1440pt, got list=\(macBookReexpandedList)pt inspector=\(macBookReexpandedInspector)pt"
        )
        #expect(
            macBookReexpandedList > 560 && macBookReexpandedInspector > 560,
            "Expected both panes > 560pt when re-expanded at 1440pt, got list=\(macBookReexpandedList)pt inspector=\(macBookReexpandedInspector)pt"
        )

        // MARK: 1000 × 600 (Minimum window width)
        let minSize = NSSize(
            width: MainWindowView.minimumWindowWidth,
            height: MainWindowView.minimumWindowHeight
        )
        let minSession = MainWindowSession(appState: appState)
        minSession.vm.reload()
        minSession.vm.isSidebarCollapsed = false

        let minWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: minSession.vm,
                revisionBridge: minSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: minSize
        )
        defer { minWindow.close() }
        minWindow.setContentSize(minSize)
        relayout(minWindow)

        let minExpandedSplit = try #require(
            locateMasterDetailSplitView(in: minWindow),
            "Expected Master-Detail HSplitView at 1000 × 600"
        )
        let minExpandedList = minExpandedSplit.arrangedSubviews[0].bounds.width
        let minExpandedInspector = minExpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            minExpandedList >= MainWindowLayout.highlightListMinWidth,
            "Expected list >= \(MainWindowLayout.highlightListMinWidth)pt at 1000pt expanded, got \(minExpandedList)pt"
        )
        #expect(
            minExpandedInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt at 1000pt expanded, got \(minExpandedInspector)pt"
        )

        // Collapse sidebar at 1000pt -> balances panes at ~500 / ~500
        minSession.vm.toggleSidebar()
        #expect(minSession.vm.isSidebarCollapsed == true)
        relayout(minWindow)

        let minCollapsedSplit = try #require(locateMasterDetailSplitView(in: minWindow))
        let minCollapsedList = minCollapsedSplit.arrangedSubviews[0].bounds.width
        let minCollapsedInspector = minCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(minCollapsedList - minCollapsedInspector) <= 4,
            "Expected ~500/~500 balanced split when collapsed at 1000pt, got list=\(minCollapsedList)pt inspector=\(minCollapsedInspector)pt"
        )

        // Expand sidebar back at 1000pt -> does not snap window wider, protects list >= 320 & inspector >= 420
        minSession.vm.toggleSidebar()
        #expect(minSession.vm.isSidebarCollapsed == false)
        relayout(minWindow)

        #expect(
            minWindow.contentLayoutRect.width <= MainWindowView.minimumWindowWidth + 1,
            "Expanding sidebar at 1000pt snapped window wider to \(minWindow.contentLayoutRect.width)pt"
        )
        let minReexpandedSplit = try #require(locateMasterDetailSplitView(in: minWindow))
        let minReexpandedList = minReexpandedSplit.arrangedSubviews[0].bounds.width
        let minReexpandedInspector = minReexpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            minReexpandedList >= MainWindowLayout.highlightListMinWidth,
            "Expected list >= \(MainWindowLayout.highlightListMinWidth)pt after re-expanding at 1000pt, got \(minReexpandedList)pt"
        )
        #expect(
            minReexpandedInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt after re-expanding at 1000pt, got \(minReexpandedInspector)pt"
        )
    }

    // MARK: - Reusable Hosting & Measurement Helpers

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize,
        styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = UnconstrainedTestWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.orderBack(nil)
        window.layoutIfNeeded()
        pumpMainRunLoop()
        window.layoutIfNeeded()
        pumpMainRunLoop()
        return window
    }

    private func pumpMainRunLoop(duration: TimeInterval = 0.08) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }

    private func relayout(_ window: NSWindow) {
        window.layoutIfNeeded()
        pumpMainRunLoop()
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        pumpMainRunLoop()
    }

    private func locateMasterDetailSplitView(in window: NSWindow) -> NSSplitView? {
        guard let rootView = window.contentView else { return nil }
        let splitViews = descendants(of: rootView, matching: NSSplitView.self)
        return splitViews.first(where: { $0.arrangedSubviews.count == 2 })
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

    // MARK: - Fixtures

    private func makeAppStateAndDetail() throws -> (AppState, HighlightDetail, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "SwiftUI Adaptive Layout Architecture",
            url: "https://example.com/adaptive-layout",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/adaptive-layout"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Balanced split columns adapt smoothly from compact laptops to ultra-wide displays.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Split view and inspector adaptive layout fixture",
            tagNames: ["layout", "ui"]
        )
        let detail = try #require(
            try repo.fetchHighlights(filter: .all, searchQuery: "").first(where: { $0.id == saved.id })
        )

        let suiteName = "justhighlights.tests.splitinspector.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = SplitInspectorStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: SplitInspectorStubFrontmostAppProvider(),
            textExtractor: SplitInspectorStubTextExtractor(),
            sourceResolver: SplitInspectorStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/split-inspector-layout-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: SplitInspectorStubHotkeyService()
        )
        return (appState, detail, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct SplitInspectorStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct SplitInspectorStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct SplitInspectorStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct SplitInspectorStubSourceResolver: SourceResolving, Sendable {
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

private struct SplitInspectorStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}

/// Prevents AppKit from clamping wide test windows (e.g., 1440pt or 2560pt) down to the host
/// machine's physical display width when running UI layout tests against a live WindowServer.
@MainActor
private final class UnconstrainedTestWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
