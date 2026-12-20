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

        #expect(ToastPanelController.sourceIconName(for: .web) == "globe")
        #expect(ToastPanelController.sourceIconName(for: .pdf) == "doc.richtext")
        #expect(ToastPanelController.sourceIconName(for: .app) == "app.dashed")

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
        #expect(QuickNotePanelController.sourceIconName(for: .web) == "globe")
        #expect(QuickNotePanelController.sourceIconName(for: .pdf) == "doc.richtext")
        #expect(QuickNotePanelController.sourceIconName(for: .app) == "app.dashed")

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
        let draft = QuickNoteDraft(detail: detail, availableTags: [workflowTag, typographyTag])

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let collapsedView = QuickNoteContentView(
                draft: draft,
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

            let expandedView = QuickNoteContentView(
                draft: draft,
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
        let draft = QuickNoteDraft(
            payload: payload,
            initialSourceTitle: "Quiet Margins.pdf",
            availableTags: [
                CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography")
            ]
        )

        let collapsedController = NSHostingController(
            rootView: QuickNoteContentView(
                draft: draft,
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
                draft: draft,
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
                || child.label == "onLayoutNeedsUpdate" {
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
