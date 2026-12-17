import AppKit
import Foundation
import os
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("QuickNote Save & View")
@MainActor
struct QuickNoteSaveAndViewTests {
    @Test("resolveKeyAction matches Esc, Cmd+Return, Shift+Cmd+Return and guards IME marked text")
    func resolveKeyActionMatchesShortcutsAndGuardsIMEMarkedText() {
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 53,
                modifierFlags: [],
                hasMarkedText: false
            ) == .cancel
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 53,
                modifierFlags: [],
                hasMarkedText: true
            ) == nil
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 53,
                modifierFlags: .command,
                hasMarkedText: false
            ) == nil
        )

        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: .command,
                hasMarkedText: false
            ) == .saveOnly
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 76,
                modifierFlags: .command,
                hasMarkedText: false
            ) == .saveOnly
        )

        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [.command, .shift],
                hasMarkedText: false
            ) == .saveAndOpen
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 76,
                modifierFlags: [.command, .shift],
                hasMarkedText: false
            ) == .saveAndOpen
        )

        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [],
                hasMarkedText: false
            ) == nil
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [.command, .option],
                hasMarkedText: false
            ) == nil
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [.command, .control],
                hasMarkedText: false
            ) == nil
        )
        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [.command, .shift, .option],
                hasMarkedText: false
            ) == nil
        )

        #expect(
            QuickNotePanelController.resolveKeyAction(
                keyCode: 36,
                modifierFlags: [.command, .shift, .capsLock],
                hasMarkedText: false
            ) == .saveAndOpen
        )
    }

    @Test("Capture-with-note Save & View persists edits, focuses saved highlight, and is idempotent")
    func captureWithNoteSaveAndOpenPersistsFocusesAndIsIdempotent() async throws {
        let env = try makeTestEnv(extractedText: "Save and view quote")
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        let initialRevision = env.appState.libraryRevision

        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.isPresented)

        env.appState.quickNoteController.updateDraft(
            sourceTitle: "Edited Source Title",
            note: "Important insight",
            selectedTags: ["Swift"],
            tagInput: "macOS"
        )
        env.appState.quickNoteController.performSaveAndOpenAction()
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(!env.appState.quickNoteController.isPresented)
        #expect(env.appState.libraryRevision == initialRevision + 1)

        let savedHighlights = try env.repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(savedHighlights.count == 1)
        let saved = try #require(savedHighlights.first)
        #expect(saved.highlight.quote == "Save and view quote")
        #expect(saved.highlight.note == "Important insight")
        #expect(saved.source.title == "Edited Source Title")
        #expect(Set(saved.tags.map(\.name)) == Set(["Swift", "macOS"]))
        #expect(env.appState.pendingHighlightFocus?.highlightID == saved.id)
        #expect(openCount == 1)
    }

    @Test("Cancel, window close, and plain save never queue focus or open main window")
    func cancelAndPlainSaveNeverQueueFocusOrOpenWindow() async throws {
        let env = try makeTestEnv(extractedText: "Cancelled quote")
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        // Dismiss followed by performSaveAndOpenAction
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.dismiss()
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(env.appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
        #expect(try env.repo.fetchCounts().all == 0)

        // windowWillClose followed by performSaveAndOpenAction
        env.extractor.setText("Closed window quote")
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(env.appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
        #expect(try env.repo.fetchCounts().all == 0)

        // Plain save
        env.extractor.setText("Plain saved quote")
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(try env.repo.fetchCounts().all == 1)
        #expect(env.appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
    }

    @Test("Silent toast annotate Save & View updates highlight and focuses, while plain save does not open")
    func silentToastAnnotateSaveAndOpenUpdatesAndFocuses() async throws {
        let env = try makeTestEnv(extractedText: "Silently captured quote")
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        await env.appState.triggerCapture(mode: .silent)
        let detail = try #require(try env.repo.fetchHighlights(filter: .all, searchQuery: "").first)

        env.appState.toastController.performAnnotateAction()
        #expect(env.appState.quickNoteController.isPresented)

        env.appState.quickNoteController.updateDraft(
            sourceTitle: "Renamed From Toast",
            note: "Annotated after silent save",
            selectedTags: ["Design"],
            tagInput: "UX"
        )
        env.appState.quickNoteController.performSaveAndOpenAction()

        let updated = try #require(try env.repo.fetchHighlight(id: detail.id))
        #expect(updated.highlight.note == "Annotated after silent save")
        #expect(updated.source.title == "Renamed From Toast")
        #expect(Set(updated.tags.map(\.name)) == Set(["Design", "UX"]))
        #expect(env.appState.pendingHighlightFocus?.highlightID == detail.id)
        #expect(openCount == 1)

        let existingFocusRequest = env.appState.pendingHighlightFocus

        // Second silent capture -> annotate -> plain save keeps openCount and pendingHighlightFocus unchanged
        env.clock.advance(by: 10)
        env.extractor.setText("Second silently captured quote")
        await env.appState.triggerCapture(mode: .silent)

        env.appState.toastController.performAnnotateAction()
        env.appState.quickNoteController.updateDraft(note: "Plain save note")
        env.appState.quickNoteController.performSaveAction()

        #expect(openCount == 1)
        #expect(env.appState.pendingHighlightFocus == existingFocusRequest)
    }

    @Test("Re-triggering capture-with-note then Save & View persists and focuses only latest draft")
    func retriggeringWithNoteThenSaveAndOpenFocusesOnlyLatestDraft() async throws {
        let env = try makeTestEnv(extractedText: "First draft")
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "First note")

        env.extractor.setText("Second draft")
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "Second note")
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        let highlights = try env.repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(highlights.count == 1)
        let saved = try #require(highlights.first)
        #expect(saved.highlight.quote == "Second draft")
        #expect(saved.highlight.note == "Second note")
        #expect(env.appState.pendingHighlightFocus?.highlightID == saved.id)
        #expect(openCount == 1)
    }

    @Test("Save and update failures do not queue focus or open main window")
    func saveFailureDoesNotOpenMainWindow() async throws {
        var failingRepo: SaveAndViewFailingRepository?
        let env = try makeTestEnv(
            extractedText: "Failing pending quote",
            repositoryOverride: { base in
                let repo = SaveAndViewFailingRepository(
                    inner: base,
                    shouldFailSave: true,
                    shouldFailUpdate: false,
                    shouldFailRename: false
                )
                failingRepo = repo
                return repo
            }
        )
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        // Pending capture save failure
        let revisionBeforePending = env.appState.libraryRevision
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "Should fail")
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(env.appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
        #expect(env.appState.libraryRevision == revisionBeforePending)
        let saveNotice = try #require(env.appState.toastController.lastNotice)
        #expect(saveNotice.isError == true)
        #expect(saveNotice.message.contains("Simulated save failure"))

        // Silent capture succeeds, then annotate update fails
        failingRepo?.setShouldFailSave(false)
        env.extractor.setText("Saved then failing update")
        await env.appState.triggerCapture(mode: .silent)
        let revisionAfterSilent = env.appState.libraryRevision

        failingRepo?.setShouldFailUpdate(true)
        env.appState.toastController.performAnnotateAction()
        env.appState.quickNoteController.updateDraft(note: "Update should fail")
        env.appState.quickNoteController.performSaveAndOpenAction()

        #expect(env.appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
        #expect(env.appState.libraryRevision == revisionAfterSilent)
        let updateNotice = try #require(env.appState.toastController.lastNotice)
        #expect(updateNotice.isError == true)
        #expect(updateNotice.message.contains("Simulated update failure"))
    }

    @Test("Rename failure after persist still refreshes, opens, focuses saved highlight, and shows error")
    func renameFailureAfterPersistStillOpensAndFocusesSavedHighlight() async throws {
        var failingRepo: SaveAndViewFailingRepository?
        let env = try makeTestEnv(
            extractedText: "Seed quote",
            repositoryOverride: { base in
                let repo = SaveAndViewFailingRepository(
                    inner: base,
                    shouldFailSave: false,
                    shouldFailUpdate: false,
                    shouldFailRename: false
                )
                failingRepo = repo
                return repo
            }
        )
        defer { env.cleanup() }

        var openCount = 0
        env.appState.onOpenMainWindow = {
            openCount += 1
        }

        // Seed existing source via .silent
        await env.appState.triggerCapture(mode: .silent)
        let revisionAfterSeed = env.appState.libraryRevision
        #expect(try env.repo.fetchCounts().all == 1)

        failingRepo?.setShouldFailRename(true)

        // Path A: pending capture with rename failure
        env.clock.advance(by: 10)
        env.extractor.setText("Pending quote with rename failure")
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(
            sourceTitle: "Failing Pending Rename",
            note: "Persisted pending note"
        )
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(try env.repo.fetchCounts().all == 2)
        #expect(env.appState.libraryRevision == revisionAfterSeed + 1)
        let newest = try #require(
            try env.repo.fetchHighlights(filter: .all, searchQuery: "")
                .first(where: { $0.highlight.quote == "Pending quote with rename failure" })
        )
        #expect(newest.highlight.note == "Persisted pending note")
        #expect(env.appState.pendingHighlightFocus?.highlightID == newest.id)
        #expect(openCount == 1)
        let noticeA = try #require(env.appState.toastController.lastNotice)
        #expect(noticeA.isError == true)
        #expect(noticeA.message.contains("Simulated rename failure"))

        // Path B: quick note edit on existing highlight with rename failure
        if let focusRequest = env.appState.pendingHighlightFocus {
            env.appState.consumePendingHighlightFocus(id: focusRequest.id)
        }
        #expect(env.appState.pendingHighlightFocus == nil)

        env.appState.openQuickNote(for: newest)
        env.appState.quickNoteController.updateDraft(
            sourceTitle: "Failing Edit Rename",
            note: "Updated note despite rename failure"
        )
        env.appState.quickNoteController.performSaveAndOpenAction()

        let updatedNewest = try #require(try env.repo.fetchHighlight(id: newest.id))
        #expect(updatedNewest.highlight.note == "Updated note despite rename failure")
        #expect(env.appState.libraryRevision == revisionAfterSeed + 2)
        #expect(env.appState.pendingHighlightFocus?.highlightID == newest.id)
        #expect(openCount == 2)
        let noticeB = try #require(env.appState.toastController.lastNotice)
        #expect(noticeB.isError == true)
        #expect(noticeB.message.contains("Simulated rename failure"))
    }

    @Test("Save & View focus request integrates end-to-end with LibraryViewModel.focusHighlight")
    func saveAndOpenFocusRequestIntegratesWithLibraryViewModelFocus() async throws {
        let sourceA = CapturedSource(
            kind: .web,
            title: "Source A",
            url: "https://a.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://a.example.com"
        )
        let sourceB = CapturedSource(
            kind: .web,
            title: "Source B",
            url: "https://b.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://b.example.com"
        )

        let env = try makeTestEnv(extractedText: "Quote in Source A", source: sourceA)
        defer { env.cleanup() }

        // Seed a highlight in Source A
        await env.appState.triggerCapture(mode: .silent)
        let seededA = try #require(try env.repo.fetchHighlights(filter: .all, searchQuery: "").first)

        let vm = LibraryViewModel(repository: env.repo)
        vm.reload()
        vm.filter = .source(seededA.source.id)
        vm.searchQuery = "unrelated"
        vm.toggleBoardMode()
        vm.isInspectorVisible = false

        #expect(vm.viewMode == .board)
        #expect(vm.isInspectorVisible == false)

        // Capture a new highlight from Source B with .withNote
        env.clock.advance(by: 10)
        env.sourceResolver.setSource(sourceB)
        env.extractor.setText("Quote in Source B")

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "Focused note")
        env.appState.quickNoteController.performSaveAndOpenAction()
        await env.appState.waitForPendingCaptureCommit()

        let request = try #require(env.appState.pendingHighlightFocus)
        env.appState.consumePendingHighlightFocus(id: request.id)
        let saved = try #require(try env.repo.fetchHighlight(id: request.highlightID))

        #expect(vm.focusHighlight(id: request.highlightID) == true)
        #expect(vm.viewMode == .list)
        #expect(vm.isInspectorVisible == true)
        #expect(vm.searchQuery == "")
        #expect(vm.filter == .source(saved.source.id))
        #expect(vm.selectedHighlightIDs == [saved.id])
        #expect(vm.primarySelectedHighlight?.highlight.note == "Focused note")
        #expect(vm.scrollRequest?.highlightID == saved.id)
    }

    // MARK: - Test Harness

    private struct TestEnv {
        let appState: AppState
        let repo: any HighlightRepository
        let extractor: SaveAndViewSpyTextExtractor
        let sourceResolver: SaveAndViewStubSourceResolver
        let clock: SaveAndViewTestClock
        let cleanup: () -> Void
    }

    private func makeTestEnv(
        extractedText: String?,
        source: CapturedSource = CapturedSource(
            kind: .web,
            title: "Original Article",
            url: "https://example.com/post",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/post"
        ),
        repositoryOverride: ((any HighlightRepository) -> any HighlightRepository)? = nil
    ) throws -> TestEnv {
        let dbManager = try DatabaseManager.openInMemory()
        let baseRepo = SQLiteHighlightRepository(dbWriter: dbManager.dbWriter)
        let repo = repositoryOverride?(baseRepo) ?? baseRepo
        let suiteName = "justhighlights.tests.quicknotesaveandview.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let ax = SaveAndViewStubAccessibilityClient()
        let frontmost = SaveAndViewStubFrontmostAppProvider(
            app: FrontmostAppInfo(pid: 101, name: "Safari", bundleID: "com.apple.Safari")
        )
        let extractor = SaveAndViewSpyTextExtractor(text: extractedText)
        let sourceResolver = SaveAndViewStubSourceResolver(source: source)
        let clock = SaveAndViewTestClock(start: Date(timeIntervalSince1970: 1_700_000_000))
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: ax,
            frontmostAppProvider: frontmost,
            textExtractor: extractor,
            sourceResolver: sourceResolver,
            settings: settings,
            now: { clock.now() }
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/quick-note-save-and-view-test.sqlite"),
            accessibility: ax,
            hotkeyService: SaveAndViewStubHotkeyService()
        )
        return TestEnv(
            appState: appState,
            repo: repo,
            extractor: extractor,
            sourceResolver: sourceResolver,
            clock: clock,
            cleanup: { defaults.removePersistentDomain(forName: suiteName) }
        )
    }
}

