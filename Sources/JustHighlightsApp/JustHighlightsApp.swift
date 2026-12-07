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
            MainWindowView(appState: appDelegate.appState)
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
