import AppKit
import Foundation
import os
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("QuickNote Cancel & Deferred Save")
@MainActor
struct QuickNoteCancelTests {
    @Test("Cancelling capture-with-note leaves database empty and library state unchanged")
    func cancelWithNoteCaptureLeavesDatabaseEmptyAndStateUnchanged() async throws {
        let env = try makeTestEnv(extractedText: "Unsaved quote")
        defer { env.cleanup() }

        let initialRevision = env.appState.libraryRevision

        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.isPresented)
        #expect(env.appState.quickNoteController.currentQuote == "Unsaved quote")

        env.appState.quickNoteController.dismiss()
        await env.appState.waitForPendingCaptureCommit()

        #expect(!env.appState.quickNoteController.isPresented)
        #expect(try env.repo.fetchCounts().all == 0)
        #expect(try env.repo.fetchSourceSummaries().isEmpty)
        #expect(env.appState.recentHighlights.isEmpty)
        #expect(env.appState.libraryRevision == initialRevision)
    }

    @Test("Closing capture-with-note via window close button discards draft without saving")
    func windowWillCloseDiscardsPendingCaptureWithoutSaving() async throws {
        let env = try makeTestEnv(extractedText: "Closed window quote")
        defer { env.cleanup() }

        let initialRevision = env.appState.libraryRevision

        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.isPresented)

        env.appState.quickNoteController.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(!env.appState.quickNoteController.isPresented)
        #expect(try env.repo.fetchCounts().all == 0)
        #expect(try env.repo.fetchSourceSummaries().isEmpty)
        #expect(env.appState.libraryRevision == initialRevision)
    }

    @Test("Cancelling capture-with-note for an existing source does not mutate source updatedAt")
    func cancelWithNoteDoesNotModifyExistingSourceUpdatedAt() async throws {
        let env = try makeTestEnv(extractedText: "Existing quote")
        defer { env.cleanup() }

        await env.appState.triggerCapture(mode: .silent)
        let originalSummary = try #require(try env.repo.fetchSourceSummaries().first)
        let revisionAfterSilent = env.appState.libraryRevision

        env.clock.advance(by: 60)
        env.extractor.setText("Second quote to cancel")

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.dismiss()
        await env.appState.waitForPendingCaptureCommit()

        #expect(try env.repo.fetchCounts().all == 1)
        let currentSummary = try #require(try env.repo.fetchSourceSummaries().first)
        #expect(currentSummary.source.updatedAt == originalSummary.source.updatedAt)
        #expect(env.appState.libraryRevision == revisionAfterSilent)
    }

    @Test("Saving capture-with-note persists quote, note, tags, edited title and refreshes library state")
    func saveWithNotePersistsAndRefreshesLibraryState() async throws {
        let env = try makeTestEnv(extractedText: "Saved quote with note")
        defer { env.cleanup() }

        let initialRevision = env.appState.libraryRevision

        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.isPresented)
        #expect(env.appState.quickNoteController.currentSourceTitle == "Original Article")

        env.appState.quickNoteController.updateDraft(
            sourceTitle: "Edited Article Title",
            note: "Key reflection",
            selectedTags: ["Swift"],
            tagInput: "macOS"
        )
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(!env.appState.quickNoteController.isPresented)
        #expect(env.appState.libraryRevision == initialRevision + 1)
        #expect(env.appState.recentHighlights.count == 1)

        let saved = try #require(env.appState.recentHighlights.first)
        #expect(saved.highlight.quote == "Saved quote with note")
        #expect(saved.highlight.note == "Key reflection")
        #expect(saved.source.title == "Edited Article Title")
        #expect(Set(saved.tags.map(\.name)) == Set(["Swift", "macOS"]))
    }

    @Test("Existing renamed source prefills custom title and preserves it when unedited, or renames when edited")
    func existingRenamedSourceTitleBehavior() async throws {
        let env = try makeTestEnv(extractedText: "First quote")
        defer { env.cleanup() }

        await env.appState.triggerCapture(mode: .silent)
        let existingSource = try #require(try env.repo.fetchSourceSummaries().first).source
        try env.repo.renameSource(id: existingSource.id, newTitle: "My Custom Source")

        // Second capture with note: panel must prefill custom title; saving without editing preserves it
        env.clock.advance(by: 10)
        env.extractor.setText("Second quote")
        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.currentSourceTitle == "My Custom Source")

        env.appState.quickNoteController.updateDraft(note: "Note without title change")
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        let summariesAfterUnedited = try env.repo.fetchSourceSummaries()
        #expect(summariesAfterUnedited.count == 1)
        #expect(summariesAfterUnedited[0].source.title == "My Custom Source")
        #expect(try env.repo.fetchCounts().all == 2)

        // Third capture with note: editing title renames the existing source
        env.clock.advance(by: 10)
        env.extractor.setText("Third quote")
        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(sourceTitle: "Updated Custom Source", note: "Renamed")
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        let summariesAfterEdited = try env.repo.fetchSourceSummaries()
        #expect(summariesAfterEdited.count == 1)
        #expect(summariesAfterEdited[0].source.title == "Updated Custom Source")
        #expect(try env.repo.fetchCounts().all == 3)
    }

    @Test("Re-triggering capture-with-note while panel is open discards previous unsaved draft")
    func retriggeringWithNoteDiscardsPreviousUnsavedDraft() async throws {
        let env = try makeTestEnv(extractedText: "First unsaved draft")
        defer { env.cleanup() }

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "Draft note to discard")
        #expect(env.appState.quickNoteController.currentQuote == "First unsaved draft")

        env.extractor.setText("Second active draft")
        await env.appState.triggerCapture(mode: .withNote)
        #expect(env.appState.quickNoteController.isPresented)
        #expect(env.appState.quickNoteController.currentQuote == "Second active draft")

        env.appState.quickNoteController.updateDraft(note: "Final saved note")
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        let highlights = try env.repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(highlights.count == 1)
        #expect(highlights[0].highlight.quote == "Second active draft")
        #expect(highlights[0].highlight.note == "Final saved note")
    }

    @Test("Cancelling quick note opened from silent capture toast preserves already-saved highlight")
    func cancelQuickNoteFromSilentToastPreservesSavedHighlight() async throws {
        let env = try makeTestEnv(extractedText: "Silently saved quote")
        defer { env.cleanup() }

        await env.appState.triggerCapture(mode: .silent)
        #expect(try env.repo.fetchCounts().all == 1)

        env.appState.toastController.performAnnotateAction()
        #expect(env.appState.quickNoteController.isPresented)
        env.appState.quickNoteController.dismiss()

        let highlights = try env.repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(highlights.count == 1)
        #expect(highlights[0].highlight.quote == "Silently saved quote")
    }

    @Test("saveCaptured failure during pending capture save does not mutate library state and shows error notice")
    func saveCapturedFailureShowsErrorNoticeWithoutRefreshingLibrary() async throws {
        var failingRepo: FailingQuickNoteRepository?
        let env = try makeTestEnv(
            extractedText: "Quote that fails to save",
            repositoryOverride: { base in
                let repo = FailingQuickNoteRepository(inner: base, shouldFailSave: true, shouldFailRename: false)
                failingRepo = repo
                return repo
            }
        )
        defer { env.cleanup() }
        _ = failingRepo

        let initialRevision = env.appState.libraryRevision

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(note: "Unsaved note")
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(env.appState.libraryRevision == initialRevision)
        #expect(env.appState.recentHighlights.isEmpty)
        #expect(try env.repo.fetchCounts().all == 0)
        let notice = try #require(env.appState.toastController.lastNotice)
        #expect(notice.isError == true)
        #expect(notice.message.contains("Simulated save failure"))
    }

    @Test("renameSource failure after saveCaptured still refreshes library state and shows error notice")
    func renameSourceFailureAfterSaveStillRefreshesLibraryAndShowsErrorNotice() async throws {
        var failingRepo: FailingQuickNoteRepository?
        let env = try makeTestEnv(
            extractedText: "Seed quote",
            repositoryOverride: { base in
                let repo = FailingQuickNoteRepository(inner: base, shouldFailSave: false, shouldFailRename: false)
                failingRepo = repo
                return repo
            }
        )
        defer { env.cleanup() }

        await env.appState.triggerCapture(mode: .silent)
        let revisionAfterSeed = env.appState.libraryRevision
        #expect(try env.repo.fetchCounts().all == 1)

        failingRepo?.setShouldFailRename(true)
        env.clock.advance(by: 10)
        env.extractor.setText("Saved quote whose source rename fails")

        await env.appState.triggerCapture(mode: .withNote)
        env.appState.quickNoteController.updateDraft(
            sourceTitle: "New Title That Fails Rename",
            note: "Persisted note"
        )
        env.appState.quickNoteController.performSaveAction()
        await env.appState.waitForPendingCaptureCommit()

        #expect(try env.repo.fetchCounts().all == 2)
        #expect(env.appState.libraryRevision == revisionAfterSeed + 1)
        #expect(env.appState.recentHighlights.contains { $0.highlight.quote == "Saved quote whose source rename fails" })
        let notice = try #require(env.appState.toastController.lastNotice)
        #expect(notice.isError == true)
        #expect(notice.message.contains("Simulated rename failure"))
    }

    // MARK: - Test Harness

    private struct TestEnv {
        let appState: AppState
        let repo: any HighlightRepository
        let extractor: QuickNoteSpyTextExtractor
        let sourceResolver: QuickNoteStubSourceResolver
        let clock: QuickNoteTestClock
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
        let suiteName = "justhighlights.tests.quicknotecancel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let ax = QuickNoteStubAccessibilityClient()
        let frontmost = QuickNoteStubFrontmostAppProvider(
            app: FrontmostAppInfo(pid: 101, name: "Safari", bundleID: "com.apple.Safari")
        )
        let extractor = QuickNoteSpyTextExtractor(text: extractedText)
        let sourceResolver = QuickNoteStubSourceResolver(source: source)
        let clock = QuickNoteTestClock(start: Date(timeIntervalSince1970: 1_700_000_000))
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
            databaseURL: URL(fileURLWithPath: "/tmp/quick-note-cancel-test.sqlite"),
            accessibility: ax,
            hotkeyService: QuickNoteStubHotkeyService()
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

private struct QuickNoteStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private final class QuickNoteStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    private let appLock: OSAllocatedUnfairLock<FrontmostAppInfo?>

    init(app: FrontmostAppInfo?) {
        self.appLock = OSAllocatedUnfairLock(initialState: app)
    }

    func currentFrontmostApp() -> FrontmostAppInfo? {
        appLock.withLock { $0 }
    }
}