private struct SaveAndViewStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private final class SaveAndViewStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    private let appLock: OSAllocatedUnfairLock<FrontmostAppInfo?>

    init(app: FrontmostAppInfo?) {
        self.appLock = OSAllocatedUnfairLock(initialState: app)
    }

    func currentFrontmostApp() -> FrontmostAppInfo? {
        appLock.withLock { $0 }
    }
}

private final class SaveAndViewSpyTextExtractor: TextExtracting, Sendable {
    private let textLock: OSAllocatedUnfairLock<String?>

    init(text: String?) {
        self.textLock = OSAllocatedUnfairLock(initialState: text)
    }

    func setText(_ text: String?) {
        textLock.withLock { $0 = text }
    }

    func extractSelectedText(pid: pid_t) async -> String? {
        textLock.withLock { $0 }
    }
}

private final class SaveAndViewStubSourceResolver: SourceResolving, Sendable {
    private let sourceLock: OSAllocatedUnfairLock<CapturedSource>

    init(source: CapturedSource) {
        self.sourceLock = OSAllocatedUnfairLock(initialState: source)
    }

    func setSource(_ source: CapturedSource) {
        sourceLock.withLock { $0 = source }
    }

    func resolve(app: FrontmostAppInfo) -> CapturedSource {
        sourceLock.withLock { $0 }
    }
}

