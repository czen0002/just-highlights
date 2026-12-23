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

@Suite("AppState & ViewModel Localization Integration", .serialized)
@MainActor
struct AppLocalizationIntegrationTests {
    @Test("AppState syncs activeLanguage, KeyboardShortcuts, and restart flag on language preference changes")
    func appStateSyncsActiveLanguageAndKeyboardShortcutsOnPreferenceChange() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        let (appState, _, cleanup) = try makeAppState(
            systemPreferredLanguages: ["zh-Hans-CN"]
        )
        defer { cleanup() }

        #expect(appState.resolvedLanguage == .zhHans)
        #expect(AppLocalization.activeLanguage == .zhHans)
        #expect(KeyboardShortcuts.localizationLanguageCode == "zh-Hans")
        #expect(appState.needsRestartForSystemChrome == false)

        appState.settings.languagePreference = .en
        #expect(appState.resolvedLanguage == .en)
        #expect(AppLocalization.activeLanguage == .en)
        #expect(KeyboardShortcuts.localizationLanguageCode == "en")
        #expect(appState.needsRestartForSystemChrome == true)

        appState.settings.languagePreference = .zhHant
        #expect(appState.resolvedLanguage == .zhHant)
        #expect(AppLocalization.activeLanguage == .zhHant)
        #expect(KeyboardShortcuts.localizationLanguageCode == "zh-TW")
        #expect(appState.needsRestartForSystemChrome == true)

