import AppKit
import AppLocalization
import JustHighlightsUI
import SwiftUI

@MainActor
final class JustHighlightsAppDelegate: NSObject, NSApplicationDelegate {
    let appState: AppState = AppState.makeLiveOrFallback()

    func applicationDidFinishLaunching(_ notification: Notification) {
        SageFontRegistrar.registerFontsIfNeeded()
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

    init() {
        SageFontRegistrar.registerFontsIfNeeded()
    }

    var body: some Scene {
        Window("JustHighlights", id: "main") {
            LocalizedSceneRoot(appState: appDelegate.appState) {
                MainWindowView(appState: appDelegate.appState)
                    .onAppear(perform: registerOpenMainWindowHandler)
            }
        }
        .defaultSize(width: 1240, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            WindowOpenCommands(appState: appDelegate.appState) {
                openMainWindow()
            }
        }

        MenuBarExtra("JustHighlights", systemImage: "highlighter") {
            LocalizedSceneRoot(appState: appDelegate.appState) {
                MenuBarView(appState: appDelegate.appState)
                    .onAppear(perform: registerOpenMainWindowHandler)
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            LocalizedSceneRoot(appState: appDelegate.appState) {
                SettingsView(appState: appDelegate.appState)
                    .onAppear(perform: registerOpenMainWindowHandler)
            }
        }
        .windowResizability(.contentSize)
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

@MainActor
private struct LocalizedSceneRoot<Content: View>: View {
    @ObservedObject var appState: AppState
    private let content: () -> Content

    init(appState: AppState, @ViewBuilder content: @escaping () -> Content) {
        self.appState = appState
        self.content = content
    }

    var body: some View {
        content()
            .environment(\.appLanguage, appState.resolvedLanguage)
    }
}

@MainActor
private struct WindowOpenCommands: Commands {
    @ObservedObject var appState: AppState
    let openMainWindow: @MainActor () -> Void

    var body: some Commands {
        CommandGroup(after: .windowList) {
            Button(L10n.App.openMainWindow(language: appState.resolvedLanguage)) {
                openMainWindow()
            }
            .keyboardShortcut("0", modifiers: .command)
        }

        CommandGroup(replacing: .sidebar) {
            Button(
                L10n.Sidebar.toggleHideHelp(language: appState.resolvedLanguage)
                    .replacingOccurrences(of: " (⌘⌥S)", with: "")
            ) {
                NotificationCenter.default.post(name: .justHighlightsToggleSidebar, object: nil)
            }
            .keyboardShortcut("s", modifiers: [.command, .option])
        }

        CommandGroup(after: .textEditing) {
            Button(L10n.MainWindow.searchPlaceholder(language: appState.resolvedLanguage)) {
                NotificationCenter.default.post(name: .justHighlightsFocusSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)
        }
    }
}
