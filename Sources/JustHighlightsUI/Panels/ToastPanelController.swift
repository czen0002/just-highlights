import AppKit
import AppLocalization
import CaptureEngine
import CoreModel
import KeyboardShortcuts
import SwiftUI

internal extension SourceKind {
    var panelIconName: String {
        switch self {
        case .web:
            return "globe"
        case .pdf:
            return "doc.richtext"
        case .app:
            return "app.dashed"
        }
    }
}

internal final class NonActivatingToastPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isFloatingPanel = true
        allowsToolTipsWhenApplicationIsInactive = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

internal final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
public final class ToastPanelController {
    public static let autoDismissDuration: TimeInterval = 2.5
    public static let exportNoticeAutoDismissDuration: TimeInterval = 3.5

    internal static let panelWidth: CGFloat = 380
    private static let screenMargin: CGFloat = 16
    private static let fallbackCaptureShortcut = "⌥⇧H"

    internal private(set) var activeAutoDismissDuration: TimeInterval = ToastPanelController.autoDismissDuration
    internal private(set) var lastNotice: (message: String, isError: Bool)?

    private var panel: NonActivatingToastPanel?
    private var dismissTask: Task<Void, Never>?
    private var currentToken: UUID?
    private var isHovered = false
    private var activeOpenAction: (() -> Void)?
    private var activeAnnotateAction: (() -> Void)?
    private var activeUndoAction: (() -> Void)?

    public init() {}

    internal static func resolvedCaptureShortcutDisplay(
        shortcut: KeyboardShortcuts.Shortcut? = KeyboardShortcuts.getShortcut(for: .captureSilent)
    ) -> String {
        guard let shortcut else {
            return fallbackCaptureShortcut
        }
        let text = shortcut.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallbackCaptureShortcut : text
    }

    public func showSaved(
        _ detail: HighlightDetail,
        onOpen: @escaping () -> Void,
        onAnnotate: @escaping () -> Void,
        onUndo: @escaping () -> Void
    ) {
        let token = UUID()
        clearActiveActions()
        lastNotice = nil
        activeOpenAction = onOpen
        activeAnnotateAction = onAnnotate
        activeUndoAction = onUndo

        let language = AppLocalization.activeLanguage
        let content = ToastSavedView(
            quote: Self.collapsedPreview(detail.highlight.quote),
            sourceTitle: detail.source.title,
            sourceKind: detail.source.kind,
            shortcutText: Self.resolvedCaptureShortcutDisplay(),
            onOpen: { [weak self] in
                self?.performOpenAction()
            },
            onAnnotate: { [weak self] in
                self?.performAnnotateAction()
            },
            onUndo: { [weak self] in
                self?.performUndoAction()
            },
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering, token: token)
            }
        )
        .environment(\.appLanguage, language)
        present(rootView: content, token: token, autoDismissDuration: Self.autoDismissDuration)
    }

    public func showNotice(
        _ message: String,
        isError: Bool,
        subtitle: String? = nil,
        autoDismissDuration: TimeInterval? = nil,
        onTap: (() -> Void)? = nil
    ) {
        let token = UUID()
        clearActiveActions()
        lastNotice = (message: message, isError: isError)
        if let onTap {
            activeOpenAction = onTap
        }
        let language = AppLocalization.activeLanguage
        let resolvedDuration = autoDismissDuration ?? Self.autoDismissDuration
        let content = ToastNoticeView(
            message: message,
            subtitle: subtitle,
            isError: isError,
            onTap: onTap != nil ? { [weak self] in
                self?.performOpenAction()
            } : nil,
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering, token: token)
            }
        )
        .environment(\.appLanguage, language)
        present(rootView: content, token: token, autoDismissDuration: resolvedDuration)
    }

    public func dismiss() {
        clearActiveActions()
        lastNotice = nil
        dismissTask?.cancel()
        dismissTask = nil
        currentToken = nil
        isHovered = false
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    internal func performOpenAction() {
        guard let action = activeOpenAction else { return }
        dismiss()
        action()
    }

    internal func performAnnotateAction() {
        guard let action = activeAnnotateAction else { return }
        dismiss()
        action()
    }

    internal func performUndoAction() {
        guard let action = activeUndoAction else { return }
        dismiss()
        action()
    }

    private func clearActiveActions() {
        activeOpenAction = nil
        activeAnnotateAction = nil
        activeUndoAction = nil
    }

    // MARK: - Presentation & Timer

    private func present<Content: View>(
        rootView: Content,
        token: UUID,
        autoDismissDuration: TimeInterval
    ) {
        dismissTask?.cancel()
        dismissTask = nil
        currentToken = token
        isHovered = false
        activeAutoDismissDuration = autoDismissDuration

        guard NSApp != nil else { return }

        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: Self.panelWidth, height: 10)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let size = NSSize(
            width: Self.panelWidth,
            height: max(48, ceil(fittingSize.height))
        )
        hostingView.frame = NSRect(origin: .zero, size: size)

        let targetPanel = ensurePanel(initialSize: size)
        targetPanel.contentView = hostingView

        let frame = topRightFrame(for: size)
        targetPanel.setFrame(frame, display: true)
        targetPanel.invalidateShadow()
        targetPanel.orderFrontRegardless()

        scheduleAutoDismiss(for: token)
    }

    private func ensurePanel(initialSize: NSSize) -> NonActivatingToastPanel {
        if let panel {
            return panel
        }
        let created = NonActivatingToastPanel(
            contentRect: NSRect(origin: .zero, size: initialSize)
        )
        panel = created
        return created
    }

    private func topRightFrame(for size: NSSize) -> NSRect {
        let visibleFrame = NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let originX = visibleFrame.maxX - size.width - Self.screenMargin
        let originY = visibleFrame.maxY - size.height - Self.screenMargin
        return NSRect(origin: NSPoint(x: originX, y: originY), size: size)
    }

    private func handleHoverChanged(_ hovering: Bool, token: UUID) {
        guard currentToken == token else { return }
        isHovered = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else {
            scheduleAutoDismiss(for: token)
        }
    }

    private func scheduleAutoDismiss(for token: UUID) {
        dismissTask?.cancel()
        let duration = activeAutoDismissDuration
        dismissTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(duration))
            } catch {
                return
            }
            guard let self, self.currentToken == token, !self.isHovered else {
                return
            }
            self.dismiss()
        }
    }

    private static func collapsedPreview(_ quote: String) -> String {
        quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

// MARK: - SwiftUI Views

private struct ToastCardButtonStyle: ButtonStyle {
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.lg, style: .continuous)

        configuration.label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(SageColors.surface))
            .overlay(
                shape.fill(SageColors.onSurface.opacity(configuration.isPressed ? 0.04 : 0))
            )
            .overlay(
                shape.strokeBorder(
                    isHovered ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.96 : 1)
            .animation(SageMotion.stateChange, value: isHovered)
            .animation(SageMotion.stateChange, value: configuration.isPressed)
    }
}

