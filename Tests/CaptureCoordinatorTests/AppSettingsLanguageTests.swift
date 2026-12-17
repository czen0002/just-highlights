import AppLocalization
import Combine
import Foundation
import KeyboardShortcuts
import Testing
@testable import CaptureCoordinator

@Suite("AppSettings & KeyboardShortcuts Localization", .serialized)
struct AppSettingsLanguageTests {
    private static func makeIsolatedDefaults(prefix: String) throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.justhighlights.tests.\(prefix).\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test("languagePreference defaults to .system, handles invalid values, and persists across instances")
    func defaultsToSystemAndPersistsPreference() throws {
        let (defaults, suiteName) = try Self.makeIsolatedDefaults(prefix: "lang.persist")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["en-US"] }
        )
        #expect(first.languagePreference == .system)

        defaults.set("invalid-lang-code", forKey: "justhighlights.settings.languagePreference")
        #expect(first.languagePreference == .system)

        first.languagePreference = .zhHant
        #expect(first.languagePreference == .zhHant)

        let second = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["en-US"] }
        )
        #expect(second.languagePreference == .zhHant)
        #expect(second.resolvedLanguage == .zhHant)
    }

    @Test("Switching language syncs AppleLanguages and toggles needsRestartForSystemChrome")
    func switchingLanguageSyncsAppleLanguagesAndRestartFlag() throws {
        let (defaults, suiteName) = try Self.makeIsolatedDefaults(prefix: "lang.sync")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hans-CN"] }
        )

        #expect(settings.launchResolvedLanguage == .zhHans)
        #expect(settings.resolvedLanguage == .zhHans)
        #expect(settings.needsRestartForSystemChrome == false)

        settings.languagePreference = .en
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["en"])
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String] == ["en"])
        #expect(settings.resolvedLanguage == .en)
        #expect(settings.needsRestartForSystemChrome == true)

        settings.languagePreference = .zhHans
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["zh-Hans"])
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String] == ["zh-Hans"])
        #expect(settings.resolvedLanguage == .zhHans)
        #expect(settings.needsRestartForSystemChrome == false)
    }

    @Test("Switching back to .system removes AppleLanguages and resolves via systemPreferredLanguagesProvider")
    func switchingBackToSystemRemovesAppleLanguagesAndResolvesSystemLocale() throws {
        let (defaults, suiteName) = try Self.makeIsolatedDefaults(prefix: "lang.system")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Simulate a previous session where the user selected English and quit.
        let previousSession = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hant-TW"] }
        )
        previousSession.languagePreference = .en
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String] == ["en"])

        // Next launch starts with AppleLanguages = ["en"] persisted in defaults.
        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hant-TW"] }
        )
        #expect(settings.launchResolvedLanguage == .en)
        #expect(settings.resolvedLanguage == .en)
        #expect(settings.needsRestartForSystemChrome == false)

        // Switching back to Follow System removes the app's AppleLanguages override and resolves macOS locale.
        settings.languagePreference = .system
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] == nil)
        #expect(settings.resolvedLanguage == .zhHant)
        #expect(settings.needsRestartForSystemChrome == true)

        // Explicit launchPreferredLanguages injection is respected when provided.
        let explicitLaunch = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hant-TW"] },
            launchPreferredLanguages: ["zh-Hans-CN"]
        )
        #expect(explicitLaunch.launchResolvedLanguage == .zhHans)
        #expect(explicitLaunch.resolvedLanguage == .zhHant)
        #expect(explicitLaunch.needsRestartForSystemChrome == true)

        // Setting .system when only stale AppleLanguages existed still cleans up AppleLanguages.
        let (staleDefaults, staleSuiteName) = try Self.makeIsolatedDefaults(prefix: "lang.stale")
        defer { staleDefaults.removePersistentDomain(forName: staleSuiteName) }
        staleDefaults.set(["zh-Hant"], forKey: "AppleLanguages")
        let staleSettings = AppSettings(
            defaults: staleDefaults,
            systemPreferredLanguagesProvider: { ["en-US"] }
        )
        #expect(staleSettings.languagePreference == .system)
        staleSettings.languagePreference = .system
        #expect(staleDefaults.persistentDomain(forName: staleSuiteName)?["AppleLanguages"] == nil)
    }

    @Test("languagePreferenceDidChange fires strictly after defaults are written and ignores redundant sets")
    func languagePreferenceDidChangeFiresAfterWrite() throws {
        let (defaults, suiteName) = try Self.makeIsolatedDefaults(prefix: "lang.publisher")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(
            defaults: defaults,
            systemPreferredLanguagesProvider: { ["zh-Hans-CN"] }
        )

        var willChangeCount = 0
        var didChangeEvents: [(preference: AppLanguagePreference, observedInSettings: AppLanguagePreference, appleLanguages: [String]?)] = []

        let willChangeCancellable = settings.objectWillChange.sink {
            willChangeCount += 1
        }
        let didChangeCancellable = settings.languagePreferenceDidChange.sink { newValue in
            let persistedAppleLanguages = defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String]
            didChangeEvents.append((newValue, settings.languagePreference, persistedAppleLanguages))
        }
        defer {
            willChangeCancellable.cancel()
            didChangeCancellable.cancel()
        }

        // Setting the already-active default (.system) must not emit redundant notifications.
        settings.languagePreference = .system
        #expect(willChangeCount == 0)
        #expect(didChangeEvents.isEmpty)

        // Switching to .en must fire post-write with both keys already updated.
        settings.languagePreference = .en
        #expect(willChangeCount == 1)
        #expect(didChangeEvents.count == 1)
        #expect(didChangeEvents[0].preference == .en)
        #expect(didChangeEvents[0].observedInSettings == .en)
        #expect(didChangeEvents[0].appleLanguages == ["en"])
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["en"])

        // Setting .en again must not emit redundant notifications.
        settings.languagePreference = .en
        #expect(willChangeCount == 1)
        #expect(didChangeEvents.count == 1)

        // Switching back to .system must remove AppleLanguages before emitting.
        settings.languagePreference = .system
        #expect(willChangeCount == 2)
        #expect(didChangeEvents.count == 2)
        #expect(didChangeEvents[1].preference == .system)
        #expect(didChangeEvents[1].observedInSettings == .system)
        #expect(didChangeEvents[1].appleLanguages == nil)
    }

    @MainActor
    @Test("KeyboardShortcuts runtime localizationLanguageCode switches recorder and shortcut strings across en, zh-Hans, and zh-TW")
    func keyboardShortcutsRuntimeLocalizationOverride() {
        defer { KeyboardShortcuts.localizationLanguageCode = nil }

        let testName = KeyboardShortcuts.Name("justhighlights_test_l10n_\(UUID().uuidString)")
        let spaceShortcut = KeyboardShortcuts.Shortcut(.space, modifiers: [.command])

        KeyboardShortcuts.localizationLanguageCode = "en"
        #expect(KeyboardShortcuts.localizationLanguageCode == "en")
        #expect(spaceShortcut.description == "⌘Space")
        #expect(KeyboardShortcuts.RecorderCocoa(for: testName).placeholderString == "Record Shortcut")

        KeyboardShortcuts.localizationLanguageCode = "zh-Hans"
        #expect(KeyboardShortcuts.localizationLanguageCode == "zh-Hans")
        #expect(spaceShortcut.description == "⌘空格")
        #expect(KeyboardShortcuts.RecorderCocoa(for: testName).placeholderString == "设置快捷键")

        KeyboardShortcuts.localizationLanguageCode = "zh-TW"
        #expect(KeyboardShortcuts.localizationLanguageCode == "zh-TW")
        #expect(spaceShortcut.description == "⌘空格")
        #expect(KeyboardShortcuts.RecorderCocoa(for: testName).placeholderString == "設定快速鍵")

        KeyboardShortcuts.localizationLanguageCode = "xx-NONEXISTENT"
        #expect(!(KeyboardShortcuts.RecorderCocoa(for: testName).placeholderString ?? "").isEmpty)

        KeyboardShortcuts.localizationLanguageCode = nil
        #expect(KeyboardShortcuts.localizationLanguageCode == nil)
        #expect(!(KeyboardShortcuts.RecorderCocoa(for: testName).placeholderString ?? "").isEmpty)
    }
}
