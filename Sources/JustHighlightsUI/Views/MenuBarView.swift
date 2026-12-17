import AppKit
import AppLocalization
import CoreModel
import SwiftUI

public struct MenuBarView: View {
    @ObservedObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.appLanguage) private var language

    @State private var copiedHighlightID: UUID?

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            Divider()
            recentHighlightsSection
            Divider()
            actionsSection
        }
        .frame(width: 320)
        .onAppear {
            appState.refreshAccessibilityTrust()
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(spacing: 8) {
            Label("JustHighlights", systemImage: "highlighter")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            accessibilityBadge
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var accessibilityBadge: some View {
        if appState.isAccessibilityTrusted {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                Text(L10n.MenuBar.accessibilityGranted(language: language))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.green.opacity(0.12), in: Capsule())
        } else {
            Button {
                appState.presentOnboarding()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(L10n.MenuBar.accessibilityNotGranted(language: language))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.MenuBar.accessibilityNotGrantedHelp(language: language))
        }
    }

    private var recentHighlightsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L10n.MenuBar.recentHighlightsTitle(language: language))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.recentHighlights.isEmpty {
                    Text(L10n.MenuBar.clickToCopyHint(language: language))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 2)

            if appState.recentHighlights.isEmpty {
                Text(L10n.MenuBar.recentHighlightsEmpty(language: language))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 12)
            } else {
                VStack(spacing: 2) {
                    ForEach(appState.recentHighlights.prefix(5)) { detail in
                        recentHighlightRow(detail)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
        }
    }

    private func recentHighlightRow(_ detail: HighlightDetail) -> some View {
        let isCopied = copiedHighlightID == detail.id
        return Button {
            appState.copyQuoteToPasteboard(detail.highlight.quote)
            copiedHighlightID = detail.id
            let targetID = detail.id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                if copiedHighlightID == targetID {
                    copiedHighlightID = nil
                }
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.orange)
                    .frame(width: 2.5)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.collapsedPreview(detail.highlight.quote))
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 4) {
                        Text(detail.source.title)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        if isCopied {
                            Text(L10n.MenuBar.copied(language: language))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuBarItemButtonStyle())
    }

    private var actionsSection: some View {
        VStack(spacing: 2) {
            Button {
                NSApp?.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            } label: {
                HStack {
                    Label(L10n.MenuBar.openMainWindow(language: language), systemImage: "macwindow")
                        .font(.system(size: 13))
                    Spacer()
                    Text("⌘0")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuBarItemButtonStyle())

            Button {
                NSApp?.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                HStack {
                    Label(L10n.MenuBar.settings(language: language), systemImage: "gearshape")
                        .font(.system(size: 13))
                    Spacer()
                    Text("⌘,")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuBarItemButtonStyle())

            Divider()
                .padding(.vertical, 4)

            Button {
                NSApp?.terminate(nil)
            } label: {
                HStack {
                    Label(L10n.MenuBar.quit(language: language), systemImage: "power")
                        .font(.system(size: 13))
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuBarItemButtonStyle())
        }
        .padding(6)
    }

    private static func collapsedPreview(_ quote: String) -> String {
        quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

private struct MenuBarItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration)
    }

    private struct BodyView: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            configuration.isPressed
                                ? Color.accentColor.opacity(0.22)
                                : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
                .onHover { hovering in
                    isHovered = hovering
                }
        }
    }
}