internal struct ToastSavedView: View {
    let quote: String
    let sourceTitle: String
    let sourceKind: SourceKind
    let shortcutText: String
    let onOpen: () -> Void
    let onAnnotate: () -> Void
    let onUndo: () -> Void
    let onHoverChanged: (Bool) -> Void

    @Environment(\.appLanguage) private var language
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Button(action: onOpen) {
                Color.clear
            }
            .buttonStyle(ToastCardButtonStyle(isHovered: isHovered))
            .help(L10n.Toast.openHighlightHelp(language: language))

            VStack(alignment: .leading, spacing: SageSpacing.gutterMD) {
                headerRow
                    .allowsHitTesting(false)

                bodyContent
                    .fixedSize(horizontal: false, vertical: true)
                    .allowsHitTesting(false)

                footerRow
            }
            .padding(SageSpacing.gutterLG)
            .frame(width: ToastPanelController.panelWidth, alignment: .leading)
        }
        .frame(width: ToastPanelController.panelWidth)
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
        }
    }

    private var headerRow: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                .fill(SageColors.primary)
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: "highlighter")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SageColors.onPrimary)
                }

            Text(L10n.Toast.savedTitle(language: language))
                .sageText(.titleMd, color: SageColors.onSurface)
                .lineLimit(1)

            Spacer(minLength: SageSpacing.gutterSM)

            SageShortcutBadge(shortcutText)
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            Text(quote)
                .sageText(.quoteMd, color: SageColors.onSurface)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: SageSpacing.gutterXS) {
                Image(systemName: sourceKind.panelIconName)
                    .font(.system(size: 13))
                    .foregroundStyle(SageColors.onSurfaceVariant)

                Text(sourceTitle)
                    .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var footerRow: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)
                .allowsHitTesting(false)

            HStack(spacing: SageSpacing.gutterSM) {
                Spacer(minLength: 0)

                Button(action: onUndo) {
                    HStack(spacing: SageSpacing.gutterXS) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .medium))
                        Text(L10n.Toast.undoButton(language: language))
                    }
                }
                .buttonStyle(SageSecondaryButtonStyle(compact: true))

                Button(action: onAnnotate) {
                    HStack(spacing: SageSpacing.gutterXS) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 12, weight: .medium))
                        Text(L10n.Toast.addNoteButton(language: language))
                    }
                }
                .buttonStyle(SagePrimaryButtonStyle(compact: true))
            }
            .padding(.top, SageSpacing.gutterSM)
        }
    }
}

internal struct ToastNoticeView: View {
    let message: String
    let subtitle: String?
    let isError: Bool
    let onTap: (() -> Void)?
    let onHoverChanged: (Bool) -> Void

    @Environment(\.appLanguage) private var language
    @State private var isHovered = false

    private var nonEmptySubtitle: String? {
        guard let subtitle, !subtitle.isEmpty else { return nil }
        return subtitle
    }

    var body: some View {
        if let onTap {
            ZStack {
                Button(action: onTap) {
                    Color.clear
                }
                .buttonStyle(ToastCardButtonStyle(isHovered: isHovered))
                .help(nonEmptySubtitle ?? message)

                HStack(spacing: SageSpacing.gutterMD) {
                    leadingAndMessageContent
                        .allowsHitTesting(false)

                    Button(action: onTap) {
                        HStack(spacing: SageSpacing.gutterXS) {
                            Image(systemName: "folder")
                                .font(.system(size: 12, weight: .medium))
                            Text(L10n.Toast.noticeReveal(language: language))
                        }
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))
                    .fixedSize()
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)
                .frame(width: ToastPanelController.panelWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: ToastPanelController.panelWidth)
            .onHover { hovering in
                isHovered = hovering
                onHoverChanged(hovering)
            }
        } else {
            let shape = RoundedRectangle(cornerRadius: SageRadius.lg, style: .continuous)

            leadingAndMessageContent
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)
                .frame(width: ToastPanelController.panelWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .background(shape.fill(SageColors.surface))
                .overlay(shape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
                .onHover(perform: onHoverChanged)
        }
    }

    private var leadingAndMessageContent: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            Circle()
                .fill(isError ? SageColors.errorContainer : SageColors.surfaceVariant)
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: isError ? 12 : 13, weight: .semibold))
                        .foregroundStyle(isError ? SageColors.onErrorContainer : SageColors.primary)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .sageText(.labelLg, color: SageColors.onSurface)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let subtitle = nonEmptySubtitle {
                    Text(subtitle)
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 0)
        }
    }
}
