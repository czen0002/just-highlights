import AppKit
import JustHighlightsUI
import SwiftUI

@MainActor
final class JustHighlightsAppDelegate: NSObject, NSApplicationDelegate {
    let appState: AppState = AppState.makeLiveOrFallback()

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        appState.handleApplicationReopen(hasVisibleWindows: flag)
    }
}

@main
struct JustHighlightsApp: App {
    @NSApplicationDelegateAdaptor(JustHighlightsAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("JustHighlights", id: "main") {
            MainWindowView(appState: appDelegate.appState)
                .onAppear(perform: registerOpenMainWindowHandler)
        }
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(after: .windowList) {
                Button("打开主窗口") {
                    openMainWindow()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
        }

        MenuBarExtra("JustHighlights", systemImage: "highlighter") {
            MenuBarView(appState: appDelegate.appState)
                .onAppear(perform: registerOpenMainWindowHandler)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(appState: appDelegate.appState)
                .onAppear(perform: registerOpenMainWindowHandler)
        }
    }

    @MainActor
    private func registerOpenMainWindowHandler() {
        let openWindow = self.openWindow
        appDelegate.appState.onOpenMainWindow = {
            Self.openMainWindow(using: openWindow)
        }
    }

    @MainActor
    private func openMainWindow() {
        Self.openMainWindow(using: openWindow)
    }

    @MainActor
    private static func openMainWindow(using openWindow: OpenWindowAction) {
        NSApp?.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }
}
