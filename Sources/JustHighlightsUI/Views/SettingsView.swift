import AppKit
import CaptureCoordinator
import CaptureEngine
import KeyboardShortcuts
import SwiftUI

public struct SettingsView: View {
    @ObservedObject private var appState: AppState
    @ObservedObject private var settings: AppSettings

    public init(appState: AppState) {
        self.appState = appState
        self.settings = appState.settings
    }

    public var body: some View {
        Form {
            Section("全局快捷键") {
                KeyboardShortcuts.Recorder("静默快存：", name: .captureSilent)
                KeyboardShortcuts.Recorder("捕获并批注：", name: .captureWithNote)
            }

            Section("捕获与外观") {
                Toggle("智能修复 PDF 换行", isOn: $settings.cleanPDFLineBreaks)
                Toggle("在 Dock 中显示图标", isOn: $settings.showDockIcon)
                    .onChange(of: settings.showDockIcon) { _, _ in
                        appState.applyDockVisibility()
                        NSApp?.activate(ignoringOtherApps: true)
                    }
            }

            Section("辅助功能权限") {
                HStack(spacing: 10) {
                    Image(
                        systemName: appState.isAccessibilityTrusted
                            ? "checkmark.circle.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.isAccessibilityTrusted ? "已授权" : "未授权")
                            .font(.system(size: 13, weight: .medium))
                        Text(
                            appState.isAccessibilityTrusted
                                ? "全局文本捕获与来源识别已就绪。"
                                : "请在系统设置中启用 JustHighlights 辅助功能权限。"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("前往系统设置") {
                        appState.openAccessibilitySettings()
                    }
                }

                Button("打开配置引导") {
                    appState.presentOnboarding()
                }
            }

            Section("本地存储") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(appState.databaseURL.path(percentEncoded: false))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack {
                        Spacer()
                        Button("Reveal in Finder") {
                            appState.revealDatabaseInFinder()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 420)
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
