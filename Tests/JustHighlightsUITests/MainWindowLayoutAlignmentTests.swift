import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("MainWindow SplitView & Toolbar Alignment", .serialized)
@MainActor
struct MainWindowLayoutAlignmentTests {
    @Test("MainWindowContentView hides window toolbar background while keeping inspector attached to NavigationSplitView")
    func mainWindowHidesWindowToolbarBackground() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        let contentView = MainWindowContentView(
            appState: appState,
            vm: session.vm,
            revisionBridge: session.revisionBridge
        )
        let bodyValue: Any = contentView.body

        let toolbarAppearanceModifiers = collectModifiers(
            in: bodyValue,
            matchingTypeNameContaining: "ToolbarAppearanceModifier"
        )
        let hasHiddenWindowToolbarBackground = toolbarAppearanceModifiers.contains { modifier in
            let mirror = Mirror(reflecting: modifier)
            let visibilityMatches = mirror.children.first(where: { $0.label == "backgroundVisibility" }).map {
                String(describing: $0.value).contains("hidden")
            } ?? false
            let barsMatches = mirror.children.first(where: { $0.label == "bars" }).map {
                String(describing: $0.value).contains("windowToolbar")
            } ?? false
            return visibilityMatches && barsMatches
        }

        #expect(
            hasHiddenWindowToolbarBackground,
            "MainWindowContentView must apply .toolbarBackground(.hidden, for: .windowToolbar)"
        )

        // Confirm `.inspector(...)` remains attached to `NavigationSplitView` so the window title stays scoped to the middle column.
        let bodyTypeDescription = String(describing: type(of: bodyValue))
        #expect(bodyTypeDescription.contains("NavigationSplitView"))
        #expect(bodyTypeDescription.contains("Inspector"))
    }

    @Test("Middle pane headerBar and inspector actionToolbar place their bottom dividers at the same Y offset")
    func middleHeaderAndInspectorActionToolbarDividersAlign() throws {
        let (appState, detail, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let mainWindow = makeHostedWindow(
            rootView: MainWindowView(appState: appState),
            size: NSSize(width: 1080, height: 700)
        )
        defer { mainWindow.close() }

        let middleOffset = try #require(
            measureMiddlePaneHeaderPlusDividerHeight(in: mainWindow),
            "Expected to locate middle pane list scroll view inside MainWindowView"
        )

        let vm = LibraryViewModel(repository: appState.repository)
        vm.reload()
        vm.selectedHighlightIDs = [detail.id]

        let inspectorWindow = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm),
            size: NSSize(width: 330, height: 640),
            styleMask: [.borderless]
        )
        defer { inspectorWindow.close() }

        let inspectorOffset = try #require(
            measureInspectorHeaderPlusDividerHeight(in: inspectorWindow),
            "Expected to locate detail ScrollView inside HighlightInspectorView"
        )

        let expectedMin = MainWindowLayout.paneHeaderHeight
        let expectedMax = MainWindowLayout.paneHeaderHeight + 2

        #expect(
            abs(middleOffset - inspectorOffset) <= 0.5,
            "Middle pane header+divider (\(middleOffset)pt) and inspector toolbar+divider (\(inspectorOffset)pt) must align"
        )
        #expect(middleOffset >= expectedMin && middleOffset <= expectedMax)
        #expect(inspectorOffset >= expectedMin && inspectorOffset <= expectedMax)
    }

    @Test("MainWindowLayout.paneHeaderHeight comfortably fits headerBar two-line title and count without vertical clipping")
    func headerBarFitsInsidePaneHeaderHeightWithoutClipping() throws {
        let titleFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
        let countFont = NSFont.systemFont(ofSize: 11, weight: .regular)
        let titleLineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
        let countLineHeight = ceil(countFont.ascender - countFont.descender + countFont.leading)
        let twoLineStackHeight = titleLineHeight + 1 + countLineHeight

        #expect(
            twoLineStackHeight + 8 <= MainWindowLayout.paneHeaderHeight,
            "Two-line header stack (\(twoLineStackHeight)pt) must fit inside paneHeaderHeight (\(MainWindowLayout.paneHeaderHeight)pt) with vertical breathing room"
        )
    }

    @Test("bundle-app.sh resolves deployment target from Info.plist and active SDK version from SDKROOT")
    func bundleAppResolvesActiveMacOSSDKVersion() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let scriptURL = repoRoot.appendingPathComponent("scripts/bundle-app.sh")
        let infoPlistURL = repoRoot.appendingPathComponent("AppSupport/Info.plist")

        let plistData = try Data(contentsOf: infoPlistURL)
        let plist = try #require(
            try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        let expectedMinOS = try #require(plist["LSMinimumSystemVersion"] as? String)

        // Create a temporary fake SDK directory with SDKSettings.json to verify deterministic SDK resolution.
        let tempSDKDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-sdk-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempSDKDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempSDKDir) }

        let settingsJSON = Data(#"{"Version":"26.5"}"#.utf8)
        try settingsJSON.write(to: tempSDKDir.appendingPathComponent("SDKSettings.json"))

        let stdoutURL = tempSDKDir.appendingPathComponent("stdout.txt")
        let stderrURL = tempSDKDir.appendingPathComponent("stderr.txt")
        FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
        FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
        let stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
        let stderrHandle = try FileHandle(forWritingTo: stderrURL)
        defer {
            try? stdoutHandle.close()
            try? stderrHandle.close()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptURL.path, "--print-platform-version"]
        var env = ProcessInfo.processInfo.environment
        env["SDKROOT"] = tempSDKDir.path
        process.environment = env
        process.standardOutput = stdoutHandle
        process.standardError = stderrHandle

        try process.run()
        process.waitUntilExit()
        try stdoutHandle.close()
        try stderrHandle.close()

        let stdout = String(
            decoding: try Data(contentsOf: stdoutURL),
            as: UTF8.self
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        let stderr = String(
            decoding: try Data(contentsOf: stderrURL),
            as: UTF8.self
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        #expect(
            process.terminationStatus == 0,
            "bundle-app.sh --print-platform-version failed with status \(process.terminationStatus): \(stderr)"
        )
        #expect(stdout == "minos=\(expectedMinOS) sdk=26.5")
    }

    // MARK: - SwiftUI Modifier Inspection Helpers

    private func collectModifiers(in root: Any, matchingTypeNameContaining needle: String, depth: Int = 0) -> [Any] {
        guard depth < 24 else { return [] }
        var results: [Any] = []
        let typeName = String(describing: type(of: root))
        if typeName.contains(needle) {
            results.append(root)
        }
        let mirror = Mirror(reflecting: root)
        for child in mirror.children {
            if child.label == "modifier" || child.label == "content" {
                results.append(
                    contentsOf: collectModifiers(
                        in: child.value,
                        matchingTypeNameContaining: needle,
                        depth: depth + 1
                    )
                )
            }
        }
        return results
    }

    // MARK: - Hosting & Measurement Helpers

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize,
        styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.layoutIfNeeded()
        pumpMainRunLoop()
        window.layoutIfNeeded()
        pumpMainRunLoop()
        return window
    }

    private func pumpMainRunLoop(duration: TimeInterval = 0.08) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }

    private func measureMiddlePaneHeaderPlusDividerHeight(in window: NSWindow) -> CGFloat? {
        guard let rootView = window.contentView else { return nil }
        let splitViews = descendants(of: rootView, matching: NSSplitView.self)
        // Outer NSSplitView wraps `.inspector`; inner NSSplitView is the NavigationSplitView
        // whose arrangedSubviews[0] is the sidebar and arrangedSubviews[1] is the middle pane.
        guard let navigationSplitView = splitViews.last(where: { $0.arrangedSubviews.count >= 2 }) else {
            return nil
        }

        let middlePaneView = navigationSplitView.arrangedSubviews[1]
        let scrollViews = descendants(of: middlePaneView, matching: NSScrollView.self)
        guard let listScrollView = scrollViews.max(by: { $0.bounds.height < $1.bounds.height }) else {
            return nil
        }

        // Convert both the middle pane's safe-area top (below titlebar) and the list scroll view's top
        // into window coordinates (AppKit window coordinates have Y increasing upward).
        let paneFrameInWindow = middlePaneView.convert(middlePaneView.bounds, to: nil)
        let scrollFrameInWindow = listScrollView.convert(listScrollView.bounds, to: nil)
        let topEdgeY = min(paneFrameInWindow.maxY, window.contentLayoutRect.maxY)
        return topEdgeY - scrollFrameInWindow.maxY
    }

    private func measureInspectorHeaderPlusDividerHeight(in window: NSWindow) -> CGFloat? {
        guard let rootView = window.contentView else { return nil }
        let scrollViews = descendants(of: rootView, matching: NSScrollView.self)
        // Outer detail ScrollView is the largest scroll view (TextEditors inside it are smaller).
        guard let detailScrollView = scrollViews.max(by: { $0.bounds.height < $1.bounds.height }) else {
            return nil
        }

        let rootFrameInWindow = rootView.convert(rootView.bounds, to: nil)
        let scrollFrameInWindow = detailScrollView.convert(detailScrollView.bounds, to: nil)
        return rootFrameInWindow.maxY - scrollFrameInWindow.maxY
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
            title: "SwiftUI NavigationSplitView Guide",
            url: "https://example.com/swiftui",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/swiftui"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Aligning column chrome keeps three-column macOS layouts visually calm.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Layout alignment check",
            tagNames: ["ui"]
        )
        let detail = try #require(
            try repo.fetchHighlights(filter: .all, searchQuery: "").first(where: { $0.id == saved.id })
        )

        let suiteName = "justhighlights.tests.layout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = LayoutStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: LayoutStubFrontmostAppProvider(),
            textExtractor: LayoutStubTextExtractor(),
            sourceResolver: LayoutStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/layout-alignment-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: LayoutStubHotkeyService()
        )
        return (appState, detail, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct LayoutStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct LayoutStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct LayoutStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct LayoutStubSourceResolver: SourceResolving, Sendable {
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

private struct LayoutStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
