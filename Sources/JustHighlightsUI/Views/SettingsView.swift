import AppKit
import AppLocalization
import CaptureCoordinator
import CaptureEngine
import KeyboardShortcuts
import SwiftUI

public struct SettingsView: View {
    @ObservedObject private var appState: AppState
    @ObservedObject private var settings: AppSettings
    @Environment(\.appLanguage) private var language

    public init(appState: AppState) {
        self.appState = appState
        self.settings = appState.settings
    }

    public var body: some View {
        Form {
            Section(L10n.Settings.globalShortcutsSection(language: language)) {
                KeyboardShortcuts.Recorder(
                    L10n.Settings.quickSaveLabel(language: language),
                    name: .captureSilent
                )
                .id("settings-captureSilent-\(language.rawValue)")

                KeyboardShortcuts.Recorder(
                    L10n.Settings.captureWithNoteLabel(language: language),
                    name: .captureWithNote
                )
                .id("settings-captureWithNote-\(language.rawValue)")
            }

            Section(L10n.Settings.generalAndAppearanceSection(language: language)) {
                Picker(
                    L10n.Settings.languageLabel(language: language),
                    selection: $settings.languagePreference
                ) {
                    ForEach(AppLanguagePreference.allCases) { option in
                        Text(option.displayName(in: language))
                            .tag(option)
                    }
                }

                if appState.needsRestartForSystemChrome {
                    HStack(spacing: 10) {
                        Text(L10n.Settings.restartHint(language: language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 8)

                        if appState.canRelaunchApplication {
                            Button(L10n.Settings.restartButton(language: language)) {
                                appState.relaunchApplication()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Toggle(
                    L10n.Settings.cleanPDFLineBreaksToggle(language: language),
                    isOn: $settings.cleanPDFLineBreaks
                )
                Toggle(
                    L10n.Settings.showDockIconToggle(language: language),
                    isOn: $settings.showDockIcon
                )
                .onChange(of: settings.showDockIcon) { _, _ in
                    appState.applyDockVisibility()
                    NSApp?.activate(ignoringOtherApps: true)
                }
            }

            Section(L10n.Settings.accessibilitySection(language: language)) {
                HStack(spacing: 10) {
                    Image(
                        systemName: appState.isAccessibilityTrusted
                            ? "checkmark.circle.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            appState.isAccessibilityTrusted
                                ? L10n.Settings.accessibilityGranted(language: language)
                                : L10n.Settings.accessibilityNotGranted(language: language)
                        )
                        .font(.system(size: 13, weight: .medium))

                        Text(
                            appState.isAccessibilityTrusted
                                ? L10n.Settings.accessibilityGrantedDescription(language: language)
                                : L10n.Settings.accessibilityNotGrantedDescription(language: language)
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(L10n.Settings.openSystemSettingsButton(language: language)) {
                        appState.openAccessibilitySettings()
                    }
                }

                Button(L10n.Settings.openSetupGuideButton(language: language)) {
                    appState.presentOnboarding()
                }
            }

            Section(L10n.Settings.localStorageSection(language: language)) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(appState.databaseURL.path(percentEncoded: false))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack {
                        Spacer()
                        Button(L10n.Settings.revealInFinder(language: language)) {
                            appState.revealDatabaseInFinder()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 470)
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
}
