import Foundation
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("AppState Toast Focus")
@MainActor
struct AppStateToastFocusTests {
    @Test("openAndFocusHighlight queues request, invokes onOpenMainWindow, and consume matches request ID only")
    func openAndFocusHighlightQueuesRequestAndConsumeMatchesRequestID() throws {
        let (appState, _, cleanup) = try makeAppState()
        defer { cleanup() }

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        let firstID = UUID()
        let secondID = UUID()

        appState.openAndFocusHighlight(id: firstID)
        let firstRequest = try #require(appState.pendingHighlightFocus)
        #expect(firstRequest.highlightID == firstID)
        #expect(openCount == 1)

        // Newer request overwrites older pending request
        appState.openAndFocusHighlight(id: secondID)
        let secondRequest = try #require(appState.pendingHighlightFocus)
        #expect(secondRequest.highlightID == secondID)
        #expect(secondRequest.id != firstRequest.id)
        #expect(openCount == 2)

        // Consuming an outdated request ID must not clear the newer request
        appState.consumePendingHighlightFocus(id: firstRequest.id)
        #expect(appState.pendingHighlightFocus == secondRequest)

        // Consuming the matching request ID clears it
        appState.consumePendingHighlightFocus(id: secondRequest.id)
        #expect(appState.pendingHighlightFocus == nil)
    }

    @Test("silent capture toast open action dismisses toast, queues focus once, and clears stale action on notice")
    func silentCaptureToastOpenActionDismissesQueuesFocusAndIsIdempotent() throws {
        let (appState, repo, cleanup) = try makeAppState()
        defer { cleanup() }

        let src = CapturedSource(
            kind: .pdf,
            title: "Paper A.pdf",
            url: nil,
            filePath: "/tmp/paper-a.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/paper-a.pdf"
        )
        let detail = try repo.saveCaptured(
            CapturedPayload(quote: "Key finding", source: src, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        appState.handleCaptureEvent(.saved(detail, mode: .silent))
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // First click triggers open + focus
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus?.highlightID == detail.id)
        #expect(openCount == 1)

        // Rapid second click is a safe no-op
        appState.toastController.performOpenAction()
        #expect(openCount == 1)

        // A subsequent notice toast clears any previously registered saved-toast open action
        appState.handleCaptureEvent(.saved(detail, mode: .silent))
        appState.toastController.showNotice("普通提示", isError: false)
        appState.consumePendingHighlightFocus(id: try #require(appState.pendingHighlightFocus).id)
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 1)
    }

    @Test("silent capture toast undo and annotate actions do not queue focus or open main window")
    func silentCaptureToastUndoAndAnnotateDoNotQueueFocusOrOpenWindow() throws {
        let (appState, repo, cleanup) = try makeAppState()
        defer { cleanup() }

        let src = CapturedSource(
            kind: .web,
            title: "Article",
            url: "https://example.com/article",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/article"
        )
        let d1 = try repo.saveCaptured(
            CapturedPayload(quote: "First quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: []
        )
        let d2 = try repo.saveCaptured(
            CapturedPayload(quote: "Second quote", source: src, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        appState.handleCaptureEvent(.saved(d1, mode: .silent))
        appState.toastController.performUndoAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // Subsequent open action after undo dismissal is a no-op
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // Annotate action also does not open main window or queue focus
        appState.handleCaptureEvent(.saved(d2, mode: .silent))
        appState.toastController.performAnnotateAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
    }

    private func makeAppState() throws -> (AppState, SQLiteHighlightRepository, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let suiteName = "justhighlights.tests.toastfocus.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = ToastFocusStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: ToastFocusStubFrontmostAppProvider(),
            textExtractor: ToastFocusStubTextExtractor(),
            sourceResolver: ToastFocusStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/toast-focus-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: ToastFocusStubHotkeyService()
        )
        return (appState, repo, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct ToastFocusStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct ToastFocusStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct ToastFocusStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct ToastFocusStubSourceResolver: SourceResolving, Sendable {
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

private struct ToastFocusStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}
