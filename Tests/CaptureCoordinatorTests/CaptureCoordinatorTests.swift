import Combine
import Foundation
import os
import Testing
@testable import CoreModel
@testable import Storage
@testable import CaptureEngine
@testable import CaptureCoordinator

// MARK: - Test Doubles

private final class StubAccessibilityClient: AccessibilityClient, Sendable {
    private let trusted: Bool

    init(trusted: Bool) {
        self.trusted = trusted
    }

    func isTrusted() -> Bool { trusted }
    func requestTrustPrompt() -> Bool { trusted }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private final class StubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    private let appLock: OSAllocatedUnfairLock<FrontmostAppInfo?>

    init(app: FrontmostAppInfo?) {
        self.appLock = OSAllocatedUnfairLock(initialState: app)
    }

    func setApp(_ app: FrontmostAppInfo?) {
        appLock.withLock { $0 = app }
    }

    func currentFrontmostApp() -> FrontmostAppInfo? {
        appLock.withLock { $0 }
    }
}

private final class SpyTextExtractor: TextExtracting, Sendable {
    private struct State {
        var text: String?
        var callCount: Int = 0
    }

    private let state: OSAllocatedUnfairLock<State>

    init(text: String?) {
        self.state = OSAllocatedUnfairLock(initialState: State(text: text))
    }

    var callCount: Int {
        state.withLock { $0.callCount }
    }

    func setText(_ text: String?) {
        state.withLock { $0.text = text }
    }

    func extractSelectedText(pid: pid_t) async -> String? {
        state.withLock {
            $0.callCount += 1
            return $0.text
        }
    }
}

private final class StubSourceResolver: SourceResolving, Sendable {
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

private final class StubSettings: CaptureSettingsProviding, Sendable {
    private let cleanPDFLock: OSAllocatedUnfairLock<Bool>

    init(cleanPDFLineBreaks: Bool) {
        self.cleanPDFLock = OSAllocatedUnfairLock(initialState: cleanPDFLineBreaks)
    }

    var cleanPDFLineBreaks: Bool {
        cleanPDFLock.withLock { $0 }
    }

    func setCleanPDFLineBreaks(_ value: Bool) {
        cleanPDFLock.withLock { $0 = value }
    }
}

private enum MockRepositoryError: LocalizedError {
    case diskFull
    case renameFailed
    case duplicateCheckFailed

    var errorDescription: String? {
        switch self {
        case .diskFull:
            return "Simulated disk full error"
        case .renameFailed:
            return "Simulated rename source error"
        case .duplicateCheckFailed:
            return "Simulated duplicate check error"
        }
    }
}

private final class FailingSaveRepository: HighlightRepository, Sendable {
    private let inner: any HighlightRepository
    private let shouldFailSave: OSAllocatedUnfairLock<Bool>
    private let shouldFailRename: OSAllocatedUnfairLock<Bool>
    private let shouldFailDuplicateCheck: OSAllocatedUnfairLock<Bool>

    init(
        inner: any HighlightRepository,
        shouldFailSave: Bool = true,
        shouldFailRename: Bool = false,
        shouldFailDuplicateCheck: Bool = false
    ) {
        self.inner = inner
        self.shouldFailSave = OSAllocatedUnfairLock(initialState: shouldFailSave)
        self.shouldFailRename = OSAllocatedUnfairLock(initialState: shouldFailRename)
        self.shouldFailDuplicateCheck = OSAllocatedUnfairLock(initialState: shouldFailDuplicateCheck)
    }

    func setShouldFailSave(_ fail: Bool) {
        shouldFailSave.withLock { $0 = fail }
    }

    func setShouldFailRename(_ fail: Bool) {
        shouldFailRename.withLock { $0 = fail }
    }

