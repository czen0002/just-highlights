import AppKit
import AppLocalization
import CaptureCoordinator
import CaptureEngine
import CoreModel
import CoreText
import Foundation
import Storage
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("CJK Quote Top Clipping Regressions", .serialized)
@MainActor
struct CJKQuoteTopClippingTests {
    private static let sampleChineseQuote = "量留好回溯次数应对暴击或意外情况，确保第一行中文顶部笔画完整显示不被裁剪。"

    @Test("SageTextStyle.cjkTopOverflowInset derives exact CoreText fallback ascender headroom for quoteLg and quoteMd")
    func cjkTopOverflowInsetMatchesCoreTextFallbackDelta() {
        for style in [SageTextStyle.quoteLg, .quoteMd] {
            let overflow = expectedCJKOverflow(for: style)
            let expected = overflow > 0 ? ceil(overflow) + 1 : 0
            #expect(
                style.cjkTopOverflowInset == expected,
                "Expected \(style).cjkTopOverflowInset == \(expected), got \(style.cjkTopOverflowInset)"
            )
            #expect(style.cjkTopOverflowInset > 0)
        }

        // Verify expected Newsreader values on macOS (8pt for quoteLg @ 19pt, 6pt for quoteMd @ 15pt)
        #expect(SageTextStyle.quoteLg.cjkTopOverflowInset >= 7)
        #expect(SageTextStyle.quoteMd.cjkTopOverflowInset >= 5)
    }

    @Test("SageTextEditorInsetHelper matches only the NSScrollView sharing the anchor's window-space frame")
    func textEditorInsetHelperIsolatesSiblingTextEditorsByFrame() throws {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 500, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        window.contentView = container

        let quoteScroll = NSScrollView(frame: NSRect(x: 20, y: 200, width: 460, height: 140))
        let quoteTextView = NSTextView(frame: quoteScroll.bounds)
        quoteScroll.documentView = quoteTextView

        let noteScroll = NSScrollView(frame: NSRect(x: 20, y: 20, width: 460, height: 120))
        let noteTextView = NSTextView(frame: noteScroll.bounds)
        noteScroll.documentView = noteTextView

        let quoteAnchor = NSView(frame: quoteScroll.frame)
        let unmatchedAnchor = NSView(frame: NSRect(x: 20, y: 360, width: 460, height: 24))

        container.addSubview(quoteAnchor)
        container.addSubview(quoteScroll)
        container.addSubview(noteScroll)
        container.addSubview(unmatchedAnchor)

        let matched = SageTextEditorInsetHelper.locateMatchingTextView(for: quoteAnchor)
        #expect(matched === quoteTextView)
        #expect(matched !== noteTextView)
        #expect(SageTextEditorInsetHelper.locateMatchingTextView(for: unmatchedAnchor) == nil)
    }

    @Test("HighlightInspectorView Chinese quote clears top clipping while leaving Note TextEditor untouched")
    func highlightInspectorChineseQuoteIsNotTopClippedAndLeavesNoteUntouched() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "中文摘录排版测试",
            url: "https://example.com/cjk-quote",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/cjk-quote"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: Self.sampleChineseQuote,
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Inspector note isolation check",
            tagNames: ["typography"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [saved.highlight.id]

        let window = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm)
                .environment(\.appLanguage, .zhHans),
            size: NSSize(width: 680, height: 720)
        )
        defer { window.close() }

        let rootView = try #require(window.contentView)
        let textViews = descendants(of: rootView, matching: NSTextView.self)

        let quoteTextView = try #require(
            textViews.first(where: { $0.string.contains("量留好回溯次数") }),
            "Expected to locate quote NSTextView in HighlightInspectorView (found \(textViews.count) NSTextViews)"
        )
        let noteTextView = try #require(
            textViews.first(where: { $0.string.contains("Inspector note isolation check") }),
            "Expected to locate sibling note NSTextView in HighlightInspectorView"
        )
        #expect(quoteTextView !== noteTextView)

        let topRenderY = try #require(
            firstLineTopRenderY(in: quoteTextView),
            "Expected first line layout fragment in HighlightInspectorView quote NSTextView"
        )
        #expect(
            topRenderY >= 0,
            "HighlightInspectorView Chinese quote line 0 is top-clipped at y=\(topRenderY)pt (textContainerInset=\(quoteTextView.textContainerInset))"
        )
        #expect(quoteTextView.textContainerInset.height == SageTextStyle.quoteLg.cjkTopOverflowInset)
        #expect(
            noteTextView.textContainerInset.height == 0,
            "Sibling Note TextEditor in HighlightInspectorView must remain untouched (got height=\(noteTextView.textContainerInset.height)pt)"
        )
    }

    @Test("QuickEditHighlightSheet Chinese quote clears top clipping while leaving Note TextEditor untouched")
    func quickEditHighlightSheetChineseQuoteIsNotTopClippedAndLeavesNoteUntouched() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://example.com/cjk-quick-edit",
            title: "中文快速编辑测试",
            url: "https://example.com/cjk-quick-edit",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        let highlight = Highlight(
            id: UUID(),
            sourceID: source.id,
            quote: Self.sampleChineseQuote,
            note: "QuickEdit note isolation check",
            createdAt: now,
            updatedAt: now
        )
        let detail = HighlightDetail(highlight: highlight, source: source, tags: [])

        let window = makeHostedWindow(
            rootView: QuickEditHighlightSheet(detail: detail) { _, _, _ in }
                .environment(\.appLanguage, .zhHans),
            size: NSSize(width: 560, height: 640)
        )
        defer { window.close() }

        let rootView = try #require(window.contentView)
        let textViews = descendants(of: rootView, matching: NSTextView.self)

        let quoteTextView = try #require(
            textViews.first(where: { $0.string.contains("量留好回溯次数") }),
            "Expected to locate quote NSTextView in QuickEditHighlightSheet (found \(textViews.count) NSTextViews)"
        )
        let noteTextView = try #require(
            textViews.first(where: { $0.string.contains("QuickEdit note isolation check") }),
            "Expected to locate sibling note NSTextView in QuickEditHighlightSheet"
        )
        #expect(quoteTextView !== noteTextView)

        let topRenderY = try #require(
            firstLineTopRenderY(in: quoteTextView),
            "Expected first line layout fragment in QuickEditHighlightSheet quote NSTextView"
        )
        #expect(
            topRenderY >= 0,
            "QuickEditHighlightSheet Chinese quote line 0 is top-clipped at y=\(topRenderY)pt (textContainerInset=\(quoteTextView.textContainerInset))"
        )
        #expect(quoteTextView.textContainerInset.height == SageTextStyle.quoteMd.cjkTopOverflowInset)
        #expect(
            noteTextView.textContainerInset.height == 0,
            "Sibling Note TextEditor in QuickEditHighlightSheet must remain untouched (got height=\(noteTextView.textContainerInset.height)pt)"
        )
    }

    @Test("OnboardingView Step 2 SelectableSampleTextView clears top clipping for Chinese sample text")
    func onboardingStep2ChineseSampleTextIsNotTopClipped() throws {
        let (appState, cleanup) = try makeOnboardingAppState()
        defer { cleanup() }
        appState.settings.languagePreference = .zhHans

        let window = makeHostedWindow(
            rootView: OnboardingView(appState: appState)
                .environment(\.appLanguage, .zhHans),
            size: OnboardingView.windowSize
        )
        defer { window.close() }

        let nextButtonProxy = try #require(
            hostedBottomRightActionProxy(in: window),
            "Expected Next button in hosted OnboardingView Step 1 footer"
        )
        clickViewCenter(nextButtonProxy, in: window)
        renderWindow(window, duration: 0.12)

        let rootView = try #require(window.contentView)
        let sampleTextView = try #require(
            descendants(of: rootView, matching: NSTextView.self)
                .first(where: { !$0.isEditable && $0.isSelectable }),
            "Expected SelectableSampleTextView NSTextView in OnboardingView Step 2"
        )
        #expect(sampleTextView.string == L10n.Onboarding.samplePassage(language: .zhHans))

        let topRenderY = try #require(
            firstLineTopRenderY(in: sampleTextView),
            "Expected first line layout fragment in SelectableSampleTextView"
        )
        #expect(
            topRenderY >= 0,
            "OnboardingView Step 2 Chinese sample text line 0 is top-clipped at y=\(topRenderY)pt (textContainerInset=\(sampleTextView.textContainerInset))"
        )
        #expect(sampleTextView.textContainerInset.height == SageTextStyle.quoteMd.cjkTopOverflowInset)
    }

    @Test("QuickNoteContentView expanded Chinese quote inside ScrollView clears CJK top overflow")
    func quickNoteExpandedChineseQuoteInsideScrollViewClearsTopOverflow() throws {
        let longChineseQuote = Array(repeating: Self.sampleChineseQuote, count: 14).joined(separator: "\n")
        let payload = CapturedPayload(
            quote: longChineseQuote,
            source: CapturedSource(
                kind: .web,
                title: "中文长摘录测试",
                url: "https://example.com/cjk-quick-note",
                filePath: nil,
                appName: "Safari",
                appBundleID: "com.apple.Safari",
                canonicalKey: "web:https://example.com/cjk-quick-note"
            ),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let draft = QuickNoteDraft(
            payload: payload,
            initialSourceTitle: "中文长摘录测试",
            availableTags: []
        )

        let window = makeHostedWindow(
            rootView: QuickNoteContentView(
                draft: draft,
                shortcutText: "⌥⇧N",
                initialQuoteExpanded: true,
                onSave: {},
                onSaveAndOpen: {},
                onCancel: {}
            )
            .environment(\.appLanguage, .zhHans),
            size: NSSize(width: QuickNotePanelController.panelWidth, height: QuickNotePanelController.maxPanelHeight)
        )
        defer { window.close() }

        let rootView = try #require(window.contentView)
        let quoteScrollView = try #require(
            descendants(of: rootView, matching: NSScrollView.self).first(where: { scrollView in
                !(scrollView.documentView is NSTextView)
                    && abs(scrollView.bounds.height - 148) <= 4
            }),
            "Expected expanded quote NSScrollView (~148pt tall) in QuickNoteContentView"
        )

        let clipView = quoteScrollView.contentView
        let clipBounds = clipView.bounds
        let rep = try #require(
            clipView.bitmapImageRepForCachingDisplay(in: clipBounds),
            "Expected bitmap representation for QuickNote expanded quote ScrollView"
        )
        clipView.cacheDisplay(in: clipBounds, to: rep)

        // Scan the leading text region (excluding any trailing vertical scroller) from the top clip edge downward.
        let scaleY = CGFloat(rep.pixelsHigh) / max(1, clipBounds.height)
        let scanWidth = max(1, Int(CGFloat(rep.pixelsWide) * 0.7))
        let scanHeight = min(rep.pixelsHigh, Int(ceil(32 * scaleY)))

        var firstInkRow: Int?
        for py in 0..<scanHeight {
            var rowHasInk = false
            for px in 0..<scanWidth {
                if let color = rep.colorAt(x: px, y: py), color.alphaComponent > 0.15 {
                    rowHasInk = true
                    break
                }
            }
            if rowHasInk {
                firstInkRow = py
                break
            }
        }

        let topInkRow = try #require(
            firstInkRow,
            "Expected rendered Chinese quote glyph pixels inside QuickNote expanded ScrollView"
        )
        #expect(
            topInkRow > 0,
            "QuickNoteContentView expanded Chinese quote glyphs hit/clip at the top ScrollView clip edge (firstInkRow=\(topInkRow)px)"
        )
    }

    // MARK: - Metrics & Layout Measurement Helpers

    private func expectedCJKOverflow(for style: SageTextStyle) -> CGFloat {
        let primaryFont = SageTypography.nsFont(for: style)
        let fallbackFont = CTFontCreateForString(
            primaryFont as CTFont,
            "汉" as CFString,
            CFRange(location: 0, length: 1)
        ) as NSFont
        return max(0, fallbackFont.ascender - primaryFont.ascender)
    }

    private func firstLineTopRenderY(in textView: NSTextView) -> CGFloat? {
        textView.layoutSubtreeIfNeeded()

        if let textLayoutManager = textView.textLayoutManager {
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            var firstFragment: NSTextLayoutFragment?
            textLayoutManager.enumerateTextLayoutFragments(
                from: textLayoutManager.documentRange.location,
                options: [.ensuresLayout]
            ) { fragment in
                firstFragment = fragment
                return false
            }
            guard let fragment = firstFragment else { return nil }
            return textView.textContainerOrigin.y
                + fragment.layoutFragmentFrame.minY
                + fragment.renderingSurfaceBounds.minY
        }

        guard let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return nil
        }
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(for: textContainer)
        guard glyphRange.length > 0 else { return nil }
        let lineGlyphRange = NSRange(location: glyphRange.location, length: 1)
        let rect = layoutManager.boundingRect(forGlyphRange: lineGlyphRange, in: textContainer)
        return textView.textContainerOrigin.y + rect.minY
    }

    // MARK: - Window & Hosting Helpers

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.orderBack(nil)
        renderWindow(window)
        return window
    }

    private func renderWindow(_ window: NSWindow, duration: TimeInterval = 0.08) {
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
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

    private func hostedBottomRightActionProxy(in window: NSWindow) -> NSView? {
        guard let rootView = window.contentView else { return nil }
        let proxies = descendants(of: rootView, matching: NSView.self).filter { view in
            (String(describing: type(of: view)).contains("KeyViewProxy") || view is NSButton)
                && view.bounds.width > 0
                && view.bounds.height > 0
        }
        return proxies.max { lhs, rhs in
            let lhsFrame = lhs.convert(lhs.bounds, to: nil)
            let rhsFrame = rhs.convert(rhs.bounds, to: nil)
            if abs(lhsFrame.minY - rhsFrame.minY) > 10 {
                return lhsFrame.minY > rhsFrame.minY
            }
            return lhsFrame.maxX < rhsFrame.maxX
        }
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

    private func makeOnboardingAppState() throws -> (AppState, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let suiteName = "com.justhighlights.tests.cjkclipping.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hans"] },
            launchPreferredLanguages: ["zh-Hans"]
        )
        let accessibilityClient = CJKClippingStubAccessibilityClient(trusted: false)
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: accessibilityClient,
            frontmostAppProvider: CJKClippingStubFrontmostAppProvider(),
            textExtractor: CJKClippingStubTextExtractor(),
            sourceResolver: CJKClippingStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/cjk-clipping-test.sqlite"),
            accessibility: accessibilityClient,
            hotkeyService: CJKClippingStubHotkeyService()
        )
        return (appState, {
            defaults.removePersistentDomain(forName: suiteName)
        })
    }
}

private struct CJKClippingStubAccessibilityClient: AccessibilityClient, Sendable {
    let trusted: Bool
    func isTrusted() -> Bool { trusted }
    func requestTrustPrompt() -> Bool { trusted }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct CJKClippingStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct CJKClippingStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct CJKClippingStubSourceResolver: SourceResolving, Sendable {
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

private struct CJKClippingStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