        appState.settings.languagePreference = .system
        #expect(appState.resolvedLanguage == .zhHans)
        #expect(AppLocalization.activeLanguage == .zhHans)
        #expect(KeyboardShortcuts.localizationLanguageCode == "zh-Hans")
        #expect(appState.needsRestartForSystemChrome == false)
    }

    @Test("relaunchApplication flushes pending edits before invoking relaunchHandler and guards when unavailable")
    func relaunchApplicationFlushesPendingEditsBeforeRelaunch() throws {
        let previousLanguage = AppLocalization.activeLanguage
        let previousShortcutsCode = KeyboardShortcuts.localizationLanguageCode
        defer {
            AppLocalization.setActiveLanguage(previousLanguage)
            KeyboardShortcuts.localizationLanguageCode = previousShortcutsCode
        }

        var events: [String] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .justHighlightsFlushPendingEdits,
            object: nil,
            queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                events.append("flush")
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let (appState, _, cleanup) = try makeAppState(
            systemPreferredLanguages: ["en-US"],
            relaunchHandler: {
                events.append("relaunch")
            },
            canRelaunchApplication: true
        )
        defer { cleanup() }

        #expect(appState.canRelaunchApplication == true)
        appState.relaunchApplication()
        #expect(events == ["flush", "relaunch"])

        // When neither canRelaunchApplication nor relaunchHandler is available, relaunch is a no-op.
        events.removeAll()
        let (nonRelaunchableState, _, cleanup2) = try makeAppState(
            systemPreferredLanguages: ["en-US"],
            relaunchHandler: nil,
            canRelaunchApplication: false
        )
        defer { cleanup2() }

        #expect(nonRelaunchableState.canRelaunchApplication == false)
        nonRelaunchableState.relaunchApplication()
        #expect(events.isEmpty)
    }

    @Test("LibraryViewModel notices, headers, undo action name, and NoticeMessage localize cleanly across all languages")
    func libraryViewModelNoticesMarkSuccessAsNonErrorAcrossAllLanguages() throws {
        let dir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("JustHighlights-L10n-Integration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        for language in [ResolvedLanguage.en, .zhHans, .zhHant] {
            try AppLocalization.withLanguage(language) {
                let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)

                let pdf1 = dir.appendingPathComponent("source1-\(language.rawValue).pdf")
                let pdf2 = dir.appendingPathComponent("source2-\(language.rawValue).pdf")
                let relocatedPDF = dir.appendingPathComponent("relocated-\(language.rawValue).pdf")
                try Data("%PDF-1.4\n1\n".utf8).write(to: pdf1)
                try Data("%PDF-1.4\n2\n".utf8).write(to: pdf2)
                try Data("%PDF-1.4\n3\n".utf8).write(to: relocatedPDF)

                let source1 = CapturedSource(
                    kind: .pdf,
                    title: "Paper One",
                    url: nil,
                    filePath: pdf1.path(percentEncoded: false),
                    appName: "Preview",
                    appBundleID: "com.apple.Preview",
                    canonicalKey: "file:\(pdf1.path(percentEncoded: false))"
                )
                let source2 = CapturedSource(
                    kind: .pdf,
                    title: "Paper Two",
                    url: nil,
                    filePath: pdf2.path(percentEncoded: false),
                    appName: "Preview",
                    appBundleID: "com.apple.Preview",
                    canonicalKey: "file:\(pdf2.path(percentEncoded: false))"
                )

                let h1 = try repo.saveCaptured(
                    CapturedPayload(quote: "First quote", source: source1, capturedAt: Date(timeIntervalSince1970: 100)),
                    note: "",
                    tagNames: ["swift", "design"]
                )
                let h2 = try repo.saveCaptured(
                    CapturedPayload(quote: "Second quote", source: source1, capturedAt: Date(timeIntervalSince1970: 200)),
                    note: "",
                    tagNames: ["swift"]
                )
                let h3 = try repo.saveCaptured(
                    CapturedPayload(quote: "Third quote", source: source2, capturedAt: Date(timeIntervalSince1970: 300)),
                    note: "",
                    tagNames: ["design"]
                )

                let vm = LibraryViewModel(repository: repo)
                vm.reload()

                // 1. Export single source
                let singleOutURL = dir.appendingPathComponent("single-\(language.rawValue).md")
                vm.exportSource(h1.source.id, to: singleOutURL)
                let singleNotice = try #require(vm.pendingNotice)
                #expect(singleNotice.isError == false)
                #expect(singleNotice.message == L10n.Notice.exportedFile(singleOutURL.lastPathComponent, language: language))
                #expect(singleNotice.subtitle == L10n.Notice.clickToOpenFile(language: language))
                #expect(MainWindowContentView.isErrorNotice(singleNotice.message) == false)

                // 2. Export multiple sources (2 sources)
                let multiDir = dir.appendingPathComponent("multi-\(language.rawValue)", isDirectory: true)
                try FileManager.default.createDirectory(at: multiDir, withIntermediateDirectories: true)
                vm.exportSources([h1.source.id, h3.source.id], to: multiDir)
                let multiNotice = try #require(vm.pendingNotice)
                #expect(multiNotice.isError == false)
                #expect(multiNotice.message == L10n.Notice.exportedMarkdownFiles(2, language: language))
                #expect(multiNotice.subtitle == L10n.Notice.clickToOpenFolder(language: language))
                #expect(MainWindowContentView.isErrorNotice(multiNotice.message) == false)

                // 3. Export 1 source via exportSources (singular count)
                let batchSingleDir = dir.appendingPathComponent("batch-single-\(language.rawValue)", isDirectory: true)
                try FileManager.default.createDirectory(at: batchSingleDir, withIntermediateDirectories: true)
                vm.exportSources([h1.source.id], to: batchSingleDir)
                let batchSingleNotice = try #require(vm.pendingNotice)
                #expect(batchSingleNotice.isError == false)
                #expect(batchSingleNotice.message == L10n.Notice.exportedMarkdownFiles(1, language: language))
                #expect(batchSingleNotice.subtitle == L10n.Notice.clickToOpenFile(language: language))
                #expect(MainWindowContentView.isErrorNotice(batchSingleNotice.message) == false)

                // 4. Relocate source file
                vm.relocateSourceFile(id: h1.source.id, to: relocatedPDF)
                let relocateNotice = try #require(vm.pendingNotice)
                #expect(relocateNotice.isError == false)
                #expect(relocateNotice.message == L10n.Notice.relocatedLocalFile(language: language))
                #expect(MainWindowContentView.isErrorNotice(relocateNotice.message) == false)

                // 5. Error notices must classify as error
                #expect(MainWindowContentView.isErrorNotice(L10n.Notice.missingLocalFile(language: language)) == true)
                #expect(MainWindowContentView.isErrorNotice(L10n.Notice.exportFailed("disk full", language: language)) == true)
                #expect(MainWindowContentView.isErrorNotice(L10n.Notice.openLocalFileFailed("denied", language: language)) == true)

                // 6. Header titles across single and combined orthogonal filter variants
                let swiftTag = try #require(vm.tags.first(where: { $0.tag.normalizedName == "swift" }))
                let designTag = try #require(vm.tags.first(where: { $0.tag.normalizedName == "design" }))
                let firstSelectedTagName = try #require(
                    vm.tags.first(where: { $0.id == swiftTag.id || $0.id == designTag.id })?.tag.name
                )

                vm.filter = .all
                #expect(vm.currentHeaderTitle == L10n.Sidebar.allHighlights(language: language))

                vm.filter = .annotated
                #expect(vm.currentHeaderTitle == L10n.Sidebar.annotated(language: language))
                #expect(vm.headerTitle(language: language) == L10n.Sidebar.annotated(language: language))

                vm.filter = .unannotated
                #expect(vm.currentHeaderTitle == L10n.Sidebar.unannotated(language: language))

                vm.filter = .sources([h1.source.id, h3.source.id])
                #expect(vm.currentHeaderTitle == L10n.MainWindow.selectedSourcesHeader(2, language: language))

                vm.filter = .source(UUID())
                #expect(vm.currentHeaderTitle == L10n.MainWindow.sourceHeaderFallback(language: language))

                vm.filter = .tag(UUID())
                #expect(vm.currentHeaderTitle == L10n.MainWindow.tagHeaderFallback(language: language))

                vm.filter = .tag(swiftTag.id)
                #expect(vm.currentHeaderTitle == "#swift")

                vm.filter = .tags([swiftTag.id, designTag.id])
                #expect(vm.currentHeaderTitle == "#\(firstSelectedTagName) +1")

                vm.filter = .tags([UUID(), UUID()])
                #expect(vm.currentHeaderTitle == L10n.MainWindow.selectedTagsHeader(2, language: language))

                vm.filter = HighlightFilter(annotationScope: .annotated, sourceIDs: [h1.source.id])
                #expect(
                    vm.currentHeaderTitle == "\(L10n.Sidebar.annotated(language: language)) · Paper One"
                )
                #expect(
                    vm.headerTitle(language: language) == "\(L10n.Sidebar.annotated(language: language)) · Paper One"
                )

                vm.filter = HighlightFilter(
                    annotationScope: .annotated,
                    sourceIDs: [h1.source.id, h3.source.id],
                    tagIDs: [swiftTag.id, designTag.id]
                )
                #expect(
                    vm.currentHeaderTitle
                        == "\(L10n.Sidebar.annotated(language: language)) · \(L10n.MainWindow.selectedSourcesHeader(2, language: language)) · #\(firstSelectedTagName) +1"
                )
                #expect(
                    vm.headerTitle(language: language)
                        == "\(L10n.Sidebar.annotated(language: language)) · \(L10n.MainWindow.selectedSourcesHeader(2, language: language)) · #\(firstSelectedTagName) +1"
                )

                vm.filter = HighlightFilter(annotationScope: .unannotated, sourceIDs: [h1.source.id])
                #expect(
                    vm.currentHeaderTitle == "\(L10n.Sidebar.unannotated(language: language)) · Paper One"
                )

                vm.filter = HighlightFilter(
                    annotationScope: .unannotated,
                    sourceIDs: [h1.source.id, h3.source.id],
                    tagIDs: [swiftTag.id, designTag.id]
                )
                #expect(
                    vm.currentHeaderTitle
                        == "\(L10n.Sidebar.unannotated(language: language)) · \(L10n.MainWindow.selectedSourcesHeader(2, language: language)) · #\(firstSelectedTagName) +1"
                )

                vm.filter = HighlightFilter(sourceIDs: [h1.source.id], tagIDs: [designTag.id])
                #expect(vm.currentHeaderTitle == "Paper One · #design")

                // 7. NoticeMessage computed values
                #expect(NoticeMessage.emptySelection == L10n.Notice.emptySelection(language: language))
                #expect(NoticeMessage.duplicateSkipped == L10n.Notice.duplicateSkipped(language: language))
                #expect(NoticeMessage.differentSourcesMergeRejected == L10n.Notice.differentSourcesMergeRejected(language: language))

                // 8. Undo action name for highlight merge
                vm.filter = .all
                vm.reload()
                let undoManager = UndoManager()
                vm.mergeDrag(targetID: h1.id, droppedID: h2.id, undoManager: undoManager)
                #expect(undoManager.undoActionName == L10n.Undo.mergeHighlights(language: language))

                // 9. EnvironmentValues default reflects active runtime language
                let defaultEnvironment = EnvironmentValues()
                #expect(defaultEnvironment.appLanguage == language)
            }
        }
    }

    private func makeAppState(
        systemPreferredLanguages: [String],
        relaunchHandler: (@MainActor () -> Void)? = nil,
        canRelaunchApplication: Bool? = nil
    ) throws -> (AppState, SQLiteHighlightRepository, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let suiteName = "justhighlights.tests.l10n.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { systemPreferredLanguages }
        )
        let stubAX = L10nStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: L10nStubFrontmostAppProvider(),
            textExtractor: L10nStubTextExtractor(),
            sourceResolver: L10nStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/l10n-integration-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: L10nStubHotkeyService(),
            relaunchHandler: relaunchHandler,
            canRelaunchApplication: canRelaunchApplication
        )
        return (appState, repo, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct L10nStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct L10nStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct L10nStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct L10nStubSourceResolver: SourceResolving, Sendable {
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

private struct L10nStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
