import AppKit
import AppLocalization
import CoreModel
import Foundation
import KeyboardShortcuts
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("Floating Panels Sage Archive Redesign", .serialized)
@MainActor
struct FloatingPanelsRedesignTests {
    // MARK: - Toast Constants & Shortcuts

    @Test("ToastPanelController uses 380pt width, non-activating panel, FirstMouseHostingView, source icons, and shortcut fallback")
    func toastLayoutConstantsFirstMouseAndShortcutResolution() {
        #expect(ToastPanelController.panelWidth == 380)

        let panel = NonActivatingToastPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120))
        #expect(panel.canBecomeKey == false)
        #expect(panel.canBecomeMain == false)
        #expect(panel.isOpaque == false)
        #expect(panel.hasShadow == true)

        let hostingView = FirstMouseHostingView(rootView: EmptyView())
        #expect(hostingView.acceptsFirstMouse(for: nil) == true)

        #expect(SourceKind.web.panelIconName == "globe")
        #expect(SourceKind.pdf.panelIconName == "doc.richtext")
        #expect(SourceKind.app.panelIconName == "app.dashed")

        #expect(ToastPanelController.resolvedCaptureShortcutDisplay(shortcut: nil) == "⌥⇧H")
        let customShortcut = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .shift])
        #expect(
            ToastPanelController.resolvedCaptureShortcutDisplay(shortcut: customShortcut)
                == customShortcut.description
        )
    }

    // MARK: - ToastSavedView Localization

    @Test("ToastSavedView renders localized title, Undo, Add Note, quote, source title, and shortcut across all languages")
    func toastSavedViewRendersLocalizedCopyAcrossLanguages() {
        let quote = "Good tools disappear into the rhythm of thought."
        let sourceTitle = "Tools for Thought & Quiet Margins"
        let shortcut = "⌥⇧H"

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let view = ToastSavedView(
                quote: quote,
                sourceTitle: sourceTitle,
                sourceKind: .web,
                shortcutText: shortcut,
                onOpen: {},
                onAnnotate: {},
                onUndo: {},
                onHoverChanged: { _ in }
            )

            let rendered = collectSwiftUITextStrings(for: view, language: lang)
            #expect(rendered.contains(L10n.Toast.savedTitle(language: lang)))
            #expect(rendered.contains(L10n.Toast.undoButton(language: lang)))
            #expect(rendered.contains(L10n.Toast.addNoteButton(language: lang)))
            #expect(rendered.contains(quote))
            #expect(rendered.contains(sourceTitle))
            #expect(rendered.contains(shortcut))

            let window = makeHostedWindow(
                rootView: view.environment(\.appLanguage, lang),
                size: NSSize(width: ToastPanelController.panelWidth, height: 180)
            )
            defer { window.close() }
            let fittingWidth = window.contentView?.fittingSize.width ?? 0
            #expect(abs(fittingWidth - ToastPanelController.panelWidth) <= 2)
        }
    }

    // MARK: - ToastNoticeView Localization

    @Test("ToastNoticeView renders localized Reveal button only when onTap is provided across all languages")
    func toastNoticeViewRendersRevealButtonOnlyWhenClickableAcrossLanguages() {
        let message = "Exported 12 highlights"
        let subtitle = "~/Documents/highlights-2026-12.md"

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let clickableView = ToastNoticeView(
                message: message,
                subtitle: subtitle,
                isError: false,
                onTap: {},
                onHoverChanged: { _ in }
            )
            let clickableStrings = collectSwiftUITextStrings(for: clickableView, language: lang)
            #expect(clickableStrings.contains(message))
            #expect(clickableStrings.contains(subtitle))
            #expect(clickableStrings.contains(L10n.Toast.noticeReveal(language: lang)))

            let plainView = ToastNoticeView(
                message: message,
                subtitle: subtitle,
                isError: true,
                onTap: nil,
                onHoverChanged: { _ in }
            )
            let plainStrings = collectSwiftUITextStrings(for: plainView, language: lang)
            #expect(plainStrings.contains(message))
            #expect(plainStrings.contains(subtitle))
            #expect(!plainStrings.contains(L10n.Toast.noticeReveal(language: lang)))
        }
    }

    @Test("Non-clickable ToastNoticeView expands vertically for two-line messages from initial 10pt hosting height")
    func nonClickableToastNoticeViewExpandsVerticallyForMultiLineMessage() {
        let singleLineView = ToastNoticeView(
            message: "Saved",
            subtitle: nil,
            isError: true,
            onTap: nil,
            onHoverChanged: { _ in }
        )
        .environment(\.appLanguage, .en)

        let twoLineView = ToastNoticeView(
            message: "Failed to save highlight because the local SQLite database is temporarily locked by another operation.",
            subtitle: nil,
            isError: true,
            onTap: nil,
            onHoverChanged: { _ in }
        )
        .environment(\.appLanguage, .en)

        let singleHost = FirstMouseHostingView(rootView: singleLineView)
        singleHost.frame = NSRect(x: 0, y: 0, width: ToastPanelController.panelWidth, height: 10)
        singleHost.layoutSubtreeIfNeeded()

        let twoLineHost = FirstMouseHostingView(rootView: twoLineView)
        twoLineHost.frame = NSRect(x: 0, y: 0, width: ToastPanelController.panelWidth, height: 10)
        twoLineHost.layoutSubtreeIfNeeded()

        #expect(
            twoLineHost.fittingSize.height > singleHost.fittingSize.height + 10,
            "Expected 2-line non-clickable notice (\(twoLineHost.fittingSize.height)pt) to grow taller than 1-line notice (\(singleHost.fittingSize.height)pt)"
        )
    }

    // MARK: - Hosted Toast Hit-Testing

    @Test("Hosted ToastNoticeView triggers onTap from both Reveal button and card body on first click")
    func hostedToastNoticeViewHitTestingWorksForRevealAndCardBody() throws {
        var tapCount = 0
        let view = ToastNoticeView(
            message: "Exported 12 highlights",
            subtitle: "~/Documents/highlights-2026-12.md",
            isError: false,
            onTap: { tapCount += 1 },
            onHoverChanged: { _ in }
        )
        .environment(\.appLanguage, .en)

        let (window, hostingView) = makeFirstMouseHostedWindow(
            rootView: view,
            width: ToastPanelController.panelWidth
        )
        defer { window.close() }

        #expect(hostingView.acceptsFirstMouse(for: nil) == true)

        // Click on the trailing Reveal button (right side of the card)
        let revealPoint = NSPoint(
            x: hostingView.bounds.maxX - 42,
            y: hostingView.bounds.midY
        )
        clickWindowPoint(hostingView.convert(revealPoint, to: nil), in: window)
        renderWindow(window)
        #expect(tapCount == 1, "Expected clicking Reveal button to trigger onTap")

        // Click on the leading/middle card content area
        let bodyPoint = NSPoint(
            x: hostingView.bounds.minX + 80,
            y: hostingView.bounds.midY
        )
        clickWindowPoint(hostingView.convert(bodyPoint, to: nil), in: window)
        renderWindow(window)
        #expect(tapCount == 2, "Expected clicking notice card body to also trigger onTap")
    }

    @Test("Hosted ToastSavedView triggers onUndo, onAnnotate, and card background onOpen independently")
    func hostedToastSavedViewHitTestingWorksForCardUndoAndAddNote() throws {
        var openCount = 0
        var undoCount = 0
        var annotateCount = 0

        let view = ToastSavedView(
            quote: "Good tools disappear into the rhythm of thought.",
            sourceTitle: "Tools for Thought & Quiet Margins",
            sourceKind: .pdf,
            shortcutText: "⌥⇧H",
            onOpen: { openCount += 1 },
            onAnnotate: { annotateCount += 1 },
            onUndo: { undoCount += 1 },
            onHoverChanged: { _ in }
        )
        .environment(\.appLanguage, .en)

        let (window, hostingView) = makeFirstMouseHostedWindow(
            rootView: view,
            width: ToastPanelController.panelWidth
        )
        defer { window.close() }

        let proxies = hostedActionProxies(in: window)
        // Bottom-most row of action proxies are Undo (left) and Add Note (right)
        let footerProxies = proxies
            .filter { proxy in
                let frame = proxy.convert(proxy.bounds, to: nil)
                return frame.height < 48 && frame.minY < 60
            }
            .sorted { lhs, rhs in
                lhs.convert(lhs.bounds, to: nil).minX < rhs.convert(rhs.bounds, to: nil).minX
            }

        #expect(footerProxies.count == 2, "Expected Undo and Add Note buttons in ToastSavedView footer, found \(footerProxies.count)")
        let undoProxy = try #require(footerProxies.first)
        let addNoteProxy = try #require(footerProxies.last)

        clickViewCenter(undoProxy, in: window)
        renderWindow(window)
        #expect(undoCount == 1)
        #expect(annotateCount == 0)
        #expect(openCount == 0)

        clickViewCenter(addNoteProxy, in: window)
        renderWindow(window)
        #expect(undoCount == 1)
        #expect(annotateCount == 1)
        #expect(openCount == 0)

        // Click middle-upper quote body region to trigger card onOpen
        let bodyPoint = NSPoint(
            x: hostingView.bounds.midX,
            y: hostingView.bounds.maxY - 64
        )
        clickWindowPoint(hostingView.convert(bodyPoint, to: nil), in: window)
        renderWindow(window)
        #expect(openCount == 1)
        #expect(undoCount == 1)
        #expect(annotateCount == 1)
    }

    // MARK: - QuickNote Layout Constants & Clamping

    @Test("QuickNotePanelController exposes 512pt width and clamps panel frame strictly inside visibleFrame")
    func quickNotePanelWidthAndClampedPanelFrameInvariants() {
        #expect(QuickNotePanelController.panelWidth == 512)
        #expect(QuickNotePanelController.defaultPanelHeight == 448)
        #expect(QuickNotePanelController.minPanelHeight == 420)
        #expect(QuickNotePanelController.maxPanelHeight == 580)

        #expect(QuickNotePanelController.resolvedCaptureWithNoteShortcutDisplay(shortcut: nil) == "⌥⇧N")

        // 1. Standard display: oversized expanded height clamps to maxPanelHeight and stays inside visibleFrame
        let standardScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let expandedFrame = QuickNotePanelController.clampedPanelFrame(
            for: NSSize(width: QuickNotePanelController.panelWidth, height: 760),
            in: standardScreen
        )
        #expect(expandedFrame.width == 512)
        #expect(expandedFrame.height == QuickNotePanelController.maxPanelHeight)
        #expect(standardScreen.contains(expandedFrame))

        // 2. Undersized height clamps up to minPanelHeight on normal screen
        let compactFrame = QuickNotePanelController.clampedPanelFrame(
            for: NSSize(width: QuickNotePanelController.panelWidth, height: 280),
            in: standardScreen
        )
        #expect(compactFrame.height == QuickNotePanelController.minPanelHeight)
        #expect(standardScreen.contains(compactFrame))

        // 3. Dynamic resize with existingFrame preserves top-edge anchor when space permits
        let initialFrame = NSRect(x: 464, y: 300, width: 512, height: 448)
        let resizedFrame = QuickNotePanelController.clampedPanelFrame(
            for: NSSize(width: 512, height: 560),
            in: standardScreen,
            existingFrame: initialFrame
        )
        #expect(resizedFrame.height == 560)
        #expect(abs(resizedFrame.maxY - initialFrame.maxY) <= 1)
        #expect(abs(resizedFrame.midX - initialFrame.midX) <= 1)
        #expect(standardScreen.contains(resizedFrame))

        // 4. Dynamic resize near bottom edge shifts upward so panel never leaves visibleFrame
        let lowExisting = NSRect(x: 464, y: 30, width: 512, height: 448)
        let lowResized = QuickNotePanelController.clampedPanelFrame(
            for: NSSize(width: 512, height: 580),
            in: standardScreen,
            existingFrame: lowExisting
        )
        #expect(lowResized.height == 580)
        #expect(standardScreen.contains(lowResized))

        // 5. Small display smaller than minPanelHeight still stays strictly inside visibleFrame
        let smallScreen = NSRect(x: 100, y: 50, width: 480, height: 380)
        let smallClamped = QuickNotePanelController.clampedPanelFrame(
            for: NSSize(width: QuickNotePanelController.panelWidth, height: 580),
            in: smallScreen
        )
        #expect(smallClamped.width <= smallScreen.width)
        #expect(smallClamped.height <= smallScreen.height)
        #expect(smallScreen.contains(smallClamped))
    }

    // MARK: - QuickNoteContentView Localization & Quote Expansion

    @Test("QuickNoteContentView renders all Stitch localized sections and Show full / Collapse labels across all languages")
    func quickNoteContentViewRendersLocalizedCopyAndExpansionAcrossLanguages() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://quietmargins.org/essays/tools-for-thought",
            title: "Tools for Thought & Quiet Margins",
            url: "https://quietmargins.org/essays/tools-for-thought",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        let highlight = Highlight(
            id: UUID(),
            sourceID: source.id,
            quote: "Good tools disappear into the rhythm of thought; they preserve the spark of a passage without demanding your attention or polluting your clipboard.",
            note: "Silent capture by default.",
            createdAt: now,
            updatedAt: now
        )
        let workflowTag = CoreModel.Tag(id: UUID(), name: "workflow", normalizedName: "workflow")
        let typographyTag = CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography")
        let detail = HighlightDetail(highlight: highlight, source: source, tags: [workflowTag])
        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let collapsedDraft = QuickNoteDraft(detail: detail, availableTags: [workflowTag, typographyTag])
            let collapsedView = QuickNoteContentView(
                draft: collapsedDraft,
                shortcutText: "⌥⇧N",
                onSave: {},
                onSaveAndOpen: {},
                onCancel: {}
            )

            let collapsedStrings = collectSwiftUITextStrings(for: collapsedView, language: lang)
            #expect(collapsedStrings.contains(L10n.QuickNote.windowTitle(language: lang)))
            #expect(collapsedStrings.contains("⌥⇧N"))
            #expect(collapsedStrings.contains(L10n.QuickNote.sourceTitleLabel(language: lang)))
            #expect(collapsedStrings.contains(L10n.Inspector.quoteTitle(language: lang)))
            #expect(collapsedStrings.contains(L10n.QuickNote.quoteShowFull(language: lang)))
            #expect(!collapsedStrings.contains(L10n.QuickNote.quoteCollapse(language: lang)))
            #expect(collapsedStrings.contains(L10n.Inspector.noteTitle(language: lang)))
            #expect(collapsedStrings.contains(L10n.QuickEdit.tagsSuggestedLabel(language: lang)))
            #expect(collapsedStrings.contains(L10n.App.cancel(language: lang)))
            #expect(collapsedStrings.contains(L10n.QuickNote.saveAndViewButton(language: lang)))
            #expect(collapsedStrings.contains(L10n.App.save(language: lang)))
            #expect(collapsedStrings.contains("#workflow"))
            #expect(collapsedStrings.contains("#typography"))

            let expandedDraft = QuickNoteDraft(detail: detail, availableTags: [workflowTag, typographyTag])
            let expandedView = QuickNoteContentView(
                draft: expandedDraft,
                shortcutText: "⌥⇧N",
                initialQuoteExpanded: true,
                onSave: {},
                onSaveAndOpen: {},
                onCancel: {}
            )
            let expandedStrings = collectSwiftUITextStrings(for: expandedView, language: lang)
            #expect(expandedStrings.contains(L10n.QuickNote.quoteCollapse(language: lang)))
            #expect(!expandedStrings.contains(L10n.QuickNote.quoteShowFull(language: lang)))
        }
    }

    @Test("QuickNoteContentView fits 512pt width and expands height smoothly when quote preview expands")
    func quickNoteContentViewFittingHeightGrowsOnQuoteExpansion() {
        let longQuote = Array(
            repeating: "Good tools disappear into the rhythm of thought; they preserve the spark of a passage without demanding your attention.",
            count: 6
        ).joined(separator: " ")

        let payload = CapturedPayload(
            quote: longQuote,
            source: CapturedSource(
                kind: .pdf,
                title: "Quiet Margins.pdf",
                url: nil,
                filePath: "/books/quiet-margins.pdf",
                appName: "Preview",
                appBundleID: "com.apple.Preview",
                canonicalKey: "file:/books/quiet-margins.pdf"
            ),
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let collapsedDraft = QuickNoteDraft(
            payload: payload,
            initialSourceTitle: "Quiet Margins.pdf",
            availableTags: [
                CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography")
            ]
        )
        let expandedDraft = QuickNoteDraft(
            payload: payload,
            initialSourceTitle: "Quiet Margins.pdf",
            availableTags: [
                CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography")
            ]
        )

        let collapsedController = NSHostingController(
            rootView: QuickNoteContentView(
                draft: collapsedDraft,
                shortcutText: "⌥⇧N",
                initialQuoteExpanded: false,
                onSave: {},
                onSaveAndOpen: {},
                onCancel: {}
            )
            .environment(\.appLanguage, .en)
        )
        let expandedController = NSHostingController(
            rootView: QuickNoteContentView(
                draft: expandedDraft,
                shortcutText: "⌥⇧N",
                initialQuoteExpanded: true,
                onSave: {},
                onSaveAndOpen: {},
                onCancel: {}
            )
            .environment(\.appLanguage, .en)
        )

        let collapsedSize = collapsedController.view.fittingSize
        let expandedSize = expandedController.view.fittingSize

        #expect(abs(collapsedSize.width - QuickNotePanelController.panelWidth) <= 2)
        #expect(abs(expandedSize.width - QuickNotePanelController.panelWidth) <= 2)
        #expect(
            expandedSize.height > collapsedSize.height + 20,
            "Expected expanded quote view height (\(expandedSize.height)pt) to exceed collapsed height (\(collapsedSize.height)pt)"
        )
    }

    // MARK: - Live QuickNotePanel Safe-Area, Clamping & Dynamic Resize Regressions

    @Test("Live QuickNotePanel clears titlebar safe-area inset so header sits flush at top and close button dismisses")
    func liveQuickNotePanelHasNoTitlebarSafeAreaGapAndCloseButtonWorks() throws {
        _ = NSApplication.shared
        let controller = QuickNotePanelController()
        defer { controller.dismiss() }

        let baseOrigin = NSScreen.main?.visibleFrame.origin ?? NSPoint(x: 100, y: 100)
        let standardFrame = NSRect(origin: baseOrigin, size: NSSize(width: 1440, height: 900))
        controller.visibleFrameProvider = { _ in standardFrame }

        let (detail, tags) = makeRichQuickNoteDetail(longQuote: false)
        controller.present(for: detail, availableTags: tags) { _, _, _, _ in }

        let panel = try #require(controller.currentPanel)
        let contentView = try #require(panel.contentView)
        renderWindow(panel)

        // Header close button sits at top-right of the card (12pt top padding, 32pt height) —
        // NOT pushed down by an extra 32pt transparent titlebar safe-area dead strip (~44pt).
        let closeProxy = try #require(
            hostedTopRightActionProxy(in: panel),
            "Expected header close button proxy in live QuickNotePanel"
        )
        let closeFrame = closeProxy.convert(closeProxy.bounds, to: nil)
        let topInset = contentView.bounds.maxY - closeFrame.maxY
        #expect(
            topInset <= 20,
            "Expected header close button flush near panel top (<= 20pt), got \(topInset)pt (indicates titlebar safe-area gap)"
        )
        #expect(closeFrame.minY >= contentView.bounds.minY)
        #expect(closeFrame.maxY <= contentView.bounds.maxY)

        // Clicking header close button cleanly dismisses the panel
        clickViewCenter(closeProxy, in: panel)
        renderWindow(panel)
        #expect(controller.isPresented == false)
    }

    @Test("Live QuickNotePanel clamps expanded long quote and wrapping tags to maxPanelHeight and shrinks back on collapse")
    func liveQuickNotePanelClampsExpansionToMaxHeightAndShrinksOnCollapse() throws {
        _ = NSApplication.shared
        let baseOrigin = NSScreen.main?.visibleFrame.origin ?? NSPoint(x: 100, y: 100)
        let standardFrame = NSRect(origin: baseOrigin, size: NSSize(width: 1440, height: 900))

        // Part 1: Typical tag count + long quote starts below maxPanelHeight, grows and clamps on expand, shrinks back on collapse
        do {
            let controller = QuickNotePanelController()
            defer { controller.dismiss() }
            controller.visibleFrameProvider = { _ in standardFrame }

            let (detail, tags) = makeRichQuickNoteDetail(longQuote: true, heavyWrappingTags: false)
            controller.present(for: detail, availableTags: tags) { _, _, _, _ in }

            let panel = try #require(controller.currentPanel)
            let contentView = try #require(panel.contentView)
            renderWindow(panel)

            let collapsedHeight = panel.frame.height
            #expect(
                collapsedHeight < QuickNotePanelController.maxPanelHeight,
                "Expected collapsed panel with standard tags (\(collapsedHeight)pt) to fit below maxPanelHeight (\(QuickNotePanelController.maxPanelHeight)pt)"
            )
            #expect(standardFrame.contains(panel.frame))

            let toggleProxy = try #require(
                hostedQuoteToggleProxy(in: panel),
                "Expected Show full toggle button proxy in live QuickNotePanel"
            )

            // Expand the long quote
            clickViewCenter(toggleProxy, in: panel)
            renderWindow(panel)
            renderWindow(panel)
            #expect(
                controller.isQuoteExpanded == true,
                "Expected clicking Show full toggle (frame: \(toggleProxy.convert(toggleProxy.bounds, to: nil))) to set isQuoteExpanded = true"
            )

            let expandedHeight = panel.frame.height
            #expect(
                expandedHeight <= QuickNotePanelController.maxPanelHeight,
                "Expected expanded QuickNotePanel height (\(expandedHeight)pt) to clamp at <= \(QuickNotePanelController.maxPanelHeight)pt"
            )
            #expect(
                expandedHeight > collapsedHeight,
                "Expected expanded height (\(expandedHeight)pt) to grow beyond collapsed height (\(collapsedHeight)pt)"
            )
            #expect(standardFrame.contains(panel.frame))

            // Header close button and footer Save button must remain strictly inside panel bounds (unclipped)
            let closeProxy = try #require(hostedTopRightActionProxy(in: panel))
            let saveProxy = try #require(hostedBottomRightActionProxy(in: panel))
            let closeFrame = closeProxy.convert(closeProxy.bounds, to: nil)
            let saveFrame = saveProxy.convert(saveProxy.bounds, to: nil)
            #expect(contentView.bounds.contains(closeFrame), "Header close button clipped: \(closeFrame) vs \(contentView.bounds)")
            #expect(contentView.bounds.contains(saveFrame), "Footer save button clipped: \(saveFrame) vs \(contentView.bounds)")

            // Collapse the quote back and verify panel shrinks cleanly
            let collapseProxy = try #require(hostedQuoteToggleProxy(in: panel))
            clickViewCenter(collapseProxy, in: panel)
            renderWindow(panel)
            renderWindow(panel)

            let recollapsedHeight = panel.frame.height
            #expect(
                recollapsedHeight < expandedHeight,
                "Expected re-collapsed QuickNotePanel height (\(recollapsedHeight)pt) to shrink below expanded height (\(expandedHeight)pt)"
            )
            #expect(abs(recollapsedHeight - collapsedHeight) <= 2)
        }

        // Part 2: Heavy wrapping tags + expanded long quote must stay strictly clamped <= maxPanelHeight without clipping header/footer
        do {
            let controller = QuickNotePanelController()
            defer { controller.dismiss() }
            controller.visibleFrameProvider = { _ in standardFrame }

            let (detail, tags) = makeRichQuickNoteDetail(longQuote: true, heavyWrappingTags: true)
            controller.present(for: detail, availableTags: tags) { _, _, _, _ in }

            let panel = try #require(controller.currentPanel)
            let contentView = try #require(panel.contentView)
            renderWindow(panel)

            #expect(panel.frame.height <= QuickNotePanelController.maxPanelHeight)
            #expect(standardFrame.contains(panel.frame))

            let toggleProxy = try #require(hostedQuoteToggleProxy(in: panel))
            clickViewCenter(toggleProxy, in: panel)
            renderWindow(panel)
            renderWindow(panel)

            #expect(panel.frame.height <= QuickNotePanelController.maxPanelHeight)
            #expect(standardFrame.contains(panel.frame))

            let closeProxy = try #require(hostedTopRightActionProxy(in: panel))
            let saveProxy = try #require(hostedBottomRightActionProxy(in: panel))
            #expect(contentView.bounds.contains(closeProxy.convert(closeProxy.bounds, to: nil)))
            #expect(contentView.bounds.contains(saveProxy.convert(saveProxy.bounds, to: nil)))
        }
    }

    @Test("Live QuickNotePanel clamps strictly within compact 460pt visibleFrame without clipping header or footer")
    func liveQuickNotePanelClampsToCompactVisibleFrameWithoutClippingChrome() throws {
        _ = NSApplication.shared
        let controller = QuickNotePanelController()
        defer { controller.dismiss() }

        let baseOrigin = NSScreen.main?.visibleFrame.origin ?? NSPoint(x: 100, y: 100)
        let compactFrame = NSRect(
            x: baseOrigin.x + 40,
            y: baseOrigin.y + 40,
            width: 800,
            height: 460
        )
        controller.visibleFrameProvider = { _ in compactFrame }

        var savedCount = 0
        let (detail, tags) = makeRichQuickNoteDetail(longQuote: true)
        controller.present(for: detail, availableTags: tags) { _, _, _, mode in
            if mode == .saveOnly {
                savedCount += 1
            }
        }

        let panel = try #require(controller.currentPanel)
        let contentView = try #require(panel.contentView)
        renderWindow(panel)

        #expect(
            panel.frame.height <= compactFrame.height,
            "Expected panel height (\(panel.frame.height)pt) <= compact visibleFrame height (\(compactFrame.height)pt)"
        )
        #expect(
            compactFrame.contains(panel.frame),
            "Expected panel frame \(panel.frame) strictly inside compact visibleFrame \(compactFrame)"
        )

        let closeProxy = try #require(hostedTopRightActionProxy(in: panel))
        let saveProxy = try #require(hostedBottomRightActionProxy(in: panel))
        let closeFrame = closeProxy.convert(closeProxy.bounds, to: nil)
        let saveFrame = saveProxy.convert(saveProxy.bounds, to: nil)

        #expect(contentView.bounds.contains(closeFrame), "Header close button clipped on compact screen")
        #expect(contentView.bounds.contains(saveFrame), "Footer Save button clipped on compact screen")

        // Verify footer Save button is actually clickable on the compact clamped panel
        clickViewCenter(saveProxy, in: panel)
        renderWindow(panel)
        #expect(savedCount == 1)
    }

    private func makeRichQuickNoteDetail(
        longQuote: Bool,
        heavyWrappingTags: Bool = true
    ) -> (HighlightDetail, [CoreModel.Tag]) {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://quietmargins.org/essays/tools-for-thought",
            title: "Tools for Thought & Quiet Margins",
            url: "https://quietmargins.org/essays/tools-for-thought",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        let quoteText: String
        if longQuote {
            quoteText = Array(
                repeating: "Good tools disappear into the rhythm of thought; they preserve the spark of a passage without demanding your attention or polluting your clipboard across deep archival sessions.",
                count: 6
            ).joined(separator: " ")
        } else {
            quoteText = "Good tools disappear into the rhythm of thought."
        }
        let highlight = Highlight(
            id: UUID(),
            sourceID: source.id,
            quote: quoteText,
            note: "Silent capture by default.",
            createdAt: now,
            updatedAt: now
        )
        let selectedTags = [
            CoreModel.Tag(id: UUID(), name: "workflow", normalizedName: "workflow"),
            CoreModel.Tag(id: UUID(), name: "calm-ui", normalizedName: "calm-ui"),
            CoreModel.Tag(id: UUID(), name: "archival-design", normalizedName: "archival-design"),
            CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography"),
            CoreModel.Tag(id: UUID(), name: "reading-notes", normalizedName: "reading-notes"),
            CoreModel.Tag(id: UUID(), name: "local-first", normalizedName: "local-first"),
        ]
        let suggestedTags = [
            CoreModel.Tag(id: UUID(), name: "zettelkasten", normalizedName: "zettelkasten"),
            CoreModel.Tag(id: UUID(), name: "research", normalizedName: "research"),
            CoreModel.Tag(id: UUID(), name: "marginalia", normalizedName: "marginalia"),
            CoreModel.Tag(id: UUID(), name: "swiftui", normalizedName: "swiftui"),
            CoreModel.Tag(id: UUID(), name: "macos-native", normalizedName: "macos-native"),
            CoreModel.Tag(id: UUID(), name: "evergreen", normalizedName: "evergreen"),
        ]
        let activeSelected = heavyWrappingTags ? selectedTags : Array(selectedTags.prefix(2))
        let activeAvailable = heavyWrappingTags
            ? (selectedTags + suggestedTags)
            : (activeSelected + Array(suggestedTags.prefix(3)))
        let detail = HighlightDetail(
            highlight: highlight,
            source: source,
            tags: activeSelected
        )
        return (detail, activeAvailable)
    }

    // MARK: - Hosting & Inspection Helpers

    private func makeFirstMouseHostedWindow<Content: View>(
        rootView: Content,
        width: CGFloat
    ) -> (NSWindow, FirstMouseHostingView<Content>) {
        _ = NSApplication.shared
        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: width, height: 10)
        hostingView.layoutSubtreeIfNeeded()
        let height = max(48, ceil(hostingView.fittingSize.height))
        let size = NSSize(width: width, height: height)
        hostingView.frame = NSRect(origin: .zero, size: size)

        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        renderWindow(window)
        return (window, hostingView)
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
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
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

    private func hostedActionProxies(in window: NSWindow) -> [NSView] {
        guard let rootView = window.contentView else { return [] }
        return descendants(of: rootView, matching: NSView.self).filter { view in
            (String(describing: type(of: view)).contains("KeyViewProxy") || view is NSButton)
                && view.bounds.width > 0
                && view.bounds.height > 0
        }
    }

    private func isInsideScrollView(_ view: NSView) -> Bool {
        var cursor = view.superview
        while let current = cursor {
            if current is NSScrollView {
                return true
            }
            cursor = current.superview
        }
        return false
    }

    private func hostedTopRightActionProxy(in window: NSWindow) -> NSView? {
        hostedActionProxies(in: window)
            .filter { !isInsideScrollView($0) }
            .max { lhs, rhs in
                let lhsFrame = lhs.convert(lhs.bounds, to: nil)
                let rhsFrame = rhs.convert(rhs.bounds, to: nil)
                if abs(lhsFrame.maxY - rhsFrame.maxY) > 10 {
                    return lhsFrame.maxY < rhsFrame.maxY
                }
                return lhsFrame.maxX < rhsFrame.maxX
            }
    }

    private func hostedBottomRightActionProxy(in window: NSWindow) -> NSView? {
        hostedActionProxies(in: window)
            .filter { !isInsideScrollView($0) }
            .max { lhs, rhs in
                let lhsFrame = lhs.convert(lhs.bounds, to: nil)
                let rhsFrame = rhs.convert(rhs.bounds, to: nil)
                if abs(lhsFrame.minY - rhsFrame.minY) > 10 {
                    return lhsFrame.minY > rhsFrame.minY
                }
                return lhsFrame.maxX < rhsFrame.maxX
            }
    }

    private func hostedQuoteToggleProxy(in window: NSWindow) -> NSView? {
        guard let contentView = window.contentView else { return nil }
        let topLimit = contentView.bounds.maxY - 56
        let bottomLimit = contentView.bounds.minY + 120
        return hostedActionProxies(in: window)
            .filter { view in
                let frame = view.convert(view.bounds, to: nil)
                return frame.maxY < topLimit
                    && frame.minY > bottomLimit
                    && frame.midX > contentView.bounds.midX
                    && frame.height <= 30
            }
            .max { lhs, rhs in
                lhs.convert(lhs.bounds, to: nil).maxY < rhs.convert(rhs.bounds, to: nil).maxY
            }
    }

    private func clickViewCenter(_ view: NSView, in window: NSWindow) {
        let centerInView = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let pointInWindow = view.convert(centerInView, to: nil)
        clickWindowPoint(pointInWindow, in: window)
    }

    private func clickWindowPoint(_ pointInWindow: NSPoint, in window: NSWindow) {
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

    private func collectSwiftUITextStrings<V: View>(
        for view: @autoclosure () -> V,
        language: ResolvedLanguage
    ) -> Set<String> {
        AppLocalization.withLanguage(language) {
            var result = Set<String>()
            walkSwiftUIValue(view(), depth: 0, into: &result)
            return result
        }
    }

    private func walkSwiftUIValue(_ value: Any, depth: Int, into result: inout Set<String>) {
        guard depth < 120 else { return }

        if value is Text {
            extractStringsInsideText(value, depth: 0, into: &result)
            return
        }

        if value is LibraryViewModel || value is Image || value is Color {
            return
        }

        if let forEach = value as? any FloatingPanelsTestForEachInspectable {
            forEach.inspectPanelElements { elementView in
                walkSwiftUIValue(elementView, depth: depth + 1, into: &result)
            }
            return
        }

        if let view = value as? any View {
            if expandCompositeViewIfNeeded(view, depth: depth, into: &result) {
                return
            }
        }

        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            if child.label == "action"
                || child.label == "onOpen"
                || child.label == "onAnnotate"
                || child.label == "onUndo"
                || child.label == "onTap"
                || child.label == "onHoverChanged"
                || child.label == "onSave"
                || child.label == "onSaveAndOpen"
                || child.label == "onCancel"
                || child.label == "onRemove"
                || child.label == "onPreferredHeightChange" {
                continue
            }
            walkSwiftUIValue(child.value, depth: depth + 1, into: &result)
        }
    }

    private func expandCompositeViewIfNeeded<V: View>(
        _ view: V,
        depth: Int,
        into result: inout Set<String>
    ) -> Bool {
        guard V.Body.self != Never.self else { return false }
        let typeName = String(reflecting: V.self)
        guard typeName.hasPrefix("JustHighlightsUI.") else { return false }
        walkSwiftUIValue(view.body, depth: depth + 1, into: &result)
        return true
    }

    private func extractStringsInsideText(_ value: Any, depth: Int, into result: inout Set<String>) {
        guard depth < 24 else { return }
        if let text = value as? String, !text.isEmpty {
            result.insert(text)
            return
        }
        for child in Mirror(reflecting: value).children {
            extractStringsInsideText(child.value, depth: depth + 1, into: &result)
        }
    }
}

private protocol FloatingPanelsTestForEachInspectable {
    @MainActor func inspectPanelElements(into visitor: (Any) -> Void)
}

extension ForEach: FloatingPanelsTestForEachInspectable {
    @MainActor func inspectPanelElements(into visitor: (Any) -> Void) {
        for element in data {
            visitor(content(element))
        }
    }
}
