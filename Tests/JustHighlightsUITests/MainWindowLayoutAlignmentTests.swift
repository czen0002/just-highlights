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

@Suite("MainWindow Sage Archive Shell & Layout", .serialized)
@MainActor
struct MainWindowLayoutAlignmentTests {
    @Test("MainWindowLayout constants match Sage Archive collapsible shell metrics")
    func mainWindowLayoutConstantsMatchSageArchiveShell() {
        #expect(MainWindowLayout.sidebarWidth == 256)
        #expect(MainWindowLayout.paneHeaderHeight == 56)
        #expect(MainWindowLayout.trafficLightClearance == 76)
    }

    @Test("MainWindowContentView switches between expanded status pill and collapsed filter bar while hosting Master-Detail HSplitView")
    func mainWindowShellSwitchesTopbarModesAndHostsMasterDetailSideBySide() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        session.vm.reload()

        // Expanded sidebar state: hosts SidebarView + topbar status pill + HSplitView(HighlightListView, HighlightInspectorView)
        session.vm.isSidebarCollapsed = false
        let expandedContent = MainWindowContentView(
            appState: appState,
            vm: session.vm,
            revisionBridge: session.revisionBridge
        )
        let expandedTypeDesc = String(describing: type(of: expandedContent.body))
        #expect(!expandedTypeDesc.contains("NavigationSplitView"))
        #expect(expandedTypeDesc.contains("HSplitView"))
        #expect(expandedTypeDesc.contains("HighlightListView"))
        #expect(expandedTypeDesc.contains("HighlightInspectorView"))
        #expect(MainWindowContentView.usesCollapsedTopbarFilters(for: session.vm) == false)

