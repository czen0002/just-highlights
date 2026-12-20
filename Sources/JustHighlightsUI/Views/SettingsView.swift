import AppKit
import AppLocalization
import CaptureCoordinator
import CaptureEngine
import KeyboardShortcuts
import SwiftUI

public struct SettingsView: View {
    public static let windowSize = NSSize(width: 600, height: 580)

    @ObservedObject private var appState: AppState
    @ObservedObject private var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.appLanguage) private var language

    public init(appState: AppState) {
        self.appState = appState
        self.settings = appState.settings
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerSection
            hairlineDivider

            ScrollView {
                VStack(alignment: .leading, spacing: SageSpacing.gutterXL) {
                    globalShortcutsSection
                    generalAndAppearanceSection
                    accessibilitySection
                    localStorageSection
                }
                .padding(SageSpacing.gutterXL)
            }
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .background(SageColors.surface)
        .onAppear {
            appState.refreshAccessibilityTrust()
        }
        .task {
            while !Task.isCancelled {
                appState.refreshAccessibilityTrust()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
            }
        }
    }

    // MARK: - Custom Stitch Header

    private var headerSection: some View {
        HStack(spacing: SageSpacing.gutterMD) {
            ZStack {
                RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                    .fill(SageColors.primary)
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SageColors.onPrimary)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.Settings.headerTitle(language: language))
                    .sageText(.titleLg, color: SageColors.onSurface)
                Text(L10n.Settings.headerSubtitle(language: language))
                    .sageText(.labelSm, color: SageColors.onSurfaceVariant)
            }

            Spacer(minLength: SageSpacing.gutterMD)

            Button {
                openLibrary()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 11, weight: .medium))
                    Text(L10n.Settings.backToLibrary(language: language))
                }
            }
            .buttonStyle(SageSecondaryButtonStyle(compact: true))
            .fixedSize()
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .padding(.vertical, SageSpacing.gutterLG)
        .background(SageColors.surfaceContainerLow)
    }

    // MARK: - Section 1: Global Shortcuts

    private var globalShortcutsSection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(
                L10n.Settings.globalShortcutsSection(language: language),
                systemImage: "keyboard"
            )
            .padding(.horizontal, SageSpacing.gutterXS)

            groupedCard {
                HStack(spacing: SageSpacing.gutterLG) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Settings.quickSaveLabel(language: language))
                            .sageText(.bodyMd, color: SageColors.onSurface)
                        Text(L10n.Onboarding.quickSaveDescription(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: SageSpacing.gutterSM)
                    KeyboardShortcuts.Recorder(for: .captureSilent)
                        .id("settings-captureSilent-\(language.rawValue)")
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)

                hairlineDivider

                HStack(spacing: SageSpacing.gutterLG) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Settings.captureWithNoteLabel(language: language))
                            .sageText(.bodyMd, color: SageColors.onSurface)
                        Text(L10n.Onboarding.captureWithNoteDescription(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: SageSpacing.gutterSM)
                    KeyboardShortcuts.Recorder(for: .captureWithNote)
                        .id("settings-captureWithNote-\(language.rawValue)")
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)
            }
        }
    }

    // MARK: - Section 2: General & Appearance

    private var generalAndAppearanceSection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(
                L10n.Settings.generalAndAppearanceSection(language: language),
                systemImage: "slider.horizontal.3"
            )
            .padding(.horizontal, SageSpacing.gutterXS)

            groupedCard {
                VStack(alignment: .leading, spacing: SageSpacing.gutterMD) {
                    HStack(spacing: SageSpacing.gutterLG) {
                        Text(L10n.Settings.languageLabel(language: language))
                            .sageText(.bodyMd, color: SageColors.onSurface)

                        Spacer(minLength: SageSpacing.gutterSM)

                        Picker(
                            L10n.Settings.languageLabel(language: language),
                            selection: $settings.languagePreference
                        ) {
                            ForEach(AppLanguagePreference.allCases) { option in
                                Text(option.displayName(in: language))
                                    .tag(option)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 170, alignment: .trailing)
                    }

                    if appState.needsRestartForSystemChrome {
                        HStack(spacing: SageSpacing.gutterMD) {
                            Text(L10n.Settings.restartHint(language: language))
                                .sageText(.bodySm, color: SageColors.onSecondaryContainer)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: SageSpacing.gutterSM)

                            if appState.canRelaunchApplication {
                                Button {
                                    appState.relaunchApplication()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 11, weight: .medium))
                                        Text(L10n.Settings.restartButton(language: language))
                                    }
                                }
                                .buttonStyle(SageSecondaryButtonStyle(compact: true))
                                .fixedSize()
                            }
                        }
                        .padding(.horizontal, SageSpacing.gutterMD)
                        .padding(.vertical, SageSpacing.gutterSM)
                        .background(
                            RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                                .fill(SageColors.secondaryContainer)
                        )
                    }
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)

                hairlineDivider

                HStack(spacing: SageSpacing.gutterLG) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Settings.cleanPDFLineBreaksToggle(language: language))
                            .sageText(.bodyMd, color: SageColors.onSurface)
                        Text(L10n.Settings.cleanPDFLineBreaksDescription(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: SageSpacing.gutterSM)

                    Toggle(isOn: $settings.cleanPDFLineBreaks) {
                        EmptyView()
                    }
                    .labelsHidden()
                    .toggleStyle(SageToggleStyle())
                    .accessibilityLabel(L10n.Settings.cleanPDFLineBreaksToggle(language: language))
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)

                hairlineDivider

                HStack(spacing: SageSpacing.gutterLG) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Settings.showDockIconToggle(language: language))
                            .sageText(.bodyMd, color: SageColors.onSurface)
                        Text(L10n.Settings.showDockIconDescription(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: SageSpacing.gutterSM)

                    Toggle(isOn: $settings.showDockIcon) {
                        EmptyView()
                    }
                    .labelsHidden()
                    .toggleStyle(SageToggleStyle())
                    .accessibilityLabel(L10n.Settings.showDockIconToggle(language: language))
                    .onChange(of: settings.showDockIcon) { _, _ in
                        appState.applyDockVisibility()
                        NSApp?.activate(ignoringOtherApps: true)
                    }
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)
            }
        }
    }

    // MARK: - Section 3: Accessibility

    private var accessibilitySection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(
                L10n.Settings.accessibilitySection(language: language),
                systemImage: "accessibility"
            )
            .padding(.horizontal, SageSpacing.gutterXS)

            groupedCard {
                HStack(spacing: SageSpacing.gutterLG) {
                    HStack(spacing: SageSpacing.gutterMD) {
                        ZStack {
                            Circle()
                                .fill(
                                    appState.isAccessibilityTrusted
                                        ? SageColors.surfaceVariant
                                        : SageColors.secondaryContainer
                                )
                            Image(
                                systemName: appState.isAccessibilityTrusted
                                    ? "checkmark.circle.fill"
                                    : "exclamationmark.triangle.fill"
                            )
                            .font(.system(size: appState.isAccessibilityTrusted ? 16 : 14, weight: .semibold))
                            .foregroundStyle(
                                appState.isAccessibilityTrusted
                                    ? SageColors.primary
                                    : SageColors.onSecondaryContainer
                            )
                        }
                        .frame(width: 32, height: 32)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                appState.isAccessibilityTrusted
                                    ? L10n.Settings.accessibilityGranted(language: language)
                                    : L10n.Settings.accessibilityNotGranted(language: language)
                            )
                            .sageText(.bodyMd, color: SageColors.onSurface)

                            Text(
                                appState.isAccessibilityTrusted
                                    ? L10n.Settings.accessibilityGrantedDescription(language: language)
                                    : L10n.Settings.accessibilityNotGrantedDescription(language: language)
                            )
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: SageSpacing.gutterSM)

                    Button {
                        appState.openAccessibilitySettings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.forward.square")
                                .font(.system(size: 11, weight: .medium))
                            Text(L10n.Settings.openSystemSettingsButton(language: language))
                        }
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))
                    .fixedSize()
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)

                hairlineDivider

                HStack(spacing: SageSpacing.gutterMD) {
                    Text(L10n.Settings.setupGuidePrompt(language: language))
                        .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: SageSpacing.gutterSM)

                    Button {
                        appState.presentOnboarding()
                    } label: {
                        Text(L10n.Settings.openSetupGuideButton(language: language))
                            .sageText(.labelMd, color: SageColors.primary)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, 10)
                .background(SageColors.surfaceContainerLow)
            }
        }
    }

    // MARK: - Section 4: Local Storage

    private var localStorageSection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(
                L10n.Settings.localStorageSection(language: language),
                systemImage: "folder"
            )
            .padding(.horizontal, SageSpacing.gutterXS)

            groupedCard {
                HStack(spacing: SageSpacing.gutterLG) {
                    VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                        Text(L10n.Settings.storagePathLabel(language: language))
                            .sageText(.labelSm, color: SageColors.onSurfaceVariant)

                        Text(appState.databaseURL.path(percentEncoded: false))
                            .sageText(.monoSm, color: SageColors.onSurface)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: SageSpacing.gutterSM)

                    Button {
                        appState.revealDatabaseInFinder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.system(size: 11, weight: .medium))
                            Text(L10n.Settings.revealInFinder(language: language))
                        }
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))
                    .fixedSize()
                }
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, SageSpacing.gutterMD)
            }
        }
    }

    // MARK: - Helpers

    private func openLibrary() {
        if let onOpenMainWindow = appState.onOpenMainWindow {
            onOpenMainWindow()
        } else {
            NSApp?.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SageColors.surfaceContainerLowest)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
        )
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(SageColors.outlineVariant)
            .frame(height: SageBorder.hairline)
    }
}
