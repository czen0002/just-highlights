import AppKit
import AppLocalization
import CaptureCoordinator
import CaptureEngine
import CoreModel
import Foundation
import KeyboardShortcuts
import Storage
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("MenuBar, Onboarding & Settings Sage Archive Redesign", .serialized)
@MainActor
struct SecondaryViewsRedesignTests {
    // MARK: - MenuBarView

    @Test("MenuBarView renders 360pt Sage Archive popover with brand casing, Ready badge, Open Library, and ⌘Q across all languages")
    func menuBarViewRendersSageArchiveLayoutAcrossLanguages() throws {
        let (trustedState, repo, cleanupTrusted) = try makeAppState(
            isAccessibilityTrusted: true
        )
        defer { cleanupTrusted() }

        let source = CapturedSource(
            kind: .web,
            title: "Tools for Thought & Quiet Margins",
            url: "https://example.com/tools",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/tools"
        )
        _ = try repo.saveCaptured(
            CapturedPayload(
                quote: "Good tools disappear into the rhythm of thought.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "",
            tagNames: []
        )
        trustedState.refreshLibraryState()

        let (untrustedState, _, cleanupUntrusted) = try makeAppState(
            isAccessibilityTrusted: false
        )
        defer { cleanupUntrusted() }

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let menuBarView = MenuBarView(appState: trustedState)
            let window = makeHostedWindow(
                rootView: menuBarView.environment(\.appLanguage, lang),
                size: NSSize(width: 400, height: 480)
            )
            defer { window.close() }

            let fittingWidth = window.contentView?.fittingSize.width ?? 0
            #expect(
                abs(fittingWidth - 360) <= 2,
                "Expected MenuBarView width to be 360pt, got \(fittingWidth)pt in \(lang.rawValue)"
            )

            let rendered = collectSwiftUITextStrings(for: menuBarView, language: lang)
            #expect(rendered.contains("JustHighlights"))
            #expect(!rendered.contains("just-highlights"))
            #expect(rendered.contains(L10n.MenuBar.accessibilityGranted(language: lang)))
            #expect(rendered.contains(L10n.MenuBar.recentHighlightsTitle(language: lang)))
            #expect(rendered.contains(L10n.MenuBar.clickToCopyHint(language: lang)))
            #expect(rendered.contains("Good tools disappear into the rhythm of thought."))
            #expect(rendered.contains("Tools for Thought & Quiet Margins"))
            #expect(rendered.contains(L10n.MenuBar.openMainWindow(language: lang)))
            #expect(rendered.contains(L10n.MenuBar.settings(language: lang)))
            #expect(rendered.contains(L10n.MenuBar.quit(language: lang)))
            #expect(rendered.contains("⌘0"))
            #expect(rendered.contains("⌘,"))
            #expect(rendered.contains("⌘Q"))

            let untrustedRendered = collectSwiftUITextStrings(
                for: MenuBarView(appState: untrustedState),
                language: lang
            )
            #expect(untrustedRendered.contains(L10n.MenuBar.accessibilityNotGranted(language: lang)))
            #expect(untrustedRendered.contains(L10n.MenuBar.recentHighlightsEmpty(language: lang)))
        }
    }

    // MARK: - OnboardingView & AppState.presentOnboarding()

    @Test("OnboardingView uses 576×520 layout, renders localized steps, and styles SelectableSampleTextView with Newsreader")
    func onboardingViewUses576x520AndNewsreaderSamplePassage() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        let (appState, _, cleanup) = try makeAppState(
            isAccessibilityTrusted: false
        )
        defer { cleanup() }

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let onboarding = OnboardingView(appState: appState)
            let hostingController = NSHostingController(
                rootView: onboarding.environment(\.appLanguage, lang)
            )
            let fittingSize = hostingController.view.fittingSize
            #expect(
                abs(fittingSize.width - 576) <= 2,
                "Expected OnboardingView width 576pt, got \(fittingSize.width)pt"
            )
            #expect(
                abs(fittingSize.height - 520) <= 2,
                "Expected OnboardingView height 520pt, got \(fittingSize.height)pt"
            )

            let step1Strings = collectSwiftUITextStrings(for: onboarding, language: lang)
            #expect(step1Strings.contains(L10n.Onboarding.windowTitle(language: lang)))
            #expect(step1Strings.contains(L10n.Onboarding.subtitle(language: lang)))
            #expect(step1Strings.contains(OnboardingView.stepBadgeTitle(for: .accessibility, language: lang)))
            #expect(step1Strings.contains(OnboardingView.stepBadgeTitle(for: .shortcutsAndPractice, language: lang)))
            #expect(!OnboardingView.stepBadgeTitle(for: .accessibility, language: lang).hasPrefix("1. "))
            #expect(!OnboardingView.stepBadgeTitle(for: .shortcutsAndPractice, language: lang).hasPrefix("2. "))
            #expect(step1Strings.contains(L10n.Onboarding.accessibilityTitle(language: lang)))
            #expect(step1Strings.contains(L10n.Onboarding.accessibilityNotGrantedTitle(language: lang)))
            #expect(step1Strings.contains(L10n.Onboarding.openSystemSettingsButton(language: lang)))
            #expect(step1Strings.contains(L10n.Onboarding.automationTip(language: lang)))
            #expect(step1Strings.contains(L10n.Onboarding.nextButton(language: lang)))
            #expect(!step1Strings.contains("just-highlights"))
        }

        // Hosted Step 1 -> Step 2 transition across ALL 3 languages:
        // verify Newsreader font, adaptive onSurface color, unclipped header/footer/sample bounds, and Finish action.
        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let (langState, _, cleanupLang) = try makeAppState(isAccessibilityTrusted: false)
            defer { cleanupLang() }

            switch lang {
            case .en:
                langState.settings.languagePreference = .en
            case .zhHans:
                langState.settings.languagePreference = .zhHans
            case .zhHant:
                langState.settings.languagePreference = .zhHant
            }

            var didDismiss = false
            let window = makeHostedWindow(
                rootView: OnboardingView(appState: langState, onDismiss: {
                    didDismiss = true
                })
                .environment(\.appLanguage, lang),
                size: NSSize(width: 576, height: 520)
            )
            defer { window.close() }

            let nextButtonProxy = try #require(
                hostedBottomRightActionProxy(in: window),
                "Expected Next button in hosted OnboardingView footer (\(lang.rawValue))"
            )
            clickViewCenter(nextButtonProxy, in: window)
            renderWindow(window, duration: 0.12)

            let sampleTextView = try #require(
                hostedSampleTextView(in: window),
                "Expected SelectableSampleTextView NSTextView in OnboardingView Step 2 (\(lang.rawValue))"
            )
            #expect(sampleTextView.string == L10n.Onboarding.samplePassage(language: lang))

            let fontName = sampleTextView.font?.fontName ?? ""
            #expect(
                fontName.localizedCaseInsensitiveContains("Newsreader"),
                "Expected SelectableSampleTextView font to use bundled Newsreader, got '\(fontName)' (\(lang.rawValue))"
            )
            #expect(sampleTextView.textColor == SageNSColors.onSurface)
            #expect(hostedRecorderCount(in: window) == 2)

            let contentView = try #require(window.contentView)
            let contentBounds = contentView.bounds

            // 1. Header language switcher control stays strictly inside 576×520 bounds
            let headerControl = try #require(
                descendants(of: contentView, matching: NSPopUpButton.self).first(where: {
                    $0.bounds.width > 0 && $0.bounds.height > 0
                }),
                "Expected header language NSPopUpButton in OnboardingView Step 2 (\(lang.rawValue))"
            )
            let headerControlFrame = headerControl.convert(headerControl.bounds, to: nil)
            #expect(
                contentBounds.contains(headerControlFrame),
                "Step 2 header control clipped in \(lang.rawValue): \(headerControlFrame) vs \(contentBounds)"
            )

            // 2. Step 2 footer has two distinct visible bottom-row buttons (Back on left, Finish on right),
            //    both strictly inside contentBounds.
            let footerCandidateProxies = hostedActionProxies(in: window).filter { view in
                String(describing: type(of: view)).contains("KeyViewProxy")
                    && view.convert(view.bounds, to: nil).maxY < contentBounds.midY
            }
            let lowestMinY = try #require(
                footerCandidateProxies.map { $0.convert($0.bounds, to: nil).minY }.min(),
                "Expected footer action proxies in Step 2 (\(lang.rawValue))"
            )
            let bottomRowProxies = footerCandidateProxies
                .filter { abs($0.convert($0.bounds, to: nil).minY - lowestMinY) <= 10 }
                .sorted { lhs, rhs in
                    lhs.convert(lhs.bounds, to: nil).minX < rhs.convert(rhs.bounds, to: nil).minX
                }
            #expect(
                bottomRowProxies.count == 2,
                "Expected exactly 2 buttons (Back & Finish) on Step 2 footer row in \(lang.rawValue), found \(bottomRowProxies.count): \(bottomRowProxies.map { $0.convert($0.bounds, to: nil) })"
            )
            let backProxy = try #require(bottomRowProxies.first)
            let finishProxy = try #require(bottomRowProxies.last)
            let backFrame = backProxy.convert(backProxy.bounds, to: nil)
            let finishFrame = finishProxy.convert(finishProxy.bounds, to: nil)

            #expect(
                abs(backFrame.minY - finishFrame.minY) <= 4,
                "Expected Back and Finish on the same footer row in \(lang.rawValue): back=\(backFrame), finish=\(finishFrame)"
            )
            #expect(
                finishFrame.minX > backFrame.maxX + 100,
                "Expected distinct Back (left) and Finish (right) buttons in \(lang.rawValue): back=\(backFrame), finish=\(finishFrame)"
            )
            #expect(
                contentBounds.contains(backFrame),
                "Step 2 Back button clipped in \(lang.rawValue): \(backFrame) vs \(contentBounds)"
            )
            #expect(
                contentBounds.contains(finishFrame),
                "Step 2 Finish button clipped in \(lang.rawValue): \(finishFrame) vs \(contentBounds)"
            )

            // 3. Sample passage enclosingScrollView sits strictly inside contentBounds,
            //    cleanly above footer buttons and below header control.
            let sampleScrollView = try #require(
                sampleTextView.enclosingScrollView,
                "Expected enclosing NSScrollView for SelectableSampleTextView (\(lang.rawValue))"
            )
            let sampleScrollFrame = sampleScrollView.convert(sampleScrollView.bounds, to: nil)
            #expect(
                contentBounds.contains(sampleScrollFrame),
                "Step 2 sample scroll view clipped in \(lang.rawValue): \(sampleScrollFrame) vs \(contentBounds)"
            )
            #expect(
                sampleScrollFrame.minY >= finishFrame.maxY + 12,
                "Step 2 sample scroll view too close to or overlapping footer in \(lang.rawValue): sample=\(sampleScrollFrame), finish=\(finishFrame)"
            )
            #expect(
                sampleScrollFrame.maxY <= headerControlFrame.minY,
                "Step 2 sample scroll view overlaps header in \(lang.rawValue): sample=\(sampleScrollFrame), header=\(headerControlFrame)"
            )

            // If an outer ScrollView wraps the middle step content, verify Step 2 fits without needing to scroll.
            for scrollView in descendants(of: contentView, matching: NSScrollView.self)
                where scrollView !== sampleScrollView {
                if let documentView = scrollView.documentView {
                    #expect(
                        documentView.bounds.height <= scrollView.contentView.bounds.height + 1,
                        "Step 2 middle content overflows outer ScrollView in \(lang.rawValue): docHeight=\(documentView.bounds.height) vs viewportHeight=\(scrollView.contentView.bounds.height)"
                    )
                }
            }

            // 4. Clicking Step 2 Finish completes onboarding and invokes onDismiss
            #expect(langState.settings.hasCompletedOnboarding == false)
            #expect(didDismiss == false)
            clickViewCenter(finishProxy, in: window)
            renderWindow(window)
            #expect(
                langState.settings.hasCompletedOnboarding == true,
                "Expected clicking Step 2 Finish to set hasCompletedOnboarding = true (\(lang.rawValue))"
            )
            #expect(
                didDismiss == true,
                "Expected clicking Step 2 Finish to invoke onDismiss (\(lang.rawValue))"
            )
        }
    }

    @Test("AppState.presentOnboarding creates a 576×520 window with SageNSColors.surface background")
    func presentOnboardingConfigures576x520SageSurfaceWindow() throws {
        _ = NSApplication.shared
        let (appState, _, cleanup) = try makeAppState(isAccessibilityTrusted: false)
        defer {
            appState.dismissOnboardingWindow()
            cleanup()
        }

        appState.presentOnboarding()

        let expectedTitle = L10n.Onboarding.windowTitle(language: appState.resolvedLanguage)
        let onboardingWindow = try #require(
            NSApp.windows.first(where: { $0.title == expectedTitle && $0.isVisible }),
            "Expected visible onboarding NSWindow titled '\(expectedTitle)'"
        )
        defer { onboardingWindow.orderOut(nil) }

        let contentSize = onboardingWindow.contentRect(forFrameRect: onboardingWindow.frame).size
        #expect(
            abs(contentSize.width - 576) <= 2,
            "Expected onboarding NSWindow content width 576pt, got \(contentSize.width)pt"
        )
        #expect(
            abs(contentSize.height - 520) <= 2,
            "Expected onboarding NSWindow content height 520pt, got \(contentSize.height)pt"
        )
        #expect(onboardingWindow.backgroundColor == SageNSColors.surface)
    }

    // MARK: - SettingsView

    @Test("SettingsView renders 600×580 Stitch header, 4 grouped sections, descriptions, storage path label, and Back to Library action across all languages")
    func settingsViewRendersStitchHeaderSectionsAndBackToLibraryAction() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        let (appState, _, cleanup) = try makeAppState(
            isAccessibilityTrusted: true,
            canRelaunchApplication: true
        )
        defer { cleanup() }

        let (untrustedAppState, _, cleanupUntrusted) = try makeAppState(
            isAccessibilityTrusted: false,
            canRelaunchApplication: false
        )
        defer { cleanupUntrusted() }

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let settingsView = SettingsView(appState: appState)
            let hostingController = NSHostingController(
                rootView: settingsView.environment(\.appLanguage, lang)
            )
            let fittingSize = hostingController.view.fittingSize
            #expect(
                abs(fittingSize.width - 600) <= 2,
                "Expected SettingsView width 600pt, got \(fittingSize.width)pt"
            )
            #expect(
                abs(fittingSize.height - 580) <= 2,
                "Expected SettingsView height 580pt, got \(fittingSize.height)pt"
            )

            let rendered = collectSwiftUITextStrings(for: settingsView, language: lang)
            // Custom Stitch header
            #expect(rendered.contains(L10n.Settings.headerTitle(language: lang)))
            #expect(rendered.contains(L10n.Settings.headerSubtitle(language: lang)))
            #expect(rendered.contains(L10n.Settings.backToLibrary(language: lang)))
            #expect(!rendered.contains("just-highlights"))

            // 4 grouped sections
            #expect(rendered.contains(L10n.Settings.globalShortcutsSection(language: lang)))
            #expect(rendered.contains(L10n.Settings.generalAndAppearanceSection(language: lang)))
            #expect(rendered.contains(L10n.Settings.accessibilitySection(language: lang)))
            #expect(rendered.contains(L10n.Settings.localStorageSection(language: lang)))

            // Toggle descriptions, setup guide prompt, and storage path label
            #expect(rendered.contains(L10n.Settings.cleanPDFLineBreaksDescription(language: lang)))
            #expect(rendered.contains(L10n.Settings.showDockIconDescription(language: lang)))
            #expect(rendered.contains(L10n.Settings.setupGuidePrompt(language: lang)))
            #expect(rendered.contains(L10n.Settings.openSetupGuideButton(language: lang)))
            #expect(rendered.contains(L10n.Settings.storagePathLabel(language: lang)))
            #expect(rendered.contains(L10n.Settings.revealInFinder(language: lang)))
            #expect(rendered.contains(appState.databaseURL.path(percentEncoded: false)))
            #expect(rendered.contains(L10n.Settings.accessibilityGranted(language: lang)))

            let untrustedRendered = collectSwiftUITextStrings(
                for: SettingsView(appState: untrustedAppState),
                language: lang
            )
            #expect(untrustedRendered.contains(L10n.Settings.accessibilityNotGranted(language: lang)))
            #expect(untrustedRendered.contains(L10n.Settings.accessibilityNotGrantedDescription(language: lang)))
        }

        // Hosted interaction: clicking Back to Library invokes appState.onOpenMainWindow
        var openLibraryCalls = 0
        appState.onOpenMainWindow = {
            openLibraryCalls += 1
        }

        let window = makeHostedWindow(
            rootView: SettingsView(appState: appState)
                .environment(\.appLanguage, .en),
            size: NSSize(width: 600, height: 580)
        )
        defer { window.close() }

        #expect(hostedRecorderCount(in: window) == 2)

        let backToLibraryProxy = try #require(
            hostedTopRightActionProxy(in: window),
            "Expected Back to Library button in SettingsView header"
        )
        clickViewCenter(backToLibraryProxy, in: window)
        renderWindow(window)
        #expect(openLibraryCalls == 1)
    }

    // MARK: - Helpers

    private func makeAppState(
        isAccessibilityTrusted: Bool,
        canRelaunchApplication: Bool = false
    ) throws -> (AppState, SQLiteHighlightRepository, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let suiteName = "justhighlights.tests.secondaryviews.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["en-US"] },
            launchPreferredLanguages: ["en-US"]
        )
        let stubAX = SecondaryViewsStubAccessibilityClient(trusted: isAccessibilityTrusted)
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: SecondaryViewsStubFrontmostAppProvider(),
            textExtractor: SecondaryViewsStubTextExtractor(),
            sourceResolver: SecondaryViewsStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/secondary-views-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: SecondaryViewsStubHotkeyService(),
            canRelaunchApplication: canRelaunchApplication
        )
        return (appState, repo, { defaults.removePersistentDomain(forName: suiteName) })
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

    private func renderWindow(_ window: NSWindow, duration: TimeInterval = 0.06) {
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.recalculateKeyViewLoop()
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

    private func hostedRecorderCount(in window: NSWindow) -> Int {
        guard let rootView = window.contentView else { return 0 }
        return descendants(of: rootView, matching: NSView.self).filter { view in
            String(describing: type(of: view)).contains("RecorderCocoa")
        }.count
    }

    private func hostedSampleTextView(in window: NSWindow) -> NSTextView? {
        guard let rootView = window.contentView else { return nil }
        return descendants(of: rootView, matching: NSTextView.self)
            .first(where: { !$0.isEditable && $0.isSelectable })
    }

    private func hostedActionProxies(in window: NSWindow) -> [NSView] {
        guard let rootView = window.contentView else { return [] }
        return descendants(of: rootView, matching: NSView.self).filter { view in
            (String(describing: type(of: view)).contains("KeyViewProxy") || view is NSButton)
                && view.bounds.width > 0
                && view.bounds.height > 0
        }
    }

    private func hostedBottomRightActionProxy(in window: NSWindow) -> NSView? {
        hostedActionProxies(in: window).max { lhs, rhs in
            let lhsFrame = lhs.convert(lhs.bounds, to: nil)
            let rhsFrame = rhs.convert(rhs.bounds, to: nil)
            if abs(lhsFrame.minY - rhsFrame.minY) > 10 {
                return lhsFrame.minY > rhsFrame.minY
            }
            return lhsFrame.maxX < rhsFrame.maxX
        }
    }

    private func hostedTopRightActionProxy(in window: NSWindow) -> NSView? {
        hostedActionProxies(in: window).max { lhs, rhs in
            let lhsFrame = lhs.convert(lhs.bounds, to: nil)
            let rhsFrame = rhs.convert(rhs.bounds, to: nil)
            if abs(lhsFrame.maxY - rhsFrame.maxY) > 10 {
                return lhsFrame.maxY < rhsFrame.maxY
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

        if value is AppState || value is AppSettings || value is LibraryViewModel || value is Image || value is Color {
            return
        }

        if let forEach = value as? any SecondaryViewsForEachInspectable {
            forEach.inspectSecondaryElements { elementView in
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
            if child.label == "action" || child.label == "onDismiss" || child.label == "onSave" {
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

private protocol SecondaryViewsForEachInspectable {
    @MainActor func inspectSecondaryElements(into visitor: (Any) -> Void)
}

extension ForEach: SecondaryViewsForEachInspectable {
    @MainActor func inspectSecondaryElements(into visitor: (Any) -> Void) {
        for element in data {
            visitor(content(element))
        }
    }
}

private struct SecondaryViewsStubAccessibilityClient: AccessibilityClient, Sendable {
    let trusted: Bool
    func isTrusted() -> Bool { trusted }
    func requestTrustPrompt() -> Bool { trusted }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct SecondaryViewsStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct SecondaryViewsStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct SecondaryViewsStubSourceResolver: SourceResolving, Sendable {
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

private struct SecondaryViewsStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
