import AppKit
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("HighlightList Selection Style", .serialized)
@MainActor
struct HighlightListSelectionStyleTests {
    @Test("Light mode: selected highlight row disables system selection highlight and paints transparent outer margin")
    func lightModeSelectedRowHasNoSystemSelectionBackground() async throws {
        let (appState, _, highlightIDs, cleanup) = try makeAppState(initialQuoteCount: 2)
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        let window = await makeOffscreenWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1080, height: 700),
            appearance: NSAppearance(named: .aqua)
        )
        defer { window.close() }

        let firstID = try #require(session.vm.highlights.first?.id)
        #expect(highlightIDs.contains(firstID))
        session.vm.selectedHighlightIDs = [firstID]
        await settleLayout(in: window)

        let table = try #require(
            locateMiddlePaneTableView(in: window),
            "Expected to locate middle pane NSTableView inside MainWindowContentView"
        )
        #expect(table.numberOfRows == 2)
        #expect(table.selectionHighlightStyle == .none)

        let selectedRowView = try #require(
            table.rowView(atRow: 0, makeIfNecessary: false),
            "Expected row 0 view to be materialized"
        )
        let unselectedRowView = try #require(
            table.rowView(atRow: 1, makeIfNecessary: false),
            "Expected row 1 view to be materialized"
        )

        #expect(selectedRowView.isSelected)
        #expect(!unselectedRowView.isSelected)
        #expect(selectedRowView.selectionHighlightStyle == .none)

        let selectedMarginPoint = NSPoint(x: selectedRowView.bounds.midX, y: 2)
        let unselectedMarginPoint = NSPoint(x: unselectedRowView.bounds.midX, y: 2)
        let selectedLeadingMarginPoint = NSPoint(x: 6, y: selectedRowView.bounds.midY)

        let selectedTopAlpha = try samplePixelAlpha(in: selectedRowView, at: selectedMarginPoint)
        let selectedLeadingAlpha = try samplePixelAlpha(in: selectedRowView, at: selectedLeadingMarginPoint)
        let unselectedTopAlpha = try samplePixelAlpha(in: unselectedRowView, at: unselectedMarginPoint)

        #expect(
            selectedTopAlpha == 0,
            "Selected row top inset margin should be transparent (alpha 0), got \(selectedTopAlpha)"
        )
        #expect(
            selectedLeadingAlpha == 0,
            "Selected row leading inset margin should be transparent (alpha 0), got \(selectedLeadingAlpha)"
        )
        #expect(
            selectedTopAlpha == unselectedTopAlpha,
            "Selected row outer margin alpha (\(selectedTopAlpha)) should match unselected row (\(unselectedTopAlpha))"
        )
    }

    @Test("Dark mode: selected row has no selection background on initial and changed selection, and native selection updates vm")
    func darkModeSelectedRowAndSelectionChangeHaveNoSystemSelectionBackground() async throws {
        let (appState, _, _, cleanup) = try makeAppState(initialQuoteCount: 2)
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        let window = await makeOffscreenWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1080, height: 700),
            appearance: NSAppearance(named: .darkAqua)
        )
        defer { window.close() }

        #expect(session.vm.highlights.count == 2)
        let row0ID = session.vm.highlights[0].id
        let row1ID = session.vm.highlights[1].id

        session.vm.selectedHighlightIDs = [row0ID]
        await settleLayout(in: window)

        let table = try #require(
            locateMiddlePaneTableView(in: window),
            "Expected to locate middle pane NSTableView inside MainWindowContentView"
        )
        #expect(table.numberOfRows == 2)
        #expect(table.selectionHighlightStyle == .none)

        let row0View = try #require(table.rowView(atRow: 0, makeIfNecessary: false))
        #expect(row0View.isSelected)
        #expect(row0View.selectionHighlightStyle == .none)

        let initialTopAlpha = try samplePixelAlpha(
            in: row0View,
            at: NSPoint(x: row0View.bounds.midX, y: 2)
        )
        let initialLeadingAlpha = try samplePixelAlpha(
            in: row0View,
            at: NSPoint(x: 6, y: row0View.bounds.midY)
        )
        #expect(
            initialTopAlpha == 0,
            "Dark mode initial selected row top margin should be transparent, got \(initialTopAlpha)"
        )
        #expect(
            initialLeadingAlpha == 0,
            "Dark mode initial selected row leading margin should be transparent, got \(initialLeadingAlpha)"
        )

        // Drive native NSTableView selection to row 1 and verify both SwiftUI binding and transparent outer margin.
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        await settleLayout(in: window)

        #expect(
            session.vm.selectedHighlightIDs == [row1ID],
            "Selecting row 1 via NSTableView must update session.vm.selectedHighlightIDs"
        )
        #expect(table.selectionHighlightStyle == .none)

        let row1View = try #require(table.rowView(atRow: 1, makeIfNecessary: false))
        #expect(row1View.isSelected)
        #expect(row1View.selectionHighlightStyle == .none)

        let updatedTopAlpha = try samplePixelAlpha(
            in: row1View,
            at: NSPoint(x: row1View.bounds.midX, y: 2)
        )
        let updatedLeadingAlpha = try samplePixelAlpha(
            in: row1View,
            at: NSPoint(x: 6, y: row1View.bounds.midY)
        )
        #expect(
            updatedTopAlpha == 0,
            "Dark mode changed selected row top margin should be transparent, got \(updatedTopAlpha)"
        )
        #expect(
            updatedLeadingAlpha == 0,
            "Dark mode changed selected row leading margin should be transparent, got \(updatedLeadingAlpha)"
        )

        // Verify multi-selection still works natively and keeps transparent outer margins on both rows.
        table.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        await settleLayout(in: window)

        #expect(
            session.vm.selectedHighlightIDs == Set([row0ID, row1ID]),
            "Multi-selecting rows 0 and 1 via NSTableView must update session.vm.selectedHighlightIDs"
        )
        for row in 0..<2 {
            let multiRowView = try #require(table.rowView(atRow: row, makeIfNecessary: false))
            #expect(multiRowView.isSelected)
            #expect(multiRowView.selectionHighlightStyle == .none)
            let alpha = try samplePixelAlpha(
                in: multiRowView,
                at: NSPoint(x: multiRowView.bounds.midX, y: 2)
            )
            #expect(alpha == 0)
        }
    }

    @Test("Empty to non-empty transition applies selectionHighlightStyle .none to newly mounted NSTableView")
    func emptyToNonEmptyTransitionDisablesSelectionHighlightStyle() async throws {
        let (appState, source, _, cleanup) = try makeAppState(initialQuoteCount: 0)
        defer { cleanup() }

        let session = MainWindowSession(appState: appState)
        let window = await makeOffscreenWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            ),
            size: NSSize(width: 1080, height: 700),
            appearance: NSAppearance(named: .darkAqua)
        )
        defer { window.close() }

        #expect(session.vm.highlights.isEmpty)
        #expect(locateMiddlePaneTableView(in: window) == nil)

        let saved = try appState.repository.saveCaptured(
            CapturedPayload(
                quote: "First highlight inserted after mounting empty state.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_500)
            ),
            note: "",
            tagNames: []
        )
        appState.refreshLibraryState()
        await settleLayout(in: window)

        session.vm.selectedHighlightIDs = [saved.id]
        await settleLayout(in: window)

        let table = try #require(
            locateMiddlePaneTableView(in: window),
            "Expected newly mounted middle pane NSTableView after inserting first highlight"
        )
        #expect(table.numberOfRows == 1)
        #expect(table.selectionHighlightStyle == .none)

        let rowView = try #require(table.rowView(atRow: 0, makeIfNecessary: false))
        #expect(rowView.isSelected)
        #expect(rowView.selectionHighlightStyle == .none)

        let marginAlpha = try samplePixelAlpha(
            in: rowView,
            at: NSPoint(x: rowView.bounds.midX, y: 2)
        )
        #expect(marginAlpha == 0)
    }

    @Test("Selected card style contract preserves SageColors.primary border/source accent and constant card fill in Light & Dark")
    func selectedCardStyleContractPreservesThemeTokensInLightAndDark() throws {
        // Selected state
        #expect(HighlightListCardView.resolvedBorderColor(isSelected: true, isHovered: false) == SageColors.primary)
        #expect(HighlightListCardView.resolvedBorderWidth(isSelected: true) == SageBorder.selectedCard)
        #expect(HighlightListCardView.resolvedBorderWidth(isSelected: true) == 1.5)
        #expect(HighlightListCardView.resolvedSourceAccentColor(isSelected: true) == SageColors.primary)
        #expect(HighlightListCardView.resolvedCardBackgroundColor(isSelected: true) == SageColors.surfaceContainerLowest)

        // Unselected & hover states
        #expect(HighlightListCardView.resolvedBorderColor(isSelected: false, isHovered: false) == SageColors.outlineVariant)
        #expect(HighlightListCardView.resolvedBorderColor(isSelected: false, isHovered: true) == SageColors.primary)
        #expect(HighlightListCardView.resolvedBorderWidth(isSelected: false) == SageBorder.hairline)
        #expect(HighlightListCardView.resolvedSourceAccentColor(isSelected: false) == SageColors.onSurfaceVariant)
        #expect(HighlightListCardView.resolvedCardBackgroundColor(isSelected: false) == SageColors.surfaceContainerLowest)

        // Adaptive primary color resolution in Light (.aqua) and Dark (.darkAqua)
        let lightAppearance = try #require(NSAppearance(named: .aqua))
        let darkAppearance = try #require(NSAppearance(named: .darkAqua))

        let lightPrimaryHex = try resolveHexRGB(SageNSColors.primary, in: lightAppearance)
        let darkPrimaryHex = try resolveHexRGB(SageNSColors.primary, in: darkAppearance)
        #expect(lightPrimaryHex == 0x14422D)
        #expect(darkPrimaryHex == 0xA1D1B4)

        let lightCardFillHex = try resolveHexRGB(SageNSColors.surfaceContainerLowest, in: lightAppearance)
        let darkCardFillHex = try resolveHexRGB(SageNSColors.surfaceContainerLowest, in: darkAppearance)
        #expect(lightCardFillHex == 0xFFFFFF)
        #expect(darkCardFillHex == 0x0C0F0D)
    }

    // MARK: - Window & Rendering Helpers

    private func makeOffscreenWindow<Content: View>(
        rootView: Content,
        size: NSSize,
        appearance: NSAppearance?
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
        window.appearance = appearance
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.orderBack(nil)
        await settleLayout(in: window)
        return window
    }

    private func settleLayout(in window: NSWindow) async {
        for _ in 0..<3 {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            try? await Task.sleep(for: .milliseconds(80))
        }
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    private func samplePixelAlpha(in view: NSView, at point: NSPoint) throws -> CGFloat {
        let bounds = view.bounds
        let rep = try #require(
            view.bitmapImageRepForCachingDisplay(in: bounds),
            "Expected bitmapImageRepForCachingDisplay for view"
        )
        view.cacheDisplay(in: bounds, to: rep)

        let scaleX = CGFloat(rep.pixelsWide) / max(bounds.width, 1)
        let scaleY = CGFloat(rep.pixelsHigh) / max(bounds.height, 1)
        let pixelX = min(max(Int((point.x * scaleX).rounded(.down)), 0), rep.pixelsWide - 1)
        let pixelY = min(max(Int((point.y * scaleY).rounded(.down)), 0), rep.pixelsHigh - 1)
        let color = try #require(
            rep.colorAt(x: pixelX, y: pixelY),
            "Expected color at pixel (\(pixelX), \(pixelY))"
        )
        return color.alphaComponent
    }

    private func resolveHexRGB(_ color: NSColor, in appearance: NSAppearance) throws -> UInt32 {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        let srgb = try #require(resolved, "Expected sRGB color for appearance \(appearance.name.rawValue)")
        let r = UInt32((srgb.redComponent * 255.0).rounded())
        let g = UInt32((srgb.greenComponent * 255.0).rounded())
        let b = UInt32((srgb.blueComponent * 255.0).rounded())
        return (r << 16) | (g << 8) | b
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

    private func makeAppState(
        initialQuoteCount: Int
    ) throws -> (AppState, CapturedSource, [UUID], () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "SwiftUI List Selection Style Test",
            url: "https://example.com/list-selection-style",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/list-selection-style"
        )

        var savedIDs: [UUID] = []
        for index in 0..<initialQuoteCount {
            let saved = try repo.saveCaptured(
                CapturedPayload(
                    quote: "Highlight quote #\(index + 1) for list selection background verification.",
                    source: source,
                    capturedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index * 60))
                ),
                note: index == 0 ? "Sample note" : "",
                tagNames: index == 0 ? ["reading"] : []
            )
            savedIDs.append(saved.id)
        }

        let suiteName = "justhighlights.tests.selectionstyle.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = SelectionStyleStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: SelectionStyleStubFrontmostAppProvider(),
            textExtractor: SelectionStyleStubTextExtractor(),
            sourceResolver: SelectionStyleStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/selection-style-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: SelectionStyleStubHotkeyService()
        )
        return (appState, source, savedIDs, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct SelectionStyleStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct SelectionStyleStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct SelectionStyleStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct SelectionStyleStubSourceResolver: SourceResolving, Sendable {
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

private struct SelectionStyleStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
