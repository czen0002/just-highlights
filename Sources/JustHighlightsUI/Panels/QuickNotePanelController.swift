import AppKit
import AppLocalization
import CoreModel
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
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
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
private final class QuickNoteDraft: ObservableObject {
    @Published var sourceTitle: String
    @Published var note: String
    @Published var tagInput = ""
    @Published var selectedTags: [String]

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
    private static let panelSize = NSSize(width: 490, height: 280)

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
            onSave: { [weak self] in
                self?.commitSave(mode: .saveOnly)
            },
            onSaveAndOpen: { [weak self] in
                self?.commitSave(mode: .saveAndOpen)
            },
            onCancel: { [weak self] in
                self?.dismiss()
            }
        )
        .environment(\.appLanguage, language)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: Self.panelSize)
        targetPanel.contentView = hostingView
        targetPanel.setContentSize(Self.panelSize)
        positionPanel(targetPanel)

        NSApp?.activate(ignoringOtherApps: true)
        targetPanel.makeKeyAndOrderFront(nil)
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
            contentRect: NSRect(origin: .zero, size: Self.panelSize)
        )
        created.delegate = self
        panel = created
        return created
    }

    private func positionPanel(_ panel: NSPanel) {
        let visibleFrame = NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let size = panel.frame.size
        let originX = visibleFrame.midX - size.width / 2
        let originY = visibleFrame.midY - size.height / 2 + 40
        let clampedY = min(max(originY, visibleFrame.minY + 24), visibleFrame.maxY - size.height - 24)
        panel.setFrameOrigin(NSPoint(x: round(originX), y: round(clampedY)))
    }
}

// MARK: - SwiftUI Content View

private struct QuickNoteContentView: View {
    @ObservedObject var draft: QuickNoteDraft
    let onSave: () -> Void
    let onSaveAndOpen: () -> Void
    let onCancel: () -> Void

    @Environment(\.appLanguage) private var language
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sourceTitleRow
            quotePreviewRow
            noteEditor
            tagsSection
            footerRow
        }
        .padding(.horizontal, 14)
        .padding(.top, 26)
        .padding(.bottom, 12)
        .frame(width: 490, height: 280)
        .onAppear {
            DispatchQueue.main.async {
                isNoteFocused = true
            }
        }
    }

    private var sourceTitleRow: some View {
        HStack(spacing: 6) {
            Image(systemName: sourceIconName)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField(L10n.QuickNote.sourceTitlePlaceholder(language: language), text: $draft.sourceTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var quotePreviewRow: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color.orange)
                .frame(width: 3)

            Text(collapsedQuote)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var noteEditor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $draft.note)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .focused($isNoteFocused)
                .padding(6)

            if draft.note.isEmpty {
                Text(L10n.QuickNote.notePlaceholder(language: language))
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "number")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(draft.selectedTags, id: \.self) { tagName in
                            HStack(spacing: 3) {
                                Text("#\(tagName)")
                                    .font(.system(size: 11))
                                Button {
                                    draft.removeTag(tagName)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                        }

                        TextField(L10n.QuickNote.tagsPlaceholder(language: language), text: $draft.tagInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .frame(minWidth: 72)
                            .onSubmit {
                                draft.commitPendingTagInput()
                            }
                            .onChange(of: draft.tagInput) { _, newValue in
                                if newValue.contains(",") || newValue.contains("，") {
                                    draft.commitPendingTagInput()
                                }
                            }
                    }
                }
            }

            if !draft.unselectedAvailableTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(draft.unselectedAvailableTags.prefix(8)) { tag in
                            Button {
                                draft.addTag(tag.name)
                            } label: {
                                Text("+#\(tag.name)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var footerRow: some View {
        HStack {
            Text(L10n.QuickNote.footerHint(language: language))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Spacer()

            Button(L10n.App.cancel(language: language), action: onCancel)
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button(L10n.QuickNote.saveAndViewButton(language: language), action: onSaveAndOpen)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.QuickNote.saveAndViewHelp(language: language))

            Button(L10n.App.save(language: language), action: onSave)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
    }

    private var sourceIconName: String {
        switch draft.sourceKind {
        case .web:
            return "globe"
        case .pdf:
            return "doc.richtext"
        case .app:
            return "app.dashed"
        }
    }

    private var collapsedQuote: String {
        draft.quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