    func setShouldFailDuplicateCheck(_ fail: Bool) {
        shouldFailDuplicateCheck.withLock { $0 = fail }
    }

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        if shouldFailDuplicateCheck.withLock({ $0 }) {
            throw MockRepositoryError.duplicateCheckFailed
        }
        return try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        if shouldFailSave.withLock({ $0 }) {
            throw MockRepositoryError.diskFull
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
            throw MockRepositoryError.renameFailed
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

private actor SuspendingTextExtractor: TextExtracting {
    private var nextResult: String?
    private var activeCalls = 0
    private(set) var callCount = 0
    private(set) var maxConcurrentCalls = 0
    private var shouldSuspendNext: Bool
    private var hasEnteredSuspendedCall = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var resumeContinuation: CheckedContinuation<String?, Never>?

    init(initialResult: String?, suspendFirstCall: Bool = true) {
        self.nextResult = initialResult
        self.shouldSuspendNext = suspendFirstCall
    }

    func setNextResult(_ value: String?, suspend: Bool = false) {
        self.nextResult = value
        self.shouldSuspendNext = suspend
    }

    func waitUntilSuspended() async {
        if hasEnteredSuspendedCall {
            return
        }
        await withCheckedContinuation { continuation in
            enteredWaiter = continuation
        }
    }

    func resumeSuspendedCall(with result: String?) {
        hasEnteredSuspendedCall = false
        let continuation = resumeContinuation
        resumeContinuation = nil
        continuation?.resume(returning: result)
    }

    func extractSelectedText(pid: pid_t) async -> String? {
        callCount += 1
        activeCalls += 1
        if activeCalls > maxConcurrentCalls {
            maxConcurrentCalls = activeCalls
        }
        defer { activeCalls -= 1 }

        if shouldSuspendNext {
            shouldSuspendNext = false
            return await withCheckedContinuation { continuation in
                resumeContinuation = continuation
                hasEnteredSuspendedCall = true
                let waiter = enteredWaiter
                enteredWaiter = nil
                waiter?.resume()
            }
        }

        return nextResult
    }
}

private final class TestClock: Sendable {
    private let currentDate: OSAllocatedUnfairLock<Date>

    init(start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.currentDate = OSAllocatedUnfairLock(initialState: start)
    }

    func now() -> Date {
        currentDate.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        currentDate.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

private final class TestCaptureEnv {
    let dbManager: DatabaseManager
    let repo: any HighlightRepository
    let ax: StubAccessibilityClient
    let frontmostAppProvider: StubFrontmostAppProvider
    let extractor: SpyTextExtractor
    let sourceResolver: StubSourceResolver
    let settings: StubSettings
    let clock: TestClock
    let coordinator: CaptureCoordinator

    init(
        axTrusted: Bool,
        extractedText: String?,
        frontmostApp: FrontmostAppInfo? = FrontmostAppInfo(pid: 42, name: "Preview", bundleID: "com.apple.Preview"),
        sourceKind: SourceKind = .web,
        canonicalKey: String? = nil,
        cleanPDF: Bool = true,
        repositoryOverride: ((any HighlightRepository) -> any HighlightRepository)? = nil
    ) throws {
        self.dbManager = try DatabaseManager.openInMemory()
        let baseRepo = SQLiteHighlightRepository(dbWriter: dbManager.dbWriter)
        let activeRepo = repositoryOverride?(baseRepo) ?? baseRepo
        self.repo = activeRepo
        self.ax = StubAccessibilityClient(trusted: axTrusted)
        self.frontmostAppProvider = StubFrontmostAppProvider(app: frontmostApp)
        self.extractor = SpyTextExtractor(text: extractedText)

        let resolvedSource = Self.makeSource(kind: sourceKind, canonicalKey: canonicalKey)
        self.sourceResolver = StubSourceResolver(source: resolvedSource)
        self.settings = StubSettings(cleanPDFLineBreaks: cleanPDF)
        let clock = TestClock()
        self.clock = clock

        self.coordinator = CaptureCoordinator(
            repository: activeRepo,
            accessibility: ax,
            frontmostAppProvider: frontmostAppProvider,
            textExtractor: extractor,
            sourceResolver: sourceResolver,
            settings: settings,
            now: { clock.now() }
        )
    }

    func advanceClock(by seconds: TimeInterval) {
        clock.advance(by: seconds)
    }

    static func makeSource(kind: SourceKind, canonicalKey: String? = nil) -> CapturedSource {
        switch kind {
        case .web:
            return CapturedSource(
                kind: .web,
                title: "Example Article",
                url: "https://example.com/article",
                filePath: nil,
                appName: "Safari",
                appBundleID: "com.apple.Safari",
                canonicalKey: canonicalKey ?? "web:https://example.com/article"
            )
        case .pdf:
            return CapturedSource(
                kind: .pdf,
                title: "Paper.pdf",
                url: nil,
                filePath: "/Users/test/Paper.pdf",
                appName: "Preview",
                appBundleID: "com.apple.Preview",
                canonicalKey: canonicalKey ?? "pdf:/Users/test/Paper.pdf"
            )
        case .app:
            return CapturedSource(
                kind: .app,
                title: "Notes",
                url: nil,
                filePath: nil,
                appName: "Notes",
                appBundleID: "com.apple.Notes",
                canonicalKey: canonicalKey ?? "app:com.apple.Notes:notes"
            )
        }
    }
}

// MARK: - Tests

@Suite("CaptureCoordinator Orchestration")
struct CaptureCoordinatorTests {
    @Test("Returns missingAccessibilityPermission without extracting when AX not trusted")
    func missingPermission() async throws {
        let env = try TestCaptureEnv(axTrusted: false, extractedText: "Hello")
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .missingAccessibilityPermission)
        #expect(env.extractor.callCount == 0)
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("Returns emptySelection when extractor returns nil")
    func emptySelection() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: nil)
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .emptySelection)
    }

    @Test("Cleans PDF line breaks when source is PDF and setting enabled; skips duplicate persistently beyond 3s")
    func pdfCleanupAndPersistentDedup() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "reliabil-\nity test", sourceKind: .pdf, cleanPDF: true)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = first else { Issue.record("Expected .saved"); return }
        #expect(detail.highlight.quote == "reliability test")