private final class QuickNoteSpyTextExtractor: TextExtracting, Sendable {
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

private final class QuickNoteStubSourceResolver: SourceResolving, Sendable {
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

private final class QuickNoteTestClock: Sendable {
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

private struct QuickNoteStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}

private enum FailingQuickNoteRepositoryError: LocalizedError {
    case saveFailed
    case renameFailed

    var errorDescription: String? {
        switch self {
        case .saveFailed:
            return "Simulated save failure"
        case .renameFailed:
            return "Simulated rename failure"
        }
    }
}

private final class FailingQuickNoteRepository: HighlightRepository, Sendable {
    private let inner: any HighlightRepository
    private let shouldFailSave: OSAllocatedUnfairLock<Bool>
    private let shouldFailRename: OSAllocatedUnfairLock<Bool>

    init(inner: any HighlightRepository, shouldFailSave: Bool, shouldFailRename: Bool) {
        self.inner = inner
        self.shouldFailSave = OSAllocatedUnfairLock(initialState: shouldFailSave)
        self.shouldFailRename = OSAllocatedUnfairLock(initialState: shouldFailRename)
    }

    func setShouldFailSave(_ fail: Bool) {
        shouldFailSave.withLock { $0 = fail }
    }

    func setShouldFailRename(_ fail: Bool) {
        shouldFailRename.withLock { $0 = fail }
    }

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        if shouldFailSave.withLock({ $0 }) {
            throw FailingQuickNoteRepositoryError.saveFailed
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
        try inner.updateHighlight(id: id, quote: quote, note: note, tagNames: tagNames)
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
            throw FailingQuickNoteRepositoryError.renameFailed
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
