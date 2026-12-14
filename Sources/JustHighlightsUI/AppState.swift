import AppKit
import CaptureCoordinator
import CaptureEngine
import CoreModel
import Foundation
import Storage
import SwiftUI

public enum NoticeMessage {
    public static let emptySelection = "未检测到选中文本"
    public static let duplicateSkipped = "该高亮已保存"
    public static let differentSourcesMergeRejected = "仅支持合并同一来源的高亮"
}

public struct HighlightFocusRequest: Equatable, Sendable {
    public let id: UUID
    public let highlightID: UUID

    public init(id: UUID = UUID(), highlightID: UUID) {
        self.id = id
        self.highlightID = highlightID
    }
}

@MainActor
public final class AppState: ObservableObject {
    public static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!

    public let repository: any HighlightRepository
    public let coordinator: CaptureCoordinator
    public let settings: AppSettings
    public let databaseURL: URL
    public let toastController: ToastPanelController
    public let quickNoteController: QuickNotePanelController

    @Published public private(set) var recentHighlights: [HighlightDetail] = []
    @Published public private(set) var isAccessibilityTrusted: Bool
    @Published public private(set) var libraryRevision: Int = 0
    @Published public private(set) var pendingHighlightFocus: HighlightFocusRequest?
    @Published public var shouldPresentOnboarding: Bool

    public var onRequestOnboarding: (() -> Void)?
    public var onOpenMainWindow: (() -> Void)?

    private let accessibility: any AccessibilityClient
    private let hotkeyService: any HotkeyServicing
    private var onboardingWindow: NSWindow?
    private var onboardingWindowDelegate: OnboardingWindowDelegate?
    private var hasStarted = false
    private let startupErrorMessage: String?
    private var pendingCaptureCommitTask: Task<Void, Never>?
    private var pendingCaptureCommitToken: UUID?

    public init(
        repository: any HighlightRepository,
        coordinator: CaptureCoordinator,
        settings: AppSettings,
        databaseURL: URL,
        accessibility: any AccessibilityClient = LiveAccessibilityClient(),
        hotkeyService: any HotkeyServicing = HotkeyService(),
        toastController: ToastPanelController? = nil,
        quickNoteController: QuickNotePanelController? = nil,
        startupErrorMessage: String? = nil
    ) {
        self.repository = repository
        self.coordinator = coordinator
        self.settings = settings
        self.databaseURL = databaseURL
        self.accessibility = accessibility
        self.hotkeyService = hotkeyService
        self.toastController = toastController ?? ToastPanelController()
        self.quickNoteController = quickNoteController ?? QuickNotePanelController()
        self.startupErrorMessage = startupErrorMessage
        self.isAccessibilityTrusted = accessibility.isTrusted()
        self.shouldPresentOnboarding = !settings.hasCompletedOnboarding

        loadRecentHighlights()
    }

    public static func makeLive() throws -> AppState {
        let databaseURL = try DatabaseManager.defaultDatabaseURL()
        let databaseManager = try DatabaseManager.openOnDisk(at: databaseURL)
        return makeConfigured(
            databaseManager: databaseManager,
            databaseURL: databaseURL,
            startupErrorMessage: nil
        )
    }

    public static func makeLiveOrFallback() -> AppState {
        do {
            return try makeLive()
        } catch {
            let fallbackURL = (try? DatabaseManager.defaultDatabaseURL())
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("library.sqlite")
            do {
                let inMemoryDB = try DatabaseManager.openInMemory()
                return makeConfigured(
                    databaseManager: inMemoryDB,
                    databaseURL: fallbackURL,
                    startupErrorMessage: "本地数据库打开失败，已临时切换至内存模式：\(error.localizedDescription)"
                )
            } catch {
                fatalError("Unable to initialize JustHighlights database: \(error)")
            }
        }
    }

    private static func makeConfigured(
        databaseManager: DatabaseManager,
        databaseURL: URL,
        startupErrorMessage: String?
    ) -> AppState {
        let repository = SQLiteHighlightRepository(dbWriter: databaseManager.dbWriter)
        let settings = AppSettings()
        let accessibility = LiveAccessibilityClient()
        let pasteboard = LivePasteboardClient()
        let keyPoster = LiveKeyEventPoster()
        let textExtractor = TextExtractor(
            ax: accessibility,
            pasteboard: pasteboard,
            keyPoster: keyPoster
        )
        let sourceResolver = SourceResolver.makeDefault(ax: accessibility)
        let coordinator = CaptureCoordinator(
            repository: repository,
            accessibility: accessibility,
            frontmostAppProvider: LiveFrontmostAppProvider(),
            textExtractor: textExtractor,
            sourceResolver: sourceResolver,
            settings: settings
        )

        return AppState(
            repository: repository,
            coordinator: coordinator,
            settings: settings,
            databaseURL: databaseURL,
            accessibility: accessibility,
            hotkeyService: HotkeyService(),
            startupErrorMessage: startupErrorMessage
        )
    }