        env.advanceClock(by: 2.0)
        let second = await env.coordinator.handleCapture(mode: .silent)
        #expect(second == .duplicateSkipped(quotePreview: "reliability test"))
        #expect(try env.repo.fetchCounts().all == 1)

        env.advanceClock(by: 60.0) // total 62s > 3.0s
        let thirdSilent = await env.coordinator.handleCapture(mode: .silent)
        #expect(thirdSilent == .duplicateSkipped(quotePreview: "reliability test"))

        let thirdWithNote = await env.coordinator.handleCapture(mode: .withNote)
        #expect(thirdWithNote == .duplicateSkipped(quotePreview: "reliability test"))
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("undoCapturedHighlight deletes the saved highlight and prunes empty source")
    func undoFromToast() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Mistake")
        let event = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, _) = event else { Issue.record("Expected .saved"); return }
        #expect(try env.repo.fetchSourceSummaries().count == 1)

        try await env.coordinator.undoCapturedHighlight(id: detail.id)
        #expect(try env.repo.fetchCounts().all == 0)
        #expect(try env.repo.fetchSourceSummaries().isEmpty)
    }

    @Test("undoCapturedHighlight preserves source when other highlights remain")
    func undoFromToastPreservesNonEmptySource() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "First quote")
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let firstDetail, _) = first else { Issue.record("Expected first .saved"); return }

        env.extractor.setText("Second quote")
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let secondDetail, _) = second else { Issue.record("Expected second .saved"); return }
        #expect(firstDetail.source.id == secondDetail.source.id)

        try await env.coordinator.undoCapturedHighlight(id: secondDetail.id)
        #expect(try env.repo.fetchCounts().all == 1)
        let sources = try env.repo.fetchSourceSummaries()
        #expect(sources.count == 1)
        #expect(sources[0].id == firstDetail.source.id)
        #expect(sources[0].highlightCount == 1)
    }

    @Test("Overlapping handleCapture returns inProgressIgnored without concurrent extraction")
    func overlappingCaptureIsIgnoredWithoutReentrancy() async throws {
        let dbManager = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: dbManager.dbWriter)
        let ax = StubAccessibilityClient(trusted: true)
        let frontmost = StubFrontmostAppProvider(
            app: FrontmostAppInfo(pid: 77, name: "Safari", bundleID: "com.apple.Safari")
        )
        let extractor = SuspendingTextExtractor(initialResult: nil, suspendFirstCall: true)
        let sourceResolver = StubSourceResolver(source: TestCaptureEnv.makeSource(kind: .web))
        let settings = StubSettings(cleanPDFLineBreaks: true)
        let clock = TestClock()

        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: ax,
            frontmostAppProvider: frontmost,
            textExtractor: extractor,
            sourceResolver: sourceResolver,
            settings: settings,
            now: { clock.now() }
        )

        let firstTask = Task {
            await coordinator.handleCapture(mode: .silent)
        }
        await extractor.waitUntilSuspended()

        let overlapping = await coordinator.handleCapture(mode: .silent)
        #expect(overlapping == .inProgressIgnored)
        #expect(await extractor.callCount == 1)
        #expect(await extractor.maxConcurrentCalls == 1)

        await extractor.resumeSuspendedCall(with: "First capture")
        let firstEvent = await firstTask.value
        guard case .saved(let firstDetail, .silent) = firstEvent else {
            Issue.record("Expected first capture to succeed with .saved")
            return
        }
        #expect(firstDetail.highlight.quote == "First capture")

        await extractor.setNextResult("Second capture", suspend: false)
        let subsequent = await coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let secondPayload) = subsequent else {
            Issue.record("Expected subsequent capture after completion to return .pendingNote")
            return
        }
        #expect(secondPayload.quote == "Second capture")
        #expect(await extractor.callCount == 2)
        #expect(await extractor.maxConcurrentCalls == 1)
        #expect(try repo.fetchCounts().all == 1)
    }

    @Test("Returns emptySelection without extracting when frontmost app is nil")
    func missingFrontmostApp() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Some text", frontmostApp: nil)
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .emptySelection)
        #expect(env.extractor.callCount == 0)
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("Returns emptySelection when extractor returns whitespace-only text")
    func whitespaceOnlySelection() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "   \n\t  ")
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .emptySelection)
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("Web source does not run PDFTextCleaner even when cleanPDFLineBreaks is enabled")
    func webSourceSkipsPDFCleaner() async throws {
        let rawText = "reliabil-\nity test"
        let env = try TestCaptureEnv(axTrusted: true, extractedText: rawText, sourceKind: .web, cleanPDF: true)
        let event = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = event else { Issue.record("Expected .saved"); return }
        #expect(detail.highlight.quote == rawText)
    }

    @Test("PDF source preserves raw text when cleanPDFLineBreaks is disabled")
    func pdfSourcePreservesRawTextWhenSettingDisabled() async throws {
        let rawText = "reliabil-\nity test"
        let env = try TestCaptureEnv(axTrusted: true, extractedText: rawText, sourceKind: .pdf, cleanPDF: false)
        let event = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = event else { Issue.record("Expected .saved"); return }
        #expect(detail.highlight.quote == rawText)
    }

    @Test("Same quote from a different source is not deduped")
    func sameQuoteDifferentSourceNotDeduped() async throws {
        let env = try TestCaptureEnv(
            axTrusted: true,
            extractedText: "Shared quote",
            sourceKind: .web,
            canonicalKey: "web:https://example.com/page-a"
        )
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = first else { Issue.record("Expected first .saved"); return }

        env.advanceClock(by: 1.0)
        env.sourceResolver.setSource(
            TestCaptureEnv.makeSource(kind: .web, canonicalKey: "web:https://example.com/page-b")
        )
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = second else { Issue.record("Expected second .saved for different source"); return }
        #expect(try env.repo.fetchCounts().all == 2)
    }

    @Test("Persistent dedup skips repeated capture after > 3s with quote preview in both silent and withNote modes")
    func persistentDedupAfterLongDelayAndQuotePreview() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Boundary check quote", sourceKind: .web)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = first else { Issue.record("Expected .saved"); return }

        env.advanceClock(by: 3.0)
        let second = await env.coordinator.handleCapture(mode: .silent)
        #expect(second == .duplicateSkipped(quotePreview: "Boundary check quote"))
        #expect(try env.repo.fetchCounts().all == 1)

        env.advanceClock(by: 3600.0)
        let third = await env.coordinator.handleCapture(mode: .silent)
        #expect(third == .duplicateSkipped(quotePreview: "Boundary check quote"))

        let fourth = await env.coordinator.handleCapture(mode: .withNote)
        #expect(fourth == .duplicateSkipped(quotePreview: "Boundary check quote"))
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("Interleaved captures A -> B -> A detect repeated A as duplicate")
    func interleavedCapturesDetectDuplicate() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Quote A", sourceKind: .web)
        let firstA = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = firstA else { Issue.record("Expected first A .saved"); return }

        env.extractor.setText("Quote B")
        let firstB = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = firstB else { Issue.record("Expected first B .saved"); return }

        env.extractor.setText("Quote A")
        let secondASilent = await env.coordinator.handleCapture(mode: .silent)
        #expect(secondASilent == .duplicateSkipped(quotePreview: "Quote A"))

        let secondAWithNote = await env.coordinator.handleCapture(mode: .withNote)
        #expect(secondAWithNote == .duplicateSkipped(quotePreview: "Quote A"))
        #expect(try env.repo.fetchCounts().all == 2)
    }

    @Test("Duplicate is detected across a new CaptureCoordinator instance simulating app restart")
    func duplicateDetectedAcrossCoordinatorRestart() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Persisted quote", sourceKind: .pdf)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = first else { Issue.record("Expected first .saved"); return }

        let clock = env.clock
        let restartedCoordinator = CaptureCoordinator(
            repository: env.repo,
            accessibility: env.ax,
            frontmostAppProvider: env.frontmostAppProvider,
            textExtractor: env.extractor,
            sourceResolver: env.sourceResolver,
            settings: env.settings,
            now: { clock.now() }
        )

        env.advanceClock(by: 120.0)
        let secondSilent = await restartedCoordinator.handleCapture(mode: .silent)
        #expect(secondSilent == .duplicateSkipped(quotePreview: "Persisted quote"))

        let secondWithNote = await restartedCoordinator.handleCapture(mode: .withNote)
        #expect(secondWithNote == .duplicateSkipped(quotePreview: "Persisted quote"))
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("Deleting a highlight directly from repository allows immediate re-capture")
    func directRepositoryDeletionAllowsImmediateRecapture() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Delete me directly", sourceKind: .web)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = first else { Issue.record("Expected first .saved"); return }

        // Delete directly via repository (simulating deletion from main window rather than toast undo)
        try env.repo.deleteHighlight(id: detail.id)
        #expect(try env.repo.fetchCounts().all == 0)

        env.advanceClock(by: 0.1)
        let recaptured = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let secondDetail, .silent) = recaptured else {
            Issue.record("Expected re-capture to succeed immediately after repository deletion, got \(recaptured)")
            return
        }
        #expect(secondDetail.highlight.quote == "Delete me directly")
        #expect(try env.repo.fetchCounts().all == 1)

        // Also verify batch deleteHighlights allows re-capture
        try env.repo.deleteHighlights(ids: [secondDetail.id])
        let recapturedWithNote = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let pending) = recapturedWithNote else {
            Issue.record("Expected .pendingNote after batch deletion, got \(recapturedWithNote)")
            return
        }
        #expect(pending.quote == "Delete me directly")
    }

    @Test("Repository error from hasDuplicateHighlight maps to .failure in both silent and withNote modes")
    func duplicateCheckRepositoryErrorMapsToFailure() async throws {
        let env = try TestCaptureEnv(
            axTrusted: true,
            extractedText: "Lookup failure quote",
            repositoryOverride: { base in
                FailingSaveRepository(inner: base, shouldFailSave: false, shouldFailDuplicateCheck: true)
            }
        )

        let silentEvent = await env.coordinator.handleCapture(mode: .silent)
        guard case .failure(let silentMessage) = silentEvent else {
            Issue.record("Expected .failure for silent capture when duplicate lookup fails, got \(silentEvent)")
            return
        }
        #expect(silentMessage.contains("Simulated duplicate check error"))

        let withNoteEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .failure(let withNoteMessage) = withNoteEvent else {
            Issue.record("Expected .failure for withNote capture when duplicate lookup fails, got \(withNoteEvent)")
            return
        }
        #expect(withNoteMessage.contains("Simulated duplicate check error"))
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("undoCapturedHighlight deletes highlight so immediate re-capture succeeds")
    func undoClearsDedupState() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Re-capture me")
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, _) = first else { Issue.record("Expected first .saved"); return }

        try await env.coordinator.undoCapturedHighlight(id: detail.id)
        #expect(try env.repo.fetchCounts().all == 0)

        env.advanceClock(by: 0.5)
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let reCaptured, .silent) = second else {
            Issue.record("Expected re-capture to succeed after undo")
            return
        }
        #expect(reCaptured.highlight.quote == "Re-capture me")
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("undoCapturedHighlight for older highlight does not clear latest dedup state")
    func undoOlderHighlightPreservesLatestDedupState() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "First quote")
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let firstDetail, _) = first else { Issue.record("Expected first .saved"); return }

        env.extractor.setText("Second quote")
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = second else { Issue.record("Expected second .saved"); return }

        try await env.coordinator.undoCapturedHighlight(id: firstDetail.id)

        env.advanceClock(by: 1.0)
        let duplicate = await env.coordinator.handleCapture(mode: .silent)
        guard case .duplicateSkipped = duplicate else {
            Issue.record("Expected latest capture to remain deduped")
            return
        }
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("Repository error maps to .failure and does not populate dedup state")
    func repositoryErrorMapsToFailure() async throws {
        var failingRepo: FailingSaveRepository?
        let env = try TestCaptureEnv(
            axTrusted: true,
            extractedText: "Will fail first",
            repositoryOverride: { base in
                let wrapper = FailingSaveRepository(inner: base, shouldFailSave: true)
                failingRepo = wrapper
                return wrapper
            }
        )

        let failed = await env.coordinator.handleCapture(mode: .silent)
        guard case .failure(let message) = failed else {
            Issue.record("Expected .failure")
            return
        }
        #expect(message.contains("Simulated disk full error"))
        #expect(try env.repo.fetchCounts().all == 0)

        failingRepo?.setShouldFailSave(false)
        env.advanceClock(by: 0.5)
        let recovered = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = recovered else {
            Issue.record("Expected retry after failure to succeed without being deduped")
            return
        }
        #expect(detail.highlight.quote == "Will fail first")
        #expect(try env.repo.fetchCounts().all == 1)
    }

    @Test("Long multi-line duplicate quote produces collapsed, truncated quotePreview")
    func longQuotePreviewTruncation() async throws {
        let longQuote = "Line one\n\n" + String(repeating: "a", count: 100)
        let env = try TestCaptureEnv(axTrusted: true, extractedText: longQuote, sourceKind: .web)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved = first else { Issue.record("Expected .saved"); return }

        env.advanceClock(by: 0.5)
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .duplicateSkipped(let preview) = second else {
            Issue.record("Expected .duplicateSkipped")
            return
        }
        #expect(!preview.contains("\n"))
        #expect(preview.hasPrefix("Line one a"))
        #expect(preview.hasSuffix("…"))
        #expect(preview.count == 80)
    }

    @Test("withNote mode returns pendingNote without persisting so cancelling allows re-capture")
    func withNoteDoesNotPersistOrPopulateDedupState() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Draft quote")
        let first = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let firstPayload) = first else {
            Issue.record("Expected .pendingNote for withNote capture")
            return
        }
        #expect(firstPayload.quote == "Draft quote")
        #expect(try env.repo.fetchCounts().all == 0)
        #expect(try env.repo.fetchSourceSummaries().isEmpty)

        // Immediately re-capturing the same quote after cancelling must not be deduped
        env.advanceClock(by: 0.5)
        let second = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let secondPayload) = second else {
            Issue.record("Expected second .pendingNote after cancel")
            return
        }
        #expect(secondPayload.quote == "Draft quote")
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("commitPendingCapture saves quote, note, tags, handles new & existing source titles, and enables persistent dedup")
    func commitPendingCapturePersistenceTitlesAndDedup() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "First pending quote")
        let firstEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let firstPayload) = firstEvent else {
            Issue.record("Expected .pendingNote")
            return
        }

        // New source with edited title
        let firstDetail = try await env.coordinator.commitPendingCapture(
            firstPayload,
            sourceTitle: "  Custom New Title  ",
            note: "Initial note",
            tagNames: ["Swift", "Design"],
            didEditSourceTitle: true
        )
        #expect(firstDetail.highlight.quote == "First pending quote")
        #expect(firstDetail.highlight.note == "Initial note")
        #expect(Set(firstDetail.tags.map(\.name)) == Set(["Swift", "Design"]))
        #expect(firstDetail.source.title == "Custom New Title")
        #expect(try env.repo.fetchCounts().all == 1)

        // Dedup is active after commit even beyond 3 seconds
        env.advanceClock(by: 10.0)
        let dedupEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .duplicateSkipped = dedupEvent else {
            Issue.record("Expected .duplicateSkipped after commitPendingCapture")
            return
        }

        // Second capture from same existing source without editing title preserves custom title
        env.extractor.setText("Second pending quote")
        let secondEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let secondPayload) = secondEvent else {
            Issue.record("Expected second .pendingNote")
            return
        }
        let secondDetail = try await env.coordinator.commitPendingCapture(
            secondPayload,
            sourceTitle: "Custom New Title",
            note: "Second note",
            tagNames: [],
            didEditSourceTitle: false
        )
        #expect(secondDetail.source.id == firstDetail.source.id)
        #expect(secondDetail.source.title == "Custom New Title")

        // Third capture from same existing source WITH title edit renames existing source
        env.extractor.setText("Third pending quote")
        let thirdEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let thirdPayload) = thirdEvent else {
            Issue.record("Expected third .pendingNote")
            return
        }
        let thirdDetail = try await env.coordinator.commitPendingCapture(
            thirdPayload,
            sourceTitle: "Renamed Existing Source",
            note: "",
            tagNames: ["Renamed"],
            didEditSourceTitle: true
        )
        #expect(thirdDetail.source.id == firstDetail.source.id)
        #expect(thirdDetail.source.title == "Renamed Existing Source")
        let fetchedSources = try env.repo.fetchSourceSummaries()
        #expect(fetchedSources.count == 1)
        #expect(fetchedSources[0].source.title == "Renamed Existing Source")
        #expect(try env.repo.fetchCounts().all == 3)
    }

    @Test("commitPendingCapture throws without updating dedup state when saveCaptured fails")
    func commitPendingCaptureSaveFailureDoesNotPopulateDedupState() async throws {
        let env = try TestCaptureEnv(
            axTrusted: true,
            extractedText: "Fail on save",
            repositoryOverride: { base in
                FailingSaveRepository(inner: base, shouldFailSave: true)
            }
        )

        let event = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let payload) = event else {
            Issue.record("Expected .pendingNote")
            return
        }

        do {
            _ = try await env.coordinator.commitPendingCapture(
                payload,
                sourceTitle: payload.source.title,
                note: "Note",
                tagNames: [],
                didEditSourceTitle: false
            )
            Issue.record("Expected commitPendingCapture to throw when saveCaptured fails")
        } catch {
            #expect(error.localizedDescription.contains("Simulated disk full error"))
        }

        #expect(try env.repo.fetchCounts().all == 0)

        env.advanceClock(by: 0.5)
        let retryEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote = retryEvent else {
            Issue.record("Expected retry within 3s not to be deduped after saveCaptured failure")
            return
        }
    }

    @Test("commitPendingCapture updates dedup state and keeps saved highlight when renameSource fails")
    func commitPendingCaptureRenameFailureKeepsSavedHighlightAndUpdatesDedup() async throws {
        var wrapper: FailingSaveRepository?
        let env = try TestCaptureEnv(
            axTrusted: true,
            extractedText: "Seed quote",
            repositoryOverride: { base in
                let repo = FailingSaveRepository(inner: base, shouldFailSave: false, shouldFailRename: false)
                wrapper = repo
                return repo
            }
        )

        // Seed existing source first
        let seedEvent = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let seeded, .silent) = seedEvent else {
            Issue.record("Expected seed .saved")
            return
        }

        wrapper?.setShouldFailRename(true)
        env.advanceClock(by: 5.0)
        env.extractor.setText("Saved despite rename failure")

        let pendingEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .pendingNote(let payload) = pendingEvent else {
            Issue.record("Expected .pendingNote")
            return
        }

        do {
            _ = try await env.coordinator.commitPendingCapture(
                payload,
                sourceTitle: "Will Fail Rename",
                note: "Important note",
                tagNames: ["TagA"],
                didEditSourceTitle: true
            )
            Issue.record("Expected commitPendingCapture to throw when renameSource fails")
        } catch let error as PendingCaptureCommitError {
            switch error {
            case .sourceRenameFailed(let detail, let underlying):
                #expect(detail.highlight.quote == "Saved despite rename failure")
                #expect(detail.source.title == seeded.source.title)
                #expect(underlying.localizedDescription.contains("Simulated rename source error"))
                #expect(error.localizedDescription.contains("Simulated rename source error"))
            }
        } catch {
            Issue.record("Expected PendingCaptureCommitError.sourceRenameFailed, got \(error)")
        }

        // Highlight was persisted and original source title preserved
        #expect(try env.repo.fetchCounts().all == 2)
        let summaries = try env.repo.fetchSourceSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].source.title == seeded.source.title)

        // Highlight was persisted so persistent dedup detects it even beyond 3s
        env.advanceClock(by: 10.0)
        let duplicateEvent = await env.coordinator.handleCapture(mode: .withNote)
        guard case .duplicateSkipped = duplicateEvent else {
            Issue.record("Expected .duplicateSkipped when highlight was already persisted before renameSource failed")
            return
        }
    }
}

