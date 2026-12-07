import AppKit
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

    private static let panelWidth: CGFloat = 344
    private static let screenMargin: CGFloat = 16

    private var panel: NonActivatingToastPanel?
    private var dismissTask: Task<Void, Never>?
    private var currentToken: UUID?
    private var isHovered = false

    public init() {}

    public func showSaved(
        _ detail: HighlightDetail,
        onAnnotate: @escaping () -> Void,
        onUndo: @escaping () -> Void
    ) {
        let token = UUID()
        let content = ToastSavedView(
            quote: Self.collapsedPreview(detail.highlight.quote),
            sourceTitle: detail.source.title,
            onAnnotate: { [weak self] in
                self?.dismiss()
                onAnnotate()
            },
            onUndo: { [weak self] in
                self?.dismiss()
                onUndo()
            },
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering, token: token)
            }
        )
        present(rootView: content, token: token)
    }

    public func showNotice(_ message: String, isError: Bool) {
        let token = UUID()
        let content = ToastNoticeView(
            message: message,
            isError: isError,
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering, token: token)
            }
        )
        present(rootView: content, token: token)
    }

    public func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        currentToken = nil
        isHovered = false
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    // MARK: - Presentation & Timer

    private func present<Content: View>(rootView: Content, token: UUID) {
        dismissTask?.cancel()
        dismissTask = nil
        currentToken = token
        isHovered = false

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
        let duration = Self.autoDismissDuration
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

private struct ToastSavedView: View {
    let quote: String
    let sourceTitle: String
    let onAnnotate: () -> Void
    let onUndo: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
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

            HStack(spacing: 8) {
                Spacer()

                Button("撤销", action: onUndo)
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button("添加批注", action: onAnnotate)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 344, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onHover(perform: onHoverChanged)
    }
}

private struct ToastNoticeView: View {
    let message: String
    let isError: Bool
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(isError ? Color.orange : Color.accentColor)

            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 344, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onHover(perform: onHoverChanged)
    }
}