    // MARK: - Lifecycle

    public func start() {
        guard !hasStarted else { return }
        hasStarted = true

        applyDockVisibility()
        refreshAccessibilityTrust()
        loadRecentHighlights()

        hotkeyService.register { [weak self] mode in
            Task { @MainActor [weak self] in
                await self?.triggerCapture(mode: mode)
            }
        }

        if let startupErrorMessage {
            toastController.showNotice(startupErrorMessage, isError: true)
        }

        if shouldPresentOnboarding {
            presentOnboarding()
        }
    }

    public func triggerCapture(mode: CaptureMode) async {
        let event = await coordinator.handleCapture(mode: mode)
        handleCaptureEvent(event)
    }

    @discardableResult
    public func handleApplicationReopen(hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows, let onOpenMainWindow else {
            return true
        }
        onOpenMainWindow()
        return false
    }

    // MARK: - Capture Event Handling

    public func handleCaptureEvent(_ event: CaptureEvent) {
        switch event {
        case .saved(let detail, mode: .silent):
            refreshLibraryState()
            toastController.showSaved(
                detail,
                onOpen: { [weak self] in
                    self?.openAndFocusHighlight(id: detail.id)
                },
                onAnnotate: { [weak self] in
                    self?.openQuickNote(for: detail)
                },
                onUndo: { [weak self] in
                    self?.undoCapturedHighlight(id: detail.id)
                }
            )

        case .saved(let detail, mode: .withNote):
            refreshLibraryState()
            openQuickNote(for: detail)

        case .pendingNote(let payload):
            openQuickNote(forPendingCapture: payload)

        case .duplicateSkipped:
            toastController.showNotice(NoticeMessage.duplicateSkipped, isError: false)

        case .inProgressIgnored:
            break

        case .emptySelection:
            toastController.showNotice(NoticeMessage.emptySelection, isError: true)

        case .missingAccessibilityPermission:
            isAccessibilityTrusted = false
            presentOnboarding()

        case .failure(let message):
            toastController.showNotice(message, isError: true)
        }
    }

    // MARK: - Library & Quick Note Actions

    public func openAndFocusHighlight(id: UUID) {
        pendingHighlightFocus = HighlightFocusRequest(highlightID: id)
        onOpenMainWindow?()
    }

    public func consumePendingHighlightFocus(id requestID: UUID) {
        guard pendingHighlightFocus?.id == requestID else { return }
        pendingHighlightFocus = nil
    }

    public func refreshLibraryState() {
        loadRecentHighlights()
        libraryRevision += 1
    }

    public func openQuickNote(for detail: HighlightDetail) {
        toastController.dismiss()
        let latestDetail = (try? repository.fetchHighlight(id: detail.id)) ?? detail
        let availableTags = (try? repository.fetchTagSummaries().map(\.tag)) ?? []

        quickNoteController.present(
            for: latestDetail,
            availableTags: availableTags
        ) { [weak self] title, note, tagNames, mode in
            self?.saveQuickNote(
                for: latestDetail,
                newTitle: title,
                note: note,
                tagNames: tagNames,
                openAfterSave: mode == .saveAndOpen
            )
        }
    }

    public func openQuickNote(forPendingCapture payload: CapturedPayload) {
        toastController.dismiss()
        let initialSourceTitle = (try? repository.fetchSourceSummaries())?
            .first(where: { $0.source.canonicalKey == payload.source.canonicalKey })?
            .source.title ?? payload.source.title
        let availableTags = (try? repository.fetchTagSummaries().map(\.tag)) ?? []

        quickNoteController.presentPendingCapture(
            payload,
            initialSourceTitle: initialSourceTitle,
            availableTags: availableTags
        ) { [weak self] title, note, tagNames, mode in
            self?.commitPendingQuickNote(
                payload: payload,
                initialSourceTitle: initialSourceTitle,
                newTitle: title,
                note: note,
                tagNames: tagNames,
                openAfterSave: mode == .saveAndOpen
            )
        }
    }

    internal func waitForPendingCaptureCommit() async {
        await pendingCaptureCommitTask?.value
    }