private final class SaveAndViewTestClock: Sendable {
    private let currentDate: OSAllocatedUnfairLock<Date>

    init(start: Date) {
        self.currentDate = OSAllocatedUnfairLock(initialState: start)
    }

    func now() -> Date {
        currentDate.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        currentDate.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private struct SaveAndViewStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}

private enum SaveAndViewFailingRepositoryError: LocalizedError {
    case saveFailed
    case updateFailed
    case renameFailed

    var errorDescription: String? {
        switch self {
        case .saveFailed:
            return "Simulated save failure"
        case .updateFailed:
            return "Simulated update failure"
        case .renameFailed:
            return "Simulated rename failure"
        }
    }
}

private final class SaveAndViewFailingRepository: HighlightRepository, Sendable {
    private let inner: any HighlightRepository
    private let shouldFailSave: OSAllocatedUnfairLock<Bool>
    private let shouldFailUpdate: OSAllocatedUnfairLock<Bool>
    private let shouldFailRename: OSAllocatedUnfairLock<Bool>

    init(
        inner: any HighlightRepository,
        shouldFailSave: Bool,
        shouldFailUpdate: Bool,
        shouldFailRename: Bool
    ) {
        self.inner = inner
        self.shouldFailSave = OSAllocatedUnfairLock(initialState: shouldFailSave)
        self.shouldFailUpdate = OSAllocatedUnfairLock(initialState: shouldFailUpdate)
        self.shouldFailRename = OSAllocatedUnfairLock(initialState: shouldFailRename)
    }

