import AppKit
import JustHighlightsUI
import SwiftUI

@MainActor
final class JustHighlightsAppDelegate: NSObject, NSApplicationDelegate {
    let appState: AppState = AppState.makeLiveOrFallback()

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.start()
    }
}

@main
struct JustHighlightsApp: App {
    @NSApplicationDelegateAdaptor(JustHighlightsAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("JustHighlights", id: "main") {
            MainWindowPlaceholderView(appState: appDelegate.appState)
                .onAppear {
                    appDelegate.appState.start()
                }
        }
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(after: .windowList) {
                Button("打开主窗口") {
                    NSApp?.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                .keyboardShortcut("0", modifiers: .command)
            }
        }

        MenuBarExtra("JustHighlights", systemImage: "highlighter") {
            MenuBarView(appState: appDelegate.appState)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(appState: appDelegate.appState)
        }
    }
}

private struct MainWindowPlaceholderView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "highlighter")
                .font(.system(size: 42))
                .foregroundStyle(.orange)

            Text("JustHighlights")
                .font(.title.weight(.semibold))

            Text("已保存最近 \(appState.recentHighlights.count) 条高亮，选中文本后按 ⌥⇧H 或 ⌥⇧N 即可捕获。")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                if !appState.isAccessibilityTrusted {
                    Button("配置辅助功能权限") {
                        appState.presentOnboarding()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("打开配置引导") {
                    appState.presentOnboarding()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .padding(32)
    }
}