    public func undoCapturedHighlight(id: UUID) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.undoCapturedHighlight(id: id)
                self.refreshLibraryState()
            } catch {
                self.toastController.showNotice(error.localizedDescription, isError: true)
            }
        }
    }

    public func copyQuoteToPasteboard(_ quote: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(quote, forType: .string)
    }

    // MARK: - App Preferences, Permissions & Onboarding

    public func applyDockVisibility() {
        guard let app = NSApp else { return }
        let targetPolicy: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        if app.activationPolicy() != targetPolicy {
            app.setActivationPolicy(targetPolicy)
        }
    }

    @discardableResult
    public func refreshAccessibilityTrust() -> Bool {
        let trusted = accessibility.isTrusted()
        if isAccessibilityTrusted != trusted {
            isAccessibilityTrusted = trusted
        }
        return trusted
    }

    public func openAccessibilitySettings() {
        NSWorkspace.shared.open(Self.accessibilitySettingsURL)
    }

    public func revealDatabaseInFinder() {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: databaseURL.path(percentEncoded: false)) {
            NSWorkspace.shared.activateFileViewerSelecting([databaseURL])
        } else {
            let parentDirectory = databaseURL.deletingLastPathComponent()
            try? fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(parentDirectory)
        }
    }

    public func presentOnboarding() {
        shouldPresentOnboarding = true
        onRequestOnboarding?()

        guard NSApp != nil else { return }

        let onboardingView = OnboardingView(
            appState: self,
            onDismiss: { [weak self] in
                self?.dismissOnboardingWindow()
            }
        )

        if let existing = onboardingWindow {
            existing.contentView = NSHostingView(rootView: onboardingView)
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let windowDelegate = OnboardingWindowDelegate { [weak self] in
            self?.handleOnboardingWindowClosed()
        }
        window.title = "欢迎使用 JustHighlights"
        window.isReleasedWhenClosed = false
        window.delegate = windowDelegate
        window.center()
        window.contentView = NSHostingView(rootView: onboardingView)
        onboardingWindowDelegate = windowDelegate
        onboardingWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    public func completeOnboarding() {
        settings.hasCompletedOnboarding = true
        shouldPresentOnboarding = false
        dismissOnboardingWindow()
    }

    public func dismissOnboardingWindow() {
        shouldPresentOnboarding = false
        onboardingWindow?.orderOut(nil)
        onboardingWindow?.contentView = nil
    }

    private func handleOnboardingWindowClosed() {
        shouldPresentOnboarding = false
        onboardingWindow?.contentView = nil
    }

    // MARK: - Internal Helpers

    private func loadRecentHighlights() {
        recentHighlights = (try? repository.fetchRecentHighlights(limit: 5)) ?? []
    }

    private func saveQuickNote(
        for detail: HighlightDetail,
        newTitle: String,
        note: String,
        tagNames: [String],
        openAfterSave: Bool
    ) {
        do {
            let latest = try repository.fetchHighlight(id: detail.id) ?? detail
            _ = try repository.updateHighlight(
                id: latest.id,
                quote: latest.highlight.quote,
                note: note,
                tagNames: tagNames
            )

            var renameError: Error?
            let trimmedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty && trimmedTitle != latest.source.title {
                do {
                    try repository.renameSource(id: latest.source.id, newTitle: trimmedTitle)
                } catch {
                    renameError = error
                }
            }

            refreshLibraryState()
            if openAfterSave {
                openAndFocusHighlight(id: latest.id)
            }
            if let renameError {
                toastController.showNotice(renameError.localizedDescription, isError: true)
            }
        } catch {
            toastController.showNotice(error.localizedDescription, isError: true)
        }
    }

    private func commitPendingQuickNote(
        payload: CapturedPayload,
        initialSourceTitle: String,
        newTitle: String,
        note: String,
        tagNames: [String],
        openAfterSave: Bool
    ) {
        let trimmedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedInitialTitle = initialSourceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let didEditSourceTitle = !trimmedTitle.isEmpty && trimmedTitle != normalizedInitialTitle
        let token = UUID()
        pendingCaptureCommitToken = token
        let previousTask = pendingCaptureCommitTask

        let task = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self else { return }
            defer {
                if self.pendingCaptureCommitToken == token {
                    self.pendingCaptureCommitTask = nil
                    self.pendingCaptureCommitToken = nil
                }
            }
            do {
                let saved = try await self.coordinator.commitPendingCapture(
                    payload,
                    sourceTitle: trimmedTitle,
                    note: note,
                    tagNames: tagNames,
                    didEditSourceTitle: didEditSourceTitle
                )
                self.refreshLibraryState()
                if openAfterSave {
                    self.openAndFocusHighlight(id: saved.id)
                }
            } catch let error as PendingCaptureCommitError {
                switch error {
                case .sourceRenameFailed(let detail, _):
                    self.refreshLibraryState()
                    if openAfterSave {
                        self.openAndFocusHighlight(id: detail.id)
                    }
                    self.toastController.showNotice(error.localizedDescription, isError: true)
                }
            } catch {
                self.toastController.showNotice(error.localizedDescription, isError: true)
            }
        }
        pendingCaptureCommitTask = task
    }
}

@MainActor
private final class OnboardingWindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init()
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