    func setShouldFailSave(_ fail: Bool) {
        shouldFailSave.withLock { $0 = fail }
    }

    func setShouldFailUpdate(_ fail: Bool) {
        shouldFailUpdate.withLock { $0 = fail }
    }

    func setShouldFailRename(_ fail: Bool) {
        shouldFailRename.withLock { $0 = fail }
    }

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        if shouldFailSave.withLock({ $0 }) {
            throw SaveAndViewFailingRepositoryError.saveFailed
        }
        return try inner.saveCaptured(payload, note: note, tagNames: tagNames)
    }

    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail] {
        try inner.fetchHighlights(filter: filter, searchQuery: searchQuery)
    }

    func fetchHighlight(id: UUID) throws -> HighlightDetail? {
        try inner.fetchHighlight(id: id)
    }

    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail] {
        try inner.fetchRecentHighlights(limit: limit)
    }

    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail {
        if shouldFailUpdate.withLock({ $0 }) {
            throw SaveAndViewFailingRepositoryError.updateFailed
        }
        return try inner.updateHighlight(id: id, quote: quote, note: note, tagNames: tagNames)
    }

    func deleteHighlight(id: UUID) throws {
        try inner.deleteHighlight(id: id)
    }

    func deleteHighlights(ids: Set<UUID>) throws {
        try inner.deleteHighlights(ids: ids)
    }

    func deleteHighlightAndPruneEmptySource(id: UUID) throws {
        try inner.deleteHighlightAndPruneEmptySource(id: id)
    }

    func fetchSourceSummaries() throws -> [SourceSummary] {
        try inner.fetchSourceSummaries()
    }

    func fetchTagSummaries() throws -> [TagSummary] {
        try inner.fetchTagSummaries()
    }

    func fetchCounts() throws -> (all: Int, unannotated: Int) {
        try inner.fetchCounts()
    }

    func renameSource(id: UUID, newTitle: String) throws {
        if shouldFailRename.withLock({ $0 }) {
            throw SaveAndViewFailingRepositoryError.renameFailed
        }
        try inner.renameSource(id: id, newTitle: newTitle)
    }

    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws {
        try inner.updateSourceMetadata(id: id, title: title, url: url, filePath: filePath)
    }

    func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution {
        try inner.resolveLocalFile(sourceID: sourceID)
    }

    func relocateSourceFile(id: UUID, newPath: String) throws -> Source {
        try inner.relocateSourceFile(id: id, newPath: newPath)
    }

    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceID, into: targetSourceID)
    }

    func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws {
        try inner.mergeSources(from: sourceIDs, into: targetSourceID)
    }

    func deleteSource(id: UUID) throws {
        try inner.deleteSource(id: id)
    }

    func deleteSources(ids: Set<UUID>) throws {
        try inner.deleteSources(ids: ids)
    }

    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsDrag(targetID: targetID, droppedID: droppedID)
    }

    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsSelection(ids: ids)
    }

    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail] {
        try inner.restoreMergeSnapshot(snapshot)
    }
}
