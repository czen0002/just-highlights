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

@Suite("Localized Views", .serialized)
@MainActor
struct AppLocalizationViewTests {
    @Test("SettingsView renders localized copy, refreshes KeyboardShortcuts recorders, and toggles restart hint across all languages")
    func settingsViewRendersLocalizedCopyAndConditionalRestartHint() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        let (appState, _, cleanup) = try makeAppState(
            systemPreferredLanguages: ["zh-Hans-CN"],
            launchPreferredLanguages: ["zh-Hans-CN"],
            isAccessibilityTrusted: true,
            canRelaunchApplication: true
        )
        defer { cleanup() }

        let window = makeHostedWindow(
            rootView: LocalizedAppStateHost(appState: appState) {
                SettingsView(appState: appState)
            },
            size: NSSize(width: 600, height: 580)
        )
        defer { window.close() }

        let initialRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(initialRecorderIDs.count == 2)

        // Initial zh-Hans matches launch language -> no restart hint
        let zhHansStrings = collectSwiftUITextStrings(
            for: SettingsView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(zhHansStrings.contains("偏好设置"))
        #expect(zhHansStrings.contains("返回资料库"))
        #expect(zhHansStrings.contains("通用与外观"))
        #expect(zhHansStrings.contains("界面语言"))
        #expect(zhHansStrings.contains("在 Finder 中显示"))
        #expect(!zhHansStrings.contains("Reveal in Finder"))
        #expect(!zhHansStrings.contains("重新启动"))
        #expect(!zhHansStrings.contains("Restart"))

        // Switch to English -> live host update recreates recorders + restart hint & Restart button appear
        appState.settings.languagePreference = .en
        renderWindow(window)
        let enRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(enRecorderIDs.count == 2)
        #expect(enRecorderIDs != initialRecorderIDs)

        let enStrings = collectSwiftUITextStrings(
            for: SettingsView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(enStrings.contains("Settings"))
        #expect(enStrings.contains("Back to Library"))
        #expect(enStrings.contains("General & Appearance"))
        #expect(enStrings.contains("Language"))
        #expect(enStrings.contains("Reveal in Finder"))
        #expect(enStrings.contains("Restart"))
        #expect(enStrings.contains(L10n.Settings.restartHint(language: .en)))
        #expect(!enStrings.contains("在 Finder 中显示"))
        #expect(!enStrings.contains("通用与外观"))

        // Switch to Traditional Chinese -> live host update + zh-Hant restart hint & button
        appState.settings.languagePreference = .zhHant
        renderWindow(window)
        let zhHantRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(zhHantRecorderIDs.count == 2)
        #expect(zhHantRecorderIDs != enRecorderIDs)

        let zhHantStrings = collectSwiftUITextStrings(
            for: SettingsView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(zhHantStrings.contains("偏好設定"))
        #expect(zhHantStrings.contains("返回資料庫"))
        #expect(zhHantStrings.contains("一般與外觀"))
        #expect(zhHantStrings.contains("介面語言"))
        #expect(zhHantStrings.contains("在 Finder 中顯示"))
        #expect(zhHantStrings.contains("重新啟動"))
        #expect(!zhHantStrings.contains("在 Finder 中显示"))
        #expect(!zhHantStrings.contains("Reveal in Finder"))

        // Switch back to launch language (zh-Hans) -> restart button disappears
        appState.settings.languagePreference = .zhHans
        renderWindow(window)
        let restoredStrings = collectSwiftUITextStrings(
            for: SettingsView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(appState.needsRestartForSystemChrome == false)
        #expect(restoredStrings.contains("在 Finder 中显示"))
        #expect(!restoredStrings.contains("重新启动"))
        #expect(!restoredStrings.contains("重新啟動"))
        #expect(!restoredStrings.contains("Restart"))
    }

    @Test("OnboardingView renders top-right language switcher and updates live across all languages")
    func onboardingViewRendersTopRightLanguageSwitcherAndUpdatesLive() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        let (appState, _, cleanup) = try makeAppState(
            systemPreferredLanguages: ["zh-Hans-CN"],
            launchPreferredLanguages: ["zh-Hans-CN"],
            isAccessibilityTrusted: false,
            canRelaunchApplication: false
        )
        defer { cleanup() }

        let window = makeHostedWindow(
            rootView: LocalizedAppStateHost(appState: appState) {
                OnboardingView(appState: appState)
            },
            size: NSSize(width: 576, height: 520)
        )
        defer { window.close() }

        // Initial zh-Hans (system preference) on Step 1
        let zhHansStrings = collectSwiftUITextStrings(
            for: OnboardingView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(zhHansStrings.contains("欢迎使用 JustHighlights"))
        #expect(zhHansStrings.contains("下一步"))
        #expect(zhHansStrings.contains("前往系统设置"))
        #expect(zhHansStrings.contains("跟随系统"))
        #expect(!zhHansStrings.contains("Next"))
        #expect(!zhHansStrings.contains("Open System Settings"))

        // Advance hosted OnboardingView to Step 2 so we can verify real hosted NSTextView & RecorderCocoa live updates
        let nextButtonProxy = try #require(
            hostedBottomRightActionProxy(in: window),
            "Expected Next button proxy in hosted OnboardingView footer"
        )
        clickViewCenter(nextButtonProxy, in: window)
        renderWindow(window)

        let zhHansSampleText = try #require(
            hostedSampleTextView(in: window)?.string,
            "Expected SelectableSampleTextView NSTextView in hosted OnboardingView Step 2"
        )
        #expect(zhHansSampleText == L10n.Onboarding.samplePassage(language: .zhHans))
        let zhHansRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(zhHansRecorderIDs.count == 2)

        // Switch to English -> hosted sample passage NSTextView, recorders, and Step 1 copy update live
        appState.settings.languagePreference = .en
        renderWindow(window)
        let enSampleText = try #require(hostedSampleTextView(in: window)?.string)
        #expect(enSampleText == L10n.Onboarding.samplePassage(language: .en))
        let enRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(enRecorderIDs.count == 2)
        #expect(enRecorderIDs != zhHansRecorderIDs)

        let enStrings = collectSwiftUITextStrings(
            for: OnboardingView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(enStrings.contains("Welcome to JustHighlights"))
        #expect(enStrings.contains("Next"))
        #expect(enStrings.contains("Open System Settings"))
        #expect(enStrings.contains("English"))
        #expect(!enStrings.contains("下一步"))
        #expect(!enStrings.contains("前往系统设置"))

        // Switch to Traditional Chinese -> hosted sample passage NSTextView, recorders, and copy update live
        appState.settings.languagePreference = .zhHant
        renderWindow(window)
        let zhHantSampleText = try #require(hostedSampleTextView(in: window)?.string)
        #expect(zhHantSampleText == L10n.Onboarding.samplePassage(language: .zhHant))
        let zhHantRecorderIDs = hostedRecorderIdentifiers(in: window)
        #expect(zhHantRecorderIDs.count == 2)
        #expect(zhHantRecorderIDs != enRecorderIDs)

        let zhHantStrings = collectSwiftUITextStrings(
            for: OnboardingView(appState: appState),
            language: appState.resolvedLanguage
        )
        #expect(zhHantStrings.contains("歡迎使用 JustHighlights"))
        #expect(zhHantStrings.contains("開啟系統設定"))
        #expect(zhHantStrings.contains("繁體中文"))
        #expect(!zhHantStrings.contains("Next"))
        #expect(!zhHantStrings.contains("前往系统设置"))
    }

    @Test("HighlightInspectorView renders consistent buttons per language, toolbarExportHelpText localizes, and flush notification saves pending edits")
    func inspectorViewRendersConsistentButtonsPerLanguageAndFlushesOnNotification() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-view-l10n-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("Paper.pdf", isDirectory: false)
        try Data("%PDF-1.4\n".utf8).write(to: pdfURL)

        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let pdfSource = CapturedSource(
            kind: .pdf,
            title: "Paper.pdf",
            url: nil,
            filePath: pdfURL.path,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:\(pdfURL.path)"
        )
        let pdfHighlight = try repo.saveCaptured(
            CapturedPayload(quote: "Localized inspector test quote", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [pdfHighlight.id]

        let languageHolder = TestLanguageHolder(language: .zhHans)

        let window = makeHostedWindow(
            rootView: LocalizedLanguageHolderHost(holder: languageHolder) {
                HighlightInspectorView(vm: vm)
            },
            size: NSSize(width: 360, height: 960)
        )
        defer { window.close() }

        // zh-Hans
        let zhHansStrings = collectSwiftUITextStrings(
            for: HighlightInspectorView(vm: vm),
            language: languageHolder.language
        )
        #expect(zhHansStrings.contains("复制正文"))
        #expect(zhHansStrings.contains("前往来源"))
        #expect(zhHansStrings.contains("打开文件"))
        #expect(zhHansStrings.contains("捕获摘录"))
        #expect(zhHansStrings.contains("自动保存"))
        #expect(!zhHansStrings.contains("Copy Text"))
        #expect(!zhHansStrings.contains("Go to Source"))
        #expect(!zhHansStrings.contains("Reveal in Finder"))
        #expect(!zhHansStrings.contains("Open File"))

        // zh-Hant
        languageHolder.language = .zhHant
        renderWindow(window)
        let zhHantStrings = collectSwiftUITextStrings(
            for: HighlightInspectorView(vm: vm),
            language: languageHolder.language
        )
        #expect(zhHantStrings.contains("複製內文"))
        #expect(zhHantStrings.contains("前往來源"))
        #expect(zhHantStrings.contains("開啟檔案"))
        #expect(zhHantStrings.contains("擷取摘錄"))
        #expect(zhHantStrings.contains("自動儲存"))
        #expect(!zhHantStrings.contains("复制正文"))
        #expect(!zhHantStrings.contains("Copy Text"))
        #expect(!zhHantStrings.contains("Go to Source"))

        // en
        languageHolder.language = .en
        renderWindow(window)
        let enStrings = collectSwiftUITextStrings(
            for: HighlightInspectorView(vm: vm),
            language: languageHolder.language
        )
        #expect(enStrings.contains("Copy Text"))
        #expect(enStrings.contains("Go to Source"))
        #expect(enStrings.contains("Open File"))
        #expect(enStrings.contains("Captured Passage"))
        #expect(enStrings.contains("Auto-saved"))
        #expect(!enStrings.contains("打开文件"))
        #expect(!enStrings.contains("前往来源"))
        #expect(!enStrings.contains("复制正文"))

        // MainWindowContentView.toolbarExportHelpText(for:language:) across all 3 languages
        let summary = try #require(vm.sources.first)
        for lang in [ResolvedLanguage.zhHans, .zhHant, .en] {
            #expect(
                MainWindowContentView.toolbarExportHelpText(for: .single(summary), language: lang)
                    == L10n.MainWindow.exportHelpSingle(language: lang)
            )
            #expect(
                MainWindowContentView.toolbarExportHelpText(for: .multiple([summary]), language: lang)
                    == L10n.MainWindow.exportHelpMultiple(language: lang)
            )
            #expect(
                MainWindowContentView.toolbarExportHelpText(for: .all, language: lang)
                    == L10n.MainWindow.exportHelpAll(language: lang)
            )
        }

        // Flush pending debounced edit on .justHighlightsFlushPendingEdits notification
        let rootView = try #require(window.contentView)
        let textViews = descendants(of: rootView, matching: NSTextView.self)
        let noteTextView = try #require(
            textViews.first(where: { $0.isEditable && $0.string.isEmpty }),
            "Expected to find empty editable note NSTextView in hosted HighlightInspectorView"
        )
        noteTextView.string = "Pending note before restart"
        noteTextView.didChangeText()
        pumpMainRunLoop(duration: 0.05)