@Suite("AppSettings Persistence")
struct AppSettingsTests {
    @Test("AppSettings exposes exact defaults and persists changes across instances")
    func defaultsAndPersistence() throws {
        let suiteName = "com.justhighlights.tests.appsettings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let first = AppSettings(defaults: defaults)
        #expect(first.cleanPDFLineBreaks == true)
        #expect(first.showDockIcon == true)
        #expect(first.hasCompletedOnboarding == false)

        first.cleanPDFLineBreaks = false
        first.showDockIcon = false
        first.hasCompletedOnboarding = true

        let second = AppSettings(defaults: defaults)
        #expect(second.cleanPDFLineBreaks == false)
        #expect(second.showDockIcon == false)
        #expect(second.hasCompletedOnboarding == true)
    }

    @Test("AppSettings publishes objectWillChange only when values actually change")
    func observableObjectChangeNotifications() throws {
        let suiteName = "com.justhighlights.tests.appsettings.notify.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let settings = AppSettings(defaults: defaults)
        var notifications = 0
        let cancellable = settings.objectWillChange.sink {
            notifications += 1
        }
        defer { cancellable.cancel() }

        settings.cleanPDFLineBreaks = true // unchanged from default
        #expect(notifications == 0)

        settings.cleanPDFLineBreaks = false
        settings.showDockIcon = false
        settings.hasCompletedOnboarding = true
        #expect(notifications == 3)
    }
}