        let window = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1240, height: 780)
        )
        defer { window.close() }

        let splitView = try #require(
            locateMasterDetailSplitView(in: window),
            "Expected HSplitView hosting HighlightListView and HighlightInspectorView side-by-side"
        )
        #expect(splitView.arrangedSubviews.count == 2)
        let expandedSplitWidth = splitView.bounds.width
        #expect(splitView.arrangedSubviews[0].bounds.width >= 300)
        #expect(splitView.arrangedSubviews[1].bounds.width >= 380)
        #expect(!descendants(of: splitView.arrangedSubviews[0], matching: NSTableView.self).isEmpty)

        // Collapse sidebar: switches to collapsed topbar filter bar and widens Master-Detail workspace
        session.vm.toggleSidebar()
        #expect(session.vm.isSidebarCollapsed == true)
        #expect(MainWindowContentView.usesCollapsedTopbarFilters(for: session.vm) == true)

        window.layoutIfNeeded()
        pumpMainRunLoop()
        window.layoutIfNeeded()
        pumpMainRunLoop()

        let collapsedSplitView = try #require(locateMasterDetailSplitView(in: window))
        #expect(collapsedSplitView.arrangedSubviews.count == 2)
        #expect(collapsedSplitView.bounds.width > expandedSplitWidth + 150)

        // Switching to Board mode keeps sidebar collapsed
        session.vm.toggleBoardMode()
        #expect(session.vm.viewMode == .board)
        #expect(session.vm.isSidebarCollapsed == true)
        #expect(MainWindowContentView.usesCollapsedTopbarFilters(for: session.vm) == true)
    }

    @Test("Collapsed topbar popovers support source filtering, Cmd-click multi-source selection, tag selection, and localized chip labels")
    func collapsedTopbarPopoverFilteringAndMultiSourceSelection() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(
            kind: .web,
            title: "Tools for Thought",
            url: "https://example.com/tools",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/tools"
        )
        let sourceB = CapturedSource(
            kind: .pdf,
            title: "Elements of Typographic Style",
            url: nil,
            filePath: "/books/elements.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/elements.pdf"
        )
        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "Quote A", source: sourceA, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: ["workflow"]
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "Quote B", source: sourceB, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "Note B",
            tagNames: ["typography"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        // Popover source filtering
        #expect(MainWindowContentView.filteredPopoverSources(vm.sources, query: "  ").count == 2)
        let filtered = MainWindowContentView.filteredPopoverSources(vm.sources, query: "typo")
        #expect(filtered.map(\.id) == [hB.source.id])

        // Default chip titles
        #expect(MainWindowContentView.collapsedSourcesChipTitle(for: vm, language: .en) == "Sources")
        #expect(MainWindowContentView.collapsedSourcesChipTitle(for: vm, language: .zhHans) == "来源")
        #expect(MainWindowContentView.collapsedTagsChipTitle(for: vm, language: .en) == "Tags")
        #expect(MainWindowContentView.collapsedTagsChipTitle(for: vm, language: .zhHant) == "標籤")

        // Plain-click selects single source and dismisses popover
        let singleTap = MainWindowContentView.resolveSourcePopoverTap(
            currentFilter: vm.filter,
            tappedSourceID: hA.source.id,
            isCommandPressed: false
        )
        #expect(singleTap.nextFilter == .source(hA.source.id))
        #expect(singleTap.shouldDismissPopover == true)
        vm.filter = singleTap.nextFilter
        #expect(MainWindowContentView.collapsedSourcesChipTitle(for: vm, language: .en) == "Tools for Thought")

        // Cmd-click adds second source and keeps popover open
        let multiTap = MainWindowContentView.resolveSourcePopoverTap(
            currentFilter: vm.filter,
            tappedSourceID: hB.source.id,
            isCommandPressed: true
        )
        #expect(multiTap.nextFilter == .sources([hA.source.id, hB.source.id]))
        #expect(multiTap.shouldDismissPopover == false)
        vm.filter = multiTap.nextFilter
        #expect(MainWindowContentView.collapsedSourcesChipTitle(for: vm, language: .en) == "2 Selected Sources")

        // Cmd-click toggles source off cleanly
        let deselectA = MainWindowContentView.resolveSourcePopoverTap(
            currentFilter: vm.filter,
            tappedSourceID: hA.source.id,
            isCommandPressed: true
        )
        #expect(deselectA.nextFilter == .source(hB.source.id))
        #expect(deselectA.shouldDismissPopover == false)

        // Plain-click on sole selected source resets to .all
        let resetTap = MainWindowContentView.resolveSourcePopoverTap(
            currentFilter: deselectA.nextFilter,
            tappedSourceID: hB.source.id,
            isCommandPressed: false
        )
        #expect(resetTap.nextFilter == .all)
        #expect(resetTap.shouldDismissPopover == true)

        // Tag popover selection & toggle off
        let workflowTagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "workflow" })?.id)
        vm.filter = MainWindowContentView.resolveTagPopoverTap(
            currentFilter: .all,
            tappedTagID: workflowTagID
        )
        #expect(vm.filter == .tag(workflowTagID))
        #expect(MainWindowContentView.collapsedTagsChipTitle(for: vm, language: .en) == "#workflow")

        vm.filter = MainWindowContentView.resolveTagPopoverTap(
            currentFilter: vm.filter,
            tappedTagID: workflowTagID
        )
        #expect(vm.filter == .all)

        vm.filter = MainWindowContentView.resolveTagPopoverTap(
            currentFilter: .tag(workflowTagID),
            tappedTagID: nil
        )
        #expect(vm.filter == .all)
    }

    @Test("Notification names for sidebar toggle and search focus are defined")
    func windowCommandNotificationNamesExist() {
        #expect(Notification.Name.justHighlightsToggleSidebar != Notification.Name.justHighlightsFocusSearch)
        #expect(Notification.Name.justHighlightsToggleSidebar != Notification.Name.justHighlightsFlushPendingEdits)
    }

    @Test("Collapsed topbar filter chips stay tightly sized, cap long source/tag titles, and never crush at 960pt")
    func collapsedTopbarChipsStayTightCapLongTitlesAndNeverCrushAt960() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let longTitle = "An Exceptionally Long Archival Monograph Title That Must Ellipsize Cleanly Without Expanding"
        let longTag = "extraordinarily-long-archival-taxonomy-tag-name"
        let longSource = CapturedSource(
            kind: .pdf,
            title: longTitle,
            url: nil,
            filePath: "/books/long-monograph.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/long-monograph.pdf"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Typography exists to honor content.",
                source: longSource,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "",
            tagNames: [longTag]
        )

        let suiteName = "justhighlights.tests.topbar.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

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
            databaseURL: URL(fileURLWithPath: "/tmp/topbar-layout-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: LayoutStubHotkeyService()
        )

        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        session.vm.isSidebarCollapsed = true

        let frameBox = ChipFrameBox()
        let window = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            )
            .environment(\.appLanguage, .en)
            .onPreferenceChange(CollapsedTopbarChipFramesKey.self) { frames in
                frameBox.frames = frames
            },
            size: NSSize(width: 1240, height: 780)
        )
        defer { window.close() }

        // 1. Default state at 1240pt: Sources chip must hug its intrinsic width (NOT greedily stretch to 184pt)
        relayout(window)
        let allChip = try #require(frameBox.frames[.all])
        let unannotatedChip = try #require(frameBox.frames[.unannotated])
        let sourcesChip = try #require(frameBox.frames[.sources])
        let tagsChip = try #require(frameBox.frames[.tags])

        #expect(
            sourcesChip.width < 150,
            "Default 'Sources' chip (\(sourcesChip.width)pt) must stay tight to its intrinsic width instead of greedily stretching to 184pt"
        )
        let sourcesToTagsGap = tagsChip.minX - sourcesChip.maxX
        #expect(
            sourcesToTagsGap >= 0 && sourcesToTagsGap <= 12,
            "Gap between Sources and Tags chips (\(sourcesToTagsGap)pt) must be tight without dead space"
        )

        // 2. Selecting long source title caps Sources chip non-greedily
        session.vm.filter = .source(saved.source.id)
        relayout(window)
        let longSourcesChip = try #require(frameBox.frames[.sources])
        let defaultTagsChip = try #require(frameBox.frames[.tags])
        #expect(
            longSourcesChip.width <= 186,
            "Long source chip (\(longSourcesChip.width)pt) must cap at <= 184pt"
        )
        #expect(
            defaultTagsChip.width < 130,
            "Default Tags chip (\(defaultTagsChip.width)pt) must stay tight"
        )

        // 3. Selecting long tag caps Tags chip non-greedily while Sources returns to tight width
        let longTagID = try #require(session.vm.tags.first?.id)
        session.vm.filter = .tag(longTagID)
        relayout(window)
        let unselectedSourcesChip = try #require(frameBox.frames[.sources])
        let longTagsChip = try #require(frameBox.frames[.tags])
        #expect(
            unselectedSourcesChip.width < 150,
            "Sources chip (\(unselectedSourcesChip.width)pt) must shrink back to intrinsic width when unselected"
        )
        #expect(
            longTagsChip.width <= 170,
            "Long tag chip (\(longTagsChip.width)pt) must cap at <= 168pt"
        )

        // 4. At minWidth (960pt), all 4 filter chips must remain uncrushed (retain readable widths)
        session.vm.filter = .all
        window.setContentSize(NSSize(width: 960, height: 600))
        relayout(window)

        let compactAll = try #require(frameBox.frames[.all])
        let compactUnannotated = try #require(frameBox.frames[.unannotated])
        let compactSources = try #require(frameBox.frames[.sources])
        let compactTags = try #require(frameBox.frames[.tags])
        #expect(
            compactAll.width >= allChip.width - 2,
            "All Highlights chip at 960pt (\(compactAll.width)pt) must not crush below its intrinsic width (\(allChip.width)pt)"
        )
        #expect(
            compactUnannotated.width >= unannotatedChip.width - 2,
            "Unannotated chip at 960pt (\(compactUnannotated.width)pt) must not crush below its intrinsic width (\(unannotatedChip.width)pt)"
        )
        #expect(
            compactSources.width >= sourcesChip.width - 2,
            "Sources chip at 960pt (\(compactSources.width)pt) must not crush below its intrinsic width (\(sourcesChip.width)pt)"
        )
        #expect(
            compactTags.width >= tagsChip.width - 2,
            "Tags chip at 960pt (\(compactTags.width)pt) must not crush below its intrinsic width (\(tagsChip.width)pt)"
        )
    }

    @Test("Posting .justHighlightsToggleSidebar toggles MainWindowContentView sidebar state end-to-end")
    func toggleSidebarNotificationTogglesCollapsedStateEndToEnd() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        #expect(session.vm.isSidebarCollapsed == false)

        let window = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1240, height: 780)
        )
        defer { window.close() }

        NotificationCenter.default.post(name: .justHighlightsToggleSidebar, object: nil)
        relayout(window)
        #expect(session.vm.isSidebarCollapsed == true)

        NotificationCenter.default.post(name: .justHighlightsToggleSidebar, object: nil)
        relayout(window)
        #expect(session.vm.isSidebarCollapsed == false)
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

    private func locateMasterDetailSplitView(in window: NSWindow) -> NSSplitView? {
        guard let rootView = window.contentView else { return nil }
        let splitViews = descendants(of: rootView, matching: NSSplitView.self)
        return splitViews.first(where: { $0.arrangedSubviews.count == 2 })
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

    @MainActor
    private final class ChipFrameBox {
        var frames: [CollapsedTopbarChipID: CGRect] = [:]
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