        // Still within 350ms debounce window -> not persisted yet
        let beforeFlush = try repo.fetchHighlight(id: pdfHighlight.id)
        #expect(beforeFlush?.highlight.note == "")

        // Post flush notification -> immediately persisted
        NotificationCenter.default.post(name: .justHighlightsFlushPendingEdits, object: nil)
        pumpMainRunLoop(duration: 0.05)

        let afterFlush = try repo.fetchHighlight(id: pdfHighlight.id)
        #expect(afterFlush?.highlight.note == "Pending note before restart")
    }

    // MARK: - Helpers

    private func makeAppState(
        systemPreferredLanguages: [String],
        launchPreferredLanguages: [String],
        isAccessibilityTrusted: Bool,
        relaunchHandler: (@MainActor () -> Void)? = nil,
        canRelaunchApplication: Bool? = nil
    ) throws -> (AppState, SQLiteHighlightRepository, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let suiteName = "justhighlights.tests.viewl10n.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { systemPreferredLanguages },
            launchPreferredLanguages: launchPreferredLanguages
        )
        let stubAX = ViewL10nStubAccessibilityClient(trusted: isAccessibilityTrusted)
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: ViewL10nStubFrontmostAppProvider(),
            textExtractor: ViewL10nStubTextExtractor(),
            sourceResolver: ViewL10nStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/view-l10n-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: ViewL10nStubHotkeyService(),
            relaunchHandler: relaunchHandler,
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

    private func hostedRecorderIdentifiers(in window: NSWindow) -> Set<ObjectIdentifier> {
        guard let rootView = window.contentView else { return [] }
        let recorders = descendants(of: rootView, matching: NSView.self).filter { view in
            String(describing: type(of: view)).contains("RecorderCocoa")
        }
        return Set(recorders.map { ObjectIdentifier($0) })
    }

    private func hostedSampleTextView(in window: NSWindow) -> NSTextView? {
        guard let rootView = window.contentView else { return nil }
        return descendants(of: rootView, matching: NSTextView.self)
            .first(where: { !$0.isEditable && $0.isSelectable })
    }

    private func hostedBottomRightActionProxy(in window: NSWindow) -> NSView? {
        guard let rootView = window.contentView else { return nil }
        return descendants(of: rootView, matching: NSView.self)
            .filter { view in
                String(describing: type(of: view)).contains("KeyViewProxy")
                    && view.bounds.width > 0
                    && view.bounds.height > 0
            }
            .max { lhs, rhs in
                let lhsFrame = lhs.convert(lhs.bounds, to: nil)
                let rhsFrame = rhs.convert(rhs.bounds, to: nil)
                // In NSWindow coordinates (origin bottom-left), footer is lowest minY and rightmost maxX.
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

    private func collectSwiftUITextStrings<V: View>(
        for view: @autoclosure () -> V,
        language: ResolvedLanguage
    ) -> Set<String> {
        AppLocalization.withLanguage(language) {
            var result = Set<String>()
            walkSwiftUIValue(view().body, depth: 0, into: &result)
            return result
        }
    }

    private func walkSwiftUIValue(_ value: Any, depth: Int, into result: inout Set<String>) {
        guard depth < 120 else { return }

        if value is Text {
            extractStringsInsideText(value, depth: 0, into: &result)
            return
        }

        if let header = value as? SageSectionHeader {
            walkSwiftUIValue(header.body, depth: depth + 1, into: &result)
            return
        }

        if value is AppState || value is AppSettings || value is LibraryViewModel || value is Image {
            return
        }

        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            if child.label == "action" || child.label == "onDismiss" || child.label == "onSave" {
                continue
            }
            walkSwiftUIValue(child.value, depth: depth + 1, into: &result)
        }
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

@MainActor
private struct LocalizedAppStateHost<Content: View>: View {
    @ObservedObject var appState: AppState
    let content: () -> Content

    var body: some View {
        content()
            .environment(\.appLanguage, appState.resolvedLanguage)
    }
}

@MainActor
private final class TestLanguageHolder: ObservableObject {
    @Published var language: ResolvedLanguage

    init(language: ResolvedLanguage) {
        self.language = language
    }
}

@MainActor
private struct LocalizedLanguageHolderHost<Content: View>: View {
    @ObservedObject var holder: TestLanguageHolder
    let content: () -> Content

    var body: some View {
        content()
            .environment(\.appLanguage, holder.language)
    }
}

private struct ViewL10nStubAccessibilityClient: AccessibilityClient, Sendable {
    let trusted: Bool
    func isTrusted() -> Bool { trusted }
    func requestTrustPrompt() -> Bool { trusted }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct ViewL10nStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct ViewL10nStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct ViewL10nStubSourceResolver: SourceResolving, Sendable {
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

private struct ViewL10nStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
