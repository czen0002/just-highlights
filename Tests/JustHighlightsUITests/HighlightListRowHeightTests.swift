import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("HighlightList Row Height Updates", .serialized)
@MainActor
struct HighlightListRowHeightTests {
    @Test("Prepending a captured highlight recalculates row 0 height and prevents row 1 overlap")
    func prependingCapturedHighlightUpdatesRow0HeightWithoutOverlap() async throws {
        let (appState, source, _, cleanup) = try makeAppStateWithInitialHighlight()
        defer { cleanup() }

        let window = await makeOffscreenWindow(
            rootView: MainWindowView(appState: appState),
            size: NSSize(width: 1080, height: 700)
        )
        defer { window.close() }

        let table = try #require(
            locateMiddlePaneTableView(in: window),
            "Expected to locate middle pane NSTableView inside MainWindowView"
        )
        #expect(table.numberOfRows == 1)

        _ = try appState.repository.saveCaptured(
            CapturedPayload(
                quote: "Newly captured highlight should receive its full measured row height.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "",
            tagNames: []
        )
        appState.refreshLibraryState()
        await settleLayout(in: window)

        #expect(table.numberOfRows == 2)

        let row0Rect = table.rect(ofRow: 0)
        let row1Rect = table.rect(ofRow: 1)
        let row0Cell = try #require(
            table.view(atColumn: 0, row: 0, makeIfNecessary: false),
            "Expected row 0 cell view to be materialized"
        )

