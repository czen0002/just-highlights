import AppKit
import AppLocalization
import CoreModel
import SwiftUI

public struct MenuBarView: View {
    public static let popoverWidth: CGFloat = 360

    @ObservedObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.appLanguage) private var language

    @State private var copiedHighlightID: UUID?
    @State private var copyFeedbackTask: Task<Void, Never>?

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            hairlineDivider
            recentHighlightsSection
            hairlineDivider
            actionsSection
        }
        .frame(width: Self.popoverWidth)
        .background(SageColors.surface)
        .onAppear {
            appState.refreshAccessibilityTrust()
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            ZStack {
                RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                    .fill(SageColors.primary)
                Image(systemName: "highlighter")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SageColors.onPrimary)
            }
            .frame(width: 24, height: 24)

            Text("JustHighlights")
                .sageText(.titleMd, color: SageColors.onSurface)

            Spacer(minLength: SageSpacing.gutterSM)

            accessibilityBadge
        }
        .padding(.horizontal, SageSpacing.gutterLG)
        .padding(.vertical, SageSpacing.gutterMD)
        .background(SageColors.surfaceContainerLow)
    }

    @ViewBuilder
    private var accessibilityBadge: some View {
        if appState.isAccessibilityTrusted {
            HStack(spacing: SageSpacing.gutterXS) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                Text(L10n.MenuBar.accessibilityGranted(language: language))
                    .sageText(.labelSm, color: SageColors.primary)
            }
            .foregroundStyle(SageColors.primary)
            .padding(.horizontal, SageSpacing.gutterSM)
            .padding(.vertical, SageSpacing.gutterXS)
            .background(SageColors.surfaceVariant, in: Capsule())
        } else {
            Button {
                appState.presentOnboarding()
            } label: {
                HStack(spacing: SageSpacing.gutterXS) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium))
                    Text(L10n.MenuBar.accessibilityNotGranted(language: language))
                        .sageText(.labelSm, color: SageColors.onSecondaryContainer)
                }
                .foregroundStyle(SageColors.onSecondaryContainer)
                .padding(.horizontal, SageSpacing.gutterSM)
                .padding(.vertical, SageSpacing.gutterXS)
                .background(SageColors.secondaryContainer, in: Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.MenuBar.accessibilityNotGrantedHelp(language: language))
        }
    }

    private var recentHighlightsSection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            HStack(spacing: SageSpacing.gutterSM) {
                SageSectionHeader(L10n.MenuBar.recentHighlightsTitle(language: language))
                Spacer()
                if !appState.recentHighlights.isEmpty {
                    Text(L10n.MenuBar.clickToCopyHint(language: language))
                        .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                }
            }
            .padding(.horizontal, SageSpacing.gutterSM)
            .padding(.vertical, SageSpacing.gutterXS)

            if appState.recentHighlights.isEmpty {
                Text(L10n.MenuBar.recentHighlightsEmpty(language: language))
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
                    .padding(.horizontal, SageSpacing.gutterMD)
            } else {
                VStack(spacing: SageSpacing.gutterXS) {
                    ForEach(appState.recentHighlights.prefix(5)) { detail in
                        recentHighlightRow(detail)
                    }
                }
            }
        }
        .padding(SageSpacing.gutterSM)
    }

    private func recentHighlightRow(_ detail: HighlightDetail) -> some View {
        let isCopied = copiedHighlightID == detail.id
        return Button {
            appState.copyQuoteToPasteboard(detail.highlight.quote)
            copiedHighlightID = detail.id
            copyFeedbackTask?.cancel()
            let targetID = detail.id
            copyFeedbackTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                if copiedHighlightID == targetID {
                    copiedHighlightID = nil
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                Text(Self.collapsedPreview(detail.highlight.quote))
                    .sageText(.quoteMd, color: SageColors.onSurface)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: SageSpacing.gutterSM) {
                    Text(detail.source.title)
                        .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: SageSpacing.gutterXS)

                    if isCopied {
                        Text(L10n.MenuBar.copied(language: language))
                            .sageText(.labelSm, color: SageColors.primary)
                            .fixedSize()
                    }
                }
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous))
        }
        .buttonStyle(
            MenuBarRowButtonStyle(
                cornerRadius: SageRadius.md,
                hoverColor: SageColors.surfaceContainerLow,
                pressedColor: SageColors.surfaceContainer
            )
        )
    }

    private var actionsSection: some View {
        VStack(spacing: SageSpacing.gutterXS) {
            actionRow(
                title: L10n.MenuBar.openMainWindow(language: language),
                systemImage: "macwindow",
                shortcut: "⌘0"
            ) {
                if let openMain = appState.onOpenMainWindow {
                    openMain()
                } else {
                    NSApp?.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
            }

            actionRow(
                title: L10n.MenuBar.settings(language: language),
                systemImage: "gearshape",
                shortcut: "⌘,"
            ) {
                NSApp?.activate(ignoringOtherApps: true)
                openSettings()
            }

            hairlineDivider
                .padding(.vertical, SageSpacing.gutterXS)

            actionRow(
                title: L10n.MenuBar.quit(language: language),
                systemImage: "power",
                shortcut: "⌘Q"
            ) {
                NSApp?.terminate(nil)
            }
        }
        .padding(SageSpacing.gutterSM)
        .background(SageColors.surfaceContainerLow)
    }

    private func actionRow(
        title: String,
        systemImage: String,
        shortcut: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: SageSpacing.gutterMD) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SageColors.onSurfaceVariant)
                        .frame(width: 18, alignment: .center)
                    Text(title)
                        .sageText(.bodyMd, color: SageColors.onSurface)
                }

                Spacer()

                Text(shortcut)
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .contentShape(RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous))
        }
        .buttonStyle(
            MenuBarRowButtonStyle(
                cornerRadius: SageRadius.defaultRadius,
                hoverColor: SageColors.surfaceContainer,
                pressedColor: SageColors.surfaceContainerHigh
            )
        )
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(SageColors.outlineVariant)
            .frame(height: SageBorder.hairline)
    }

    private static func collapsedPreview(_ quote: String) -> String {
        quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

private struct MenuBarRowButtonStyle: ButtonStyle {
    let cornerRadius: CGFloat
    let hoverColor: Color
    let pressedColor: Color

    func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            cornerRadius: cornerRadius,
            hoverColor: hoverColor,
            pressedColor: pressedColor
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let hoverColor: Color
        let pressedColor: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            configuration.isPressed
                                ? pressedColor
                                : (isHovered ? hoverColor : Color.clear)
                        )
                )
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isHovered = hovering
                    }
                }
                .animation(SageMotion.stateChange, value: configuration.isPressed)
        }
    }
}
