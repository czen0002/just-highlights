import AppKit
import AppLocalization
import CaptureEngine
import CoreModel
import KeyboardShortcuts
import os
import SwiftUI

public enum QuickNoteSaveMode: Equatable, Sendable {
    case saveOnly
    case saveAndOpen
}

internal enum QuickNoteKeyAction: Equatable, Sendable {
    case cancel
    case saveOnly
    case saveAndOpen
}

private final class QuickNotePanel: NSPanel {
    var onSaveShortcut: (() -> Void)?
    var onSaveAndOpenShortcut: (() -> Void)?
    var onCancelShortcut: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = L10n.QuickNote.windowTitle()
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        minSize = NSSize(width: 1, height: 1)
        maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancelShortcut?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            let hasMarkedText = (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 53 && flags.isEmpty && hasMarkedText {
                return false
            }
            if let action = QuickNotePanelController.resolveKeyAction(
                keyCode: event.keyCode,
                modifierFlags: event.modifierFlags,
                hasMarkedText: hasMarkedText
            ) {
                switch action {
                case .cancel:
                    onCancelShortcut?()
                case .saveOnly:
                    makeFirstResponder(nil)
                    onSaveShortcut?()
                case .saveAndOpen:
                    makeFirstResponder(nil)
                    onSaveAndOpenShortcut?()
                }
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
internal final class QuickNoteDraft: ObservableObject {
    @Published var sourceTitle: String
    @Published var note: String
    @Published var tagInput = ""
    @Published var selectedTags: [String]
    @Published var isQuoteExpanded = false

    let quote: String
    let sourceKind: SourceKind
    let originalSourceTitle: String
    let availableTags: [Tag]

    init(detail: HighlightDetail, availableTags: [Tag]) {
        self.sourceTitle = detail.source.title
        self.originalSourceTitle = detail.source.title
        self.note = detail.highlight.note
        self.selectedTags = detail.tags.map(\.name)
        self.quote = detail.highlight.quote
        self.sourceKind = detail.source.kind
        self.availableTags = availableTags
    }

    init(payload: CapturedPayload, initialSourceTitle: String, availableTags: [Tag]) {
        self.sourceTitle = initialSourceTitle
        self.originalSourceTitle = initialSourceTitle
        self.note = ""
        self.selectedTags = []
        self.quote = payload.quote
        self.sourceKind = payload.source.kind
        self.availableTags = availableTags
    }

    var unselectedAvailableTags: [Tag] {
        let selectedNormalized = Set(selectedTags.compactMap { Tag.normalize($0)?.normalized })
        return availableTags.filter { !selectedNormalized.contains($0.normalizedName) }
    }

    func commitPendingTagInput() {
        let separators = CharacterSet(charactersIn: ",，\n")
        let pieces = tagInput.components(separatedBy: separators)
        for piece in pieces {
            addTag(piece)
        }
        tagInput = ""
    }

    func addTag(_ raw: String) {
        guard let normalized = Tag.normalize(raw) else { return }
        let exists = selectedTags.contains { existing in
            Tag.normalize(existing)?.normalized == normalized.normalized
        }
        guard !exists else { return }
        selectedTags.append(normalized.name)
    }

    func removeTag(_ name: String) {
        guard let target = Tag.normalize(name)?.normalized else { return }
        selectedTags.removeAll { Tag.normalize($0)?.normalized == target }
    }

    func finalizedPayload() -> (title: String, note: String, tags: [String]) {
        commitPendingTagInput()
        let trimmedTitle = sourceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? originalSourceTitle : trimmedTitle
        return (title: finalTitle, note: note, tags: selectedTags)
    }
}

@MainActor
public final class QuickNotePanelController: NSObject, NSWindowDelegate {
    internal static let panelWidth: CGFloat = 512
    internal static let defaultPanelHeight: CGFloat = 448
    internal static let minPanelHeight: CGFloat = 420
    internal static let maxPanelHeight: CGFloat = 580

    private static let screenMargin: CGFloat = 24
    private static let fallbackCaptureWithNoteShortcut = "⌥⇧N"

    internal static func resolvedCaptureWithNoteShortcutDisplay(
        shortcut: KeyboardShortcuts.Shortcut? = KeyboardShortcuts.getShortcut(for: .captureWithNote)
    ) -> String {
        guard let shortcut else {
            return fallbackCaptureWithNoteShortcut
        }
        let text = shortcut.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallbackCaptureWithNoteShortcut : text
    }

    internal static func clampedPanelFrame(
        for desiredSize: NSSize,
        in visibleFrame: NSRect,
        existingFrame: NSRect? = nil
    ) -> NSRect {
        let horizontalMargin = floor(min(screenMargin, max(0, visibleFrame.width * 0.05)))
        let verticalMargin = floor(min(screenMargin, max(0, visibleFrame.height * 0.05)))
        let maxAvailableWidth = max(1, floor(visibleFrame.width - horizontalMargin * 2))
        let maxAvailableHeight = max(1, floor(visibleFrame.height - verticalMargin * 2))

        let width = min(round(max(1, desiredSize.width)), maxAvailableWidth)
        let clampedDesiredHeight = min(max(round(desiredSize.height), minPanelHeight), maxPanelHeight)
        let height = min(clampedDesiredHeight, maxAvailableHeight)

        let rawOriginX: CGFloat
        let rawOriginY: CGFloat
        if let existingFrame {
            rawOriginX = existingFrame.midX - width / 2
            rawOriginY = existingFrame.maxY - height
        } else {
            rawOriginX = visibleFrame.midX - width / 2
            rawOriginY = visibleFrame.midY - height / 2 + 40
        }

        let minX = visibleFrame.minX + horizontalMargin
        let maxX = max(minX, visibleFrame.maxX - width - horizontalMargin)
        let minY = visibleFrame.minY + verticalMargin
        let maxY = max(minY, visibleFrame.maxY - height - verticalMargin)

        let originX = min(max(round(rawOriginX), minX), maxX)
        let originY = min(max(round(rawOriginY), minY), maxY)

        return NSRect(x: originX, y: originY, width: width, height: height)
    }

    internal static func resolveKeyAction(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        hasMarkedText: Bool
    ) -> QuickNoteKeyAction? {
        let flags = modifierFlags.intersection([.command, .option, .control, .shift])
        if keyCode == 53 && flags.isEmpty {
            return hasMarkedText ? nil : .cancel
        }
        if (keyCode == 36 || keyCode == 76) && flags == .command {
            return .saveOnly
        }
        if (keyCode == 36 || keyCode == 76) && flags == [.command, .shift] {
            return .saveAndOpen
        }
        return nil
    }

    private var panel: QuickNotePanel?
    private var draft: QuickNoteDraft?
    private var onSaveHandler: ((_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void)?
    private var didFinish = false
    private var presentationToken = UUID()

    internal var visibleFrameProvider: ((NSPanel) -> NSRect)?

    internal var currentPanel: NSPanel? {
        panel
    }

    public override init() {
        super.init()
    }

    public func present(
        for detail: HighlightDetail,
        availableTags: [Tag],
        onSave: @escaping (_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void
    ) {
        let newDraft = QuickNoteDraft(detail: detail, availableTags: availableTags)
        presentDraft(newDraft, onSave: onSave)
    }

    public func presentPendingCapture(
        _ payload: CapturedPayload,
        initialSourceTitle: String,
        availableTags: [Tag],
        onSave: @escaping (_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void
    ) {
        let newDraft = QuickNoteDraft(
            payload: payload,
            initialSourceTitle: initialSourceTitle,
            availableTags: availableTags
        )
        presentDraft(newDraft, onSave: onSave)
    }

    public func dismiss() {
        guard !didFinish else {
            panel?.orderOut(nil)
            panel?.contentView = nil
            return
        }
        didFinish = true
        onSaveHandler = nil
        draft = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    public func windowWillClose(_ notification: Notification) {
        didFinish = true
        onSaveHandler = nil
        draft = nil
        panel?.contentView = nil
    }

    internal var isPresented: Bool {
        !didFinish && draft != nil
    }

    internal var currentSourceTitle: String? {
        draft?.sourceTitle
    }

    internal var currentQuote: String? {
        draft?.quote
    }

    internal var isQuoteExpanded: Bool {
        draft?.isQuoteExpanded ?? false
    }

    internal func updateDraft(
        sourceTitle: String? = nil,
        note: String? = nil,
        selectedTags: [String]? = nil,
        tagInput: String? = nil
    ) {
        guard !didFinish, let draft else { return }
        if let sourceTitle {
            draft.sourceTitle = sourceTitle
        }
        if let note {
            draft.note = note
        }
        if let selectedTags {
            draft.selectedTags = selectedTags
        }
        if let tagInput {
            draft.tagInput = tagInput
        }
    }

    internal func performSaveAction() {
        commitSave(mode: .saveOnly)
    }

    internal func performSaveAndOpenAction() {
        commitSave(mode: .saveAndOpen)
    }

    // MARK: - Private Helpers

    private func presentDraft(
        _ newDraft: QuickNoteDraft,
        onSave: @escaping (_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void
    ) {
        let token = UUID()
        presentationToken = token
        draft = newDraft
        onSaveHandler = onSave
        didFinish = false

        guard NSApp != nil else { return }

        let language = AppLocalization.activeLanguage
        let targetPanel = ensurePanel()
        targetPanel.title = L10n.QuickNote.windowTitle(language: language)
        targetPanel.onSaveShortcut = { [weak self] in
            self?.commitSave(mode: .saveOnly)
        }
        targetPanel.onSaveAndOpenShortcut = { [weak self] in
            self?.commitSave(mode: .saveAndOpen)
        }
        targetPanel.onCancelShortcut = { [weak self] in
            self?.dismiss()
        }

        let rootView = QuickNoteContentView(
            draft: newDraft,
            shortcutText: Self.resolvedCaptureWithNoteShortcutDisplay(),
            onSave: { [weak self] in
                self?.commitSave(mode: .saveOnly)
            },
            onSaveAndOpen: { [weak self] in
                self?.commitSave(mode: .saveAndOpen)
            },
            onCancel: { [weak self] in
                self?.dismiss()
            },
            onPreferredHeightChange: { [weak self] desiredHeight in
                guard let controller = self else { return }
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated {
                        guard controller.presentationToken == token else { return }
                        controller.resizePanel(toDesiredHeight: desiredHeight, animated: true)
                    }
                }
            }
        )
        .environment(\.appLanguage, language)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.frame = NSRect(
            origin: .zero,
            size: NSSize(width: Self.panelWidth, height: 2000)
        )
        hostingView.layoutSubtreeIfNeeded()
        let fittedHeight = ceil(hostingView.fittingSize.height)
        hostingView.sizingOptions = []

        let desiredSize = NSSize(
            width: Self.panelWidth,
            height: max(Self.defaultPanelHeight, fittedHeight)
        )
        let visibleFrame = currentVisibleFrame(for: targetPanel)
        let frame = Self.clampedPanelFrame(for: desiredSize, in: visibleFrame)
        targetPanel.minSize = NSSize(width: 1, height: 1)
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
        targetPanel.contentView = hostingView
        targetPanel.setFrame(frame, display: true)
        targetPanel.invalidateShadow()

        NSApp?.activate(ignoringOtherApps: true)
        targetPanel.makeKeyAndOrderFront(nil)
    }

    private func resizePanel(toDesiredHeight desiredHeight: CGFloat, animated: Bool) {
        guard !didFinish, let panel else { return }
        let desiredSize = NSSize(
            width: Self.panelWidth,
            height: max(Self.defaultPanelHeight, ceil(desiredHeight))
        )
        let visibleFrame = currentVisibleFrame(for: panel)
        let nextFrame = Self.clampedPanelFrame(
            for: desiredSize,
            in: visibleFrame,
            existingFrame: panel.frame
        )
        guard abs(nextFrame.height - panel.frame.height) > 0.5
            || abs(nextFrame.origin.y - panel.frame.origin.y) > 0.5
            || abs(nextFrame.origin.x - panel.frame.origin.x) > 0.5 else {
            return
        }
        panel.setFrame(nextFrame, display: true, animate: animated)
        panel.invalidateShadow()
    }

    private func commitSave(mode: QuickNoteSaveMode) {
        guard !didFinish, let draft else { return }
        panel?.makeFirstResponder(nil)
        didFinish = true
        let payload = draft.finalizedPayload()
        let handler = onSaveHandler
        onSaveHandler = nil
        self.draft = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        handler?(payload.title, payload.note, payload.tags, mode)
    }

    private func ensurePanel() -> QuickNotePanel {
        if let panel {
            return panel
        }
        let created = QuickNotePanel(
            contentRect: NSRect(
                origin: .zero,
                size: NSSize(width: Self.panelWidth, height: Self.defaultPanelHeight)
            )
        )
        created.delegate = self
        panel = created
        return created
    }

    private func currentVisibleFrame(for panel: NSPanel) -> NSRect {
        if let visibleFrameProvider {
            return visibleFrameProvider(panel)
        }
        return (panel.isVisible ? panel.screen?.visibleFrame : nil)
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    }
}

// MARK: - SwiftUI Content View

private struct QuickNoteHeightReporterLayout: Layout {
    let minExpectedWidth: CGFloat
    let onMeasure: @Sendable (CGFloat) -> Void

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(proposal)
        if size.width >= minExpectedWidth && size.height > 0 {
            onMeasure(size.height)
        }
        return size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        subviews.first?.place(
            at: bounds.origin,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

private final class QuickNoteHeightTracker: Sendable {
    private struct Measurements {
        var header: CGFloat = 0
        var body: CGFloat = 0
        var footer: CGFloat = 0
        var lastReportedTotal: CGFloat = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: Measurements())

    func update(
        header: CGFloat? = nil,
        body: CGFloat? = nil,
        footer: CGFloat? = nil
    ) -> CGFloat? {
        state.withLock { measurements in
            if let header, header > 0 {
                measurements.header = header
            }
            if let body, body > 0 {
                measurements.body = body
            }
            if let footer, footer > 0 {
                measurements.footer = footer
            }
            guard measurements.header > 0, measurements.body > 0, measurements.footer > 0 else {
                return nil
            }
            let total = measurements.header
                + measurements.body
                + measurements.footer
                + SageBorder.hairline * 2
            guard abs(total - measurements.lastReportedTotal) > 0.5 else {
                return nil
            }
            measurements.lastReportedTotal = total
            return total
        }
    }
}

internal struct QuickNoteContentView: View {
    private static let expandedQuoteMaxHeight: CGFloat = 148
    private static let shortcutDidChangeNotification = Notification.Name(
        "KeyboardShortcuts_shortcutByNameDidChange"
    )

    @ObservedObject var draft: QuickNoteDraft
    let onSave: () -> Void
    let onSaveAndOpen: () -> Void
    let onCancel: () -> Void
    let onPreferredHeightChange: (@Sendable (CGFloat) -> Void)?

    @Environment(\.appLanguage) private var language
    @FocusState private var focusedField: FocusField?
    @State private var shortcutText: String
    @State private var heightTracker = QuickNoteHeightTracker()

    private enum FocusField: Hashable {
        case sourceTitle
        case note
        case tagInput
    }

    @MainActor
    init(
        draft: QuickNoteDraft,
        shortcutText: String? = nil,
        initialQuoteExpanded: Bool = false,
        onSave: @escaping () -> Void,
        onSaveAndOpen: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onPreferredHeightChange: (@Sendable (CGFloat) -> Void)? = nil
    ) {
        self.draft = draft
        self.onSave = onSave
        self.onSaveAndOpen = onSaveAndOpen
        self.onCancel = onCancel
        self.onPreferredHeightChange = onPreferredHeightChange
        draft.isQuoteExpanded = initialQuoteExpanded
        _shortcutText = State(
            initialValue: shortcutText ?? QuickNotePanelController.resolvedCaptureWithNoteShortcutDisplay()
        )
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: SageRadius.lg, style: .continuous)
        let tracker = heightTracker
        let callback = onPreferredHeightChange
        let expectedWidth = QuickNotePanelController.panelWidth - 1

        VStack(alignment: .leading, spacing: 0) {
            QuickNoteHeightReporterLayout(
                minExpectedWidth: 1,
                onMeasure: { newHeight in
                    if let total = tracker.update(header: newHeight) {
                        callback?(total)
                    }
                }
            ) {
                headerSection
            }

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            middleBodyContainer(
                tracker: tracker,
                callback: callback,
                expectedWidth: expectedWidth
            )

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            QuickNoteHeightReporterLayout(
                minExpectedWidth: 1,
                onMeasure: { newHeight in
                    if let total = tracker.update(footer: newHeight) {
                        callback?(total)
                    }
                }
            ) {
                footerSection
            }
        }
        .frame(width: QuickNotePanelController.panelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(cardShape.fill(SageColors.surface))
        .clipShape(cardShape)
        .overlay(
            cardShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
        )
        .ignoresSafeArea()
        .onAppear {
            DispatchQueue.main.async {
                focusedField = .note
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: Self.shortcutDidChangeNotification)
        ) { _ in
            shortcutText = QuickNotePanelController.resolvedCaptureWithNoteShortcutDisplay()
        }
    }

    // MARK: - Sections

    private func middleBodyContainer(
        tracker: QuickNoteHeightTracker,
        callback: (@Sendable (CGFloat) -> Void)?,
        expectedWidth: CGFloat
    ) -> some View {
        let measuredBody = QuickNoteHeightReporterLayout(
            minExpectedWidth: expectedWidth,
            onMeasure: { newHeight in
                if let total = tracker.update(body: newHeight) {
                    callback?(total)
                }
            }
        ) {
            bodyFields
                .fixedSize(horizontal: false, vertical: true)
        }

        return ViewThatFits(in: .vertical) {
            measuredBody

            ScrollView(.vertical, showsIndicators: true) {
                measuredBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(SageColors.surface)
    }

    private var bodyFields: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
            sourceTitleSection
            capturedPassageSection
            noteSection
            tagsSection
        }
        .padding(SageSpacing.gutterXL)
        .frame(width: QuickNotePanelController.panelWidth, alignment: .leading)
    }

    private var headerSection: some View {
        let closeShape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

        return HStack(spacing: SageSpacing.gutterSM) {
            RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                .fill(SageColors.primary)
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SageColors.onPrimary)
                }

            Text(L10n.QuickNote.windowTitle(language: language))
                .sageText(.titleMd, color: SageColors.onSurface)
                .lineLimit(1)

            SageShortcutBadge(shortcutText)

            Spacer(minLength: SageSpacing.gutterSM)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(SageIconButtonStyle(size: 32))
            .background(closeShape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                closeShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
            )
            .help(Text(verbatim: L10n.App.close(language: language)))
            .accessibilityLabel(Text(verbatim: L10n.App.close(language: language)))
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .padding(.vertical, SageSpacing.gutterMD)
        .background(SageColors.surfaceContainerLow)
    }

    private var sourceTitleSection: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .sourceTitle

        return VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            SageSectionHeader(L10n.QuickNote.sourceTitleLabel(language: language))

            HStack(spacing: SageSpacing.gutterSM) {
                Image(systemName: draft.sourceKind.panelIconName)
                    .font(.system(size: 14))
                    .foregroundStyle(isFocused ? SageColors.primary : SageColors.onSurfaceVariant)

                TextField(
                    L10n.QuickNote.sourceTitlePlaceholder(language: language),
                    text: $draft.sourceTitle,
                    prompt: Text(L10n.QuickNote.sourceTitlePlaceholder(language: language))
                        .font(SageTypography.font(for: .bodyMd))
                        .foregroundStyle(SageColors.onSurfaceVariant.opacity(0.75))
                )
                .textFieldStyle(.plain)
                .sageText(.bodyMd, color: SageColors.onSurface)
                .focused($focusedField, equals: .sourceTitle)
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .background(shape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                shape.strokeBorder(
                    isFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isFocused)
        }
    }

    private var capturedPassageSection: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: SageSpacing.gutterSM) {
                SageSectionHeader(L10n.Inspector.quoteTitle(language: language))

                Spacer(minLength: SageSpacing.gutterSM)

                Button {
                    withAnimation(SageMotion.stateChange) {
                        draft.isQuoteExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: SageSpacing.gutterXS) {
                        Text(
                            draft.isQuoteExpanded
                                ? L10n.QuickNote.quoteCollapse(language: language)
                                : L10n.QuickNote.quoteShowFull(language: language)
                        )
                        .sageText(.labelSm, color: SageColors.primary)

                        Image(systemName: draft.isQuoteExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(SageColors.primary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quick-note-toggle-quote")
            }

            if draft.isQuoteExpanded {
                ViewThatFits(in: .vertical) {
                    Text(expandedQuote)
                        .sageText(.quoteMd, color: SageColors.onSurface)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)

                    ScrollView(.vertical, showsIndicators: true) {
                        Text(expandedQuote)
                            .sageText(.quoteMd, color: SageColors.onSurface)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, SageTextStyle.quoteMd.cjkTopOverflowInset)
                    }
                    .frame(height: Self.expandedQuoteMaxHeight)
                }
                .frame(maxHeight: Self.expandedQuoteMaxHeight)
            } else {
                Text(collapsedQuote)
                    .sageText(.quoteMd, color: SageColors.onSurface)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SageSpacing.gutterMD)
        .background(shape.fill(SageColors.surfaceContainerLow))
        .overlay(
            shape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
        )
    }

    private var noteSection: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .note

        return VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            SageSectionHeader(L10n.Inspector.noteTitle(language: language))

            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.note)
                    .font(SageTypography.font(for: .bodyMd))
                    .foregroundStyle(SageColors.onSurface)
                    .lineSpacing(SageTextStyle.bodyMd.lineSpacing)
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .note)
                    .frame(height: 76)
                    .padding(SageSpacing.gutterMD)

                if draft.note.isEmpty {
                    Text(L10n.QuickNote.notePlaceholder(language: language))
                        .sageText(.bodyMd, color: SageColors.onSurfaceVariant.opacity(0.65))
                        .padding(.horizontal, SageSpacing.gutterMD + 5)
                        .padding(.vertical, SageSpacing.gutterMD + 1)
                        .allowsHitTesting(false)
                }
            }
            .background(shape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                shape.strokeBorder(
                    isFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isFocused)
        }
    }

    private var tagsSection: some View {
        let isInputFocused = focusedField == .tagInput

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageFlowLayout(
                horizontalSpacing: SageSpacing.gutterSM,
                verticalSpacing: SageSpacing.gutterSM
            ) {
                ForEach(draft.selectedTags, id: \.self) { tagName in
                    SageTagChip(
                        name: tagName,
                        onRemove: {
                            draft.removeTag(tagName)
                        }
                    )
                }

                TextField(
                    L10n.QuickNote.tagsPlaceholder(language: language),
                    text: $draft.tagInput,
                    prompt: Text(L10n.QuickNote.tagsPlaceholder(language: language))
                        .font(SageTypography.font(for: .labelMd))
                        .foregroundStyle(SageColors.onSurfaceVariant.opacity(0.75))
                )
                .textFieldStyle(.plain)
                .sageText(.labelMd, color: SageColors.onSurface)
                .focused($focusedField, equals: .tagInput)
                .frame(minWidth: 108, idealWidth: 132, maxWidth: 180)
                .padding(.horizontal, SageSpacing.gutterMD)
                .padding(.vertical, SageSpacing.gutterXS)
                .background(Capsule().fill(SageColors.surfaceContainerLowest))
                .overlay(
                    Capsule().strokeBorder(
                        isInputFocused ? SageColors.primary : SageColors.outlineVariant,
                        lineWidth: SageBorder.hairline
                    )
                )
                .animation(SageMotion.stateChange, value: isInputFocused)
                .onSubmit {
                    draft.commitPendingTagInput()
                }
                .onChange(of: draft.tagInput) { _, newValue in
                    if newValue.contains(",") || newValue.contains("，") {
                        draft.commitPendingTagInput()
                    }
                }
            }

            if !draft.unselectedAvailableTags.isEmpty {
                SageFlowLayout(
                    horizontalSpacing: SageSpacing.gutterXS,
                    verticalSpacing: SageSpacing.gutterXS
                ) {
                    Text(L10n.QuickEdit.tagsSuggestedLabel(language: language))
                        .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                        .padding(.trailing, SageSpacing.gutterXS)

                    ForEach(draft.unselectedAvailableTags.prefix(8)) { tag in
                        SageSuggestionChip(name: tag.name) {
                            draft.addTag(tag.name)
                        }
                    }
                }
            }
        }
    }

    private var footerSection: some View {
        HStack(spacing: SageSpacing.gutterMD) {
            Button(action: onCancel) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Text(L10n.App.cancel(language: language))
                    Text("Esc")
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                }
            }
            .buttonStyle(SageSecondaryButtonStyle())

            Spacer(minLength: SageSpacing.gutterSM)

            HStack(spacing: SageSpacing.gutterSM) {
                Button(action: onSaveAndOpen) {
                    HStack(spacing: SageSpacing.gutterSM) {
                        Text(L10n.QuickNote.saveAndViewButton(language: language))
                        Text("⇧⌘↩")
                            .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                    }
                }
                .buttonStyle(SageSecondaryButtonStyle())
                .help(L10n.QuickNote.saveAndViewHelp(language: language))

                Button(action: onSave) {
                    HStack(spacing: SageSpacing.gutterSM) {
                        Text(L10n.App.save(language: language))
                        Text("⌘↩")
                            .sageText(.monoSm, color: SageColors.onPrimary.opacity(0.8))
                    }
                }
                .buttonStyle(SagePrimaryButtonStyle())
            }
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .padding(.vertical, SageSpacing.gutterMD)
        .background(SageColors.surfaceContainerLow)
    }

    private var collapsedQuote: String {
        draft.quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private var expandedQuote: String {
        draft.quote.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