        #expect(
            abs(row0Rect.height - row0Cell.frame.height) <= 1.0,
            "Row 0 rect height (\(row0Rect.height)pt) should match cell height (\(row0Cell.frame.height)pt)"
        )
        #expect(
            row0Rect.height > table.rowHeight,
            "Row 0 rect height (\(row0Rect.height)pt) should exceed default table rowHeight (\(table.rowHeight)pt)"
        )
        #expect(
            row1Rect.minY >= row0Rect.maxY - 0.5,
            "Row 1 minY (\(row1Rect.minY)pt) must not overlap row 0 maxY (\(row0Rect.maxY)pt)"
        )
        #expect(
            row1Rect.minY >= row0Rect.minY + row0Cell.frame.height - 0.5,
            "Row 1 minY (\(row1Rect.minY)pt) must not overlap row 0 cell bottom (\(row0Rect.minY + row0Cell.frame.height)pt)"
        )
    }

    @Test("Subsequent multi-line highlight prepend measures all 3 rows without overlap and preserves selection")
    func subsequentMultilinePrependMeasuresAllRowsAndPreservesSelection() async throws {
        let (appState, source, initialHighlightID, cleanup) = try makeAppStateWithInitialHighlight()
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        let window = await makeOffscreenWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1080, height: 700)
        )
        defer { window.close() }

        session.vm.selectedHighlightIDs = [initialHighlightID]
        await settleLayout(in: window)

        let table = try #require(
            locateMiddlePaneTableView(in: window),
            "Expected to locate middle pane NSTableView inside MainWindowContentView"
        )
        #expect(table.numberOfRows == 1)

        // First prepend: concise single-line quote.
        _ = try appState.repository.saveCaptured(
            CapturedPayload(
                quote: "Second highlight captured cleanly.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "",
            tagNames: []
        )
        appState.refreshLibraryState()
        await settleLayout(in: window)

        // Second prepend: taller multi-line quote with note and tags.
        _ = try appState.repository.saveCaptured(
            CapturedPayload(
                quote: """
                Third highlight spans multiple lines to verify that dynamic SwiftUI card sizing invalidates \
                AppKit's automatic row height cache properly even when prepended on top of existing rows \
                with varying heights inside NavigationSplitView.
                """,
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_200)
            ),
            note: "Multi-line regression check with annotation",
            tagNames: ["regression", "layout"]
        )
        appState.refreshLibraryState()
        await settleLayout(in: window)

        #expect(table.numberOfRows == 3)
        #expect(
            session.vm.selectedHighlightIDs == [initialHighlightID],
            "Prepending captured highlights must preserve the user's existing selection"
        )

        var rowRects: [NSRect] = []
        for row in 0..<3 {
            let rect = table.rect(ofRow: row)
            let cell = try #require(
                table.view(atColumn: 0, row: row, makeIfNecessary: false),
                "Expected row \(row) cell view to be materialized"
            )
            #expect(
                abs(rect.height - cell.frame.height) <= 1.0,
                "Row \(row) rect height (\(rect.height)pt) should match cell height (\(cell.frame.height)pt)"
            )
            #expect(
                rect.height > table.rowHeight,
                "Row \(row) rect height (\(rect.height)pt) should exceed default table rowHeight (\(table.rowHeight)pt)"
            )
            rowRects.append(rect)
        }

        #expect(
            rowRects[0].height > rowRects[1].height,
            "Multi-line row 0 (\(rowRects[0].height)pt) should be taller than single-line row 1 (\(rowRects[1].height)pt)"
        )
        #expect(
            rowRects[1].minY >= rowRects[0].maxY - 0.5,
            "Row 1 minY (\(rowRects[1].minY)pt) must not overlap row 0 maxY (\(rowRects[0].maxY)pt)"
        )
        #expect(
            rowRects[2].minY >= rowRects[1].maxY - 0.5,
            "Row 2 minY (\(rowRects[2].minY)pt) must not overlap row 1 maxY (\(rowRects[1].maxY)pt)"
        )
    }

    @Test("Pure helper skips initial mount, coalesces rapid inserts to latest indexes, and clamps to rowCount")
    func pureHelperResolvesCoalescedInsertsAndClamps() {
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let idTransient = UUID()

        // Initial mount (empty previous) produces no inserted IDs to refresh.
        #expect(HighlightListRowHeightHelper.insertedRowIDs(previous: [], current: [idA]).isEmpty)

        // Rapid update 1: prepend B and transient row.
        var pending = HighlightListRowHeightHelper.insertedRowIDs(
            previous: [idA],
            current: [idB, idTransient, idA]
        )
        #expect(pending == [idB, idTransient])

        // Rapid update 2 in same tick: prepend C and remove transient row.
        let latestRowIDs = [idC, idB, idA]
        pending.formUnion(
            HighlightListRowHeightHelper.insertedRowIDs(
                previous: [idB, idTransient, idA],
                current: latestRowIDs
            )
        )
        #expect(pending == [idB, idC, idTransient])

        // Resolve against latest row order: C is now 0, B shifted to 1, transient omitted.
        let fullIndexes = HighlightListRowHeightHelper.resolvedRowIndexes(
            for: pending,
            in: latestRowIDs,
            rowCount: 3
        )
        #expect(fullIndexes == IndexSet([0, 1]))

        // Clamping when NSTableView reports fewer rows.
        let clampedIndexes = HighlightListRowHeightHelper.resolvedRowIndexes(
            for: pending,
            in: latestRowIDs,
            rowCount: 1
        )
        #expect(clampedIndexes == IndexSet([0]))
        #expect(
            HighlightListRowHeightHelper.resolvedRowIndexes(
                for: pending,
                in: latestRowIDs,
                rowCount: 0
            ).isEmpty
        )
    }

    @Test("Table lookup stops at NSSplitView boundaries and never matches sibling sidebar table")
    func tableLookupStopsAtSplitViewBoundary() {
        let splitView = NSSplitView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let sidebarPane = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 600))
        let detailPane = NSView(frame: NSRect(x: 220, y: 0, width: 580, height: 600))
        splitView.addArrangedSubview(sidebarPane)
        splitView.addArrangedSubview(detailPane)

        let sidebarTable = NSTableView(frame: NSRect(x: 0, y: 0, width: 220, height: 600))
        sidebarPane.addSubview(sidebarTable)

        let anchorContainer = NSView(frame: .zero)
        let anchorView = NSView(frame: .zero)
        anchorContainer.addSubview(anchorView)
        detailPane.addSubview(anchorContainer)

        // Detail pane has no NSTableView yet: walk must stop at NSSplitView and NOT match sidebarTable.
        #expect(HighlightListRowHeightHelper.locateEnclosingTableView(from: anchorView) == nil)

        // Adding detail pane's own NSTableView matches that table specifically.
        let detailScroll = NSScrollView(frame: detailPane.bounds)
        let detailTable = NSTableView(frame: detailPane.bounds)
        detailScroll.documentView = detailTable
        detailPane.addSubview(detailScroll)

        let matched = HighlightListRowHeightHelper.locateEnclosingTableView(from: anchorView)
        #expect(matched === detailTable)
        #expect(matched !== sidebarTable)
    }

    // MARK: - Window & View Hierarchy Helpers

    private func makeOffscreenWindow<Content: View>(
        rootView: Content,
        size: NSSize
    ) async -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.orderBack(nil)
        await settleLayout(in: window)
        return window
    }

    private func settleLayout(in window: NSWindow) async {
        for _ in 0..<3 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(80))
        }
        window.layoutIfNeeded()
    }

    private func locateMiddlePaneTableView(in window: NSWindow) -> NSTableView? {
        guard let rootView = window.contentView else { return nil }
        let splitViews = descendants(of: rootView, matching: NSSplitView.self)
        guard let masterDetailSplitView = splitViews.last(where: { $0.arrangedSubviews.count >= 2 }) else {
            return nil
        }
        let highlightListPaneView = masterDetailSplitView.arrangedSubviews[0]
        return descendants(of: highlightListPaneView, matching: NSTableView.self).first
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

    private func makeAppStateWithInitialHighlight() throws -> (AppState, CapturedSource, UUID, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "SwiftUI List Row Height Test",
            url: "https://example.com/list-row-height",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/list-row-height"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Initial highlight already displayed in the middle column.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "",
            tagNames: []
        )

        let suiteName = "justhighlights.tests.rowheight.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = RowHeightStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: RowHeightStubFrontmostAppProvider(),
            textExtractor: RowHeightStubTextExtractor(),
            sourceResolver: RowHeightStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/row-height-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: RowHeightStubHotkeyService()
        )
        return (appState, source, saved.id, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct RowHeightStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct RowHeightStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct RowHeightStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct RowHeightStubSourceResolver: SourceResolving, Sendable {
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

private struct RowHeightStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
