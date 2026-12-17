import AppKit
import AppLocalization
import CoreModel
import SwiftUI

private final class NonActivatingToastPanel: NSPanel {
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

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
public final class ToastPanelController {
    public static let autoDismissDuration: TimeInterval = 2.5
    public static let exportNoticeAutoDismissDuration: TimeInterval = 3.5

    private static let panelWidth: CGFloat = 344
    private static let screenMargin: CGFloat = 16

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
        configuration.label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(isHovered ? 0.24 : 0.12),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.96 : 1)
    }
}

private struct ToastSavedView: View {
    let quote: String
    let sourceTitle: String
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

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.orange)
                        .frame(width: 3)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(quote)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(sourceTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .allowsHitTesting(false)

                HStack(spacing: 8) {
                    Spacer()

                    Button(L10n.Toast.undoButton(language: language), action: onUndo)
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                    Button(L10n.Toast.addNoteButton(language: language), action: onAnnotate)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            .padding(12)
            .frame(width: 344, alignment: .leading)
        }
        .frame(width: 344)
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
        }
    }
}

private struct ToastNoticeView: View {
    let message: String
    let subtitle: String?
    let isError: Bool
    let onTap: (() -> Void)?
    let onHoverChanged: (Bool) -> Void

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

                contentRow
                    .fixedSize(horizontal: false, vertical: true)
                    .allowsHitTesting(false)
            }
            .frame(width: 344)
            .onHover { hovering in
                isHovered = hovering
                onHoverChanged(hovering)
            }
        } else {
            contentRow
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .onHover(perform: onHoverChanged)
        }
    }

    private var contentRow: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(isError ? Color.orange : Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let subtitle = nonEmptySubtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 344, alignment: .leading)
    }
}
