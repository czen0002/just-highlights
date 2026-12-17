import AppLocalization
import Combine
import Foundation

public protocol CaptureSettingsProviding: Sendable {
    var cleanPDFLineBreaks: Bool { get }
}

public final class AppSettings: ObservableObject, CaptureSettingsProviding, @unchecked Sendable {
    private enum Keys {
        static let cleanPDFLineBreaks = "justhighlights.settings.cleanPDFLineBreaks"
        static let showDockIcon = "justhighlights.settings.showDockIcon"
        static let hasCompletedOnboarding = "justhighlights.settings.hasCompletedOnboarding"
        static let languagePreference = "justhighlights.settings.languagePreference"
        static let appleLanguages = "AppleLanguages"
    }

    private let defaults: UserDefaults
    private let systemPreferredLanguagesProvider: @Sendable () -> [String]

    public let launchResolvedLanguage: ResolvedLanguage
    public let languagePreferenceDidChange = PassthroughSubject<AppLanguagePreference, Never>()

    public init(
        defaults: UserDefaults = .standard,
        systemPreferredLanguagesProvider: @escaping @Sendable () -> [String] = {
            ResolvedLanguage.systemPreferredLanguages()
        },
        launchPreferredLanguages: [String]? = nil
    ) {
        self.defaults = defaults
        self.systemPreferredLanguagesProvider = systemPreferredLanguagesProvider

        let effectiveLaunchLanguages: [String]
        if let launchPreferredLanguages {
            effectiveLaunchLanguages = launchPreferredLanguages
        } else if let appAppleLanguages = Self.appOverriddenAppleLanguages(in: defaults),
                  !appAppleLanguages.isEmpty {
            effectiveLaunchLanguages = appAppleLanguages
        } else {
            effectiveLaunchLanguages = systemPreferredLanguagesProvider()
        }
        self.launchResolvedLanguage = ResolvedLanguage.resolve(preferredLanguages: effectiveLaunchLanguages)
    }

    public var cleanPDFLineBreaks: Bool {
        get {
            defaults.object(forKey: Keys.cleanPDFLineBreaks) as? Bool ?? true
        }
        set {
            let previous = defaults.object(forKey: Keys.cleanPDFLineBreaks) as? Bool ?? true
            if previous != newValue {
                objectWillChange.send()
            }
            defaults.set(newValue, forKey: Keys.cleanPDFLineBreaks)
        }
    }

    public var showDockIcon: Bool {
        get {
            defaults.object(forKey: Keys.showDockIcon) as? Bool ?? true
        }
        set {
            let previous = defaults.object(forKey: Keys.showDockIcon) as? Bool ?? true
            if previous != newValue {
                objectWillChange.send()
            }
            defaults.set(newValue, forKey: Keys.showDockIcon)
        }
    }

    public var hasCompletedOnboarding: Bool {
        get {
            defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        }
        set {
            let previous = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
            if previous != newValue {
                objectWillChange.send()
            }
            defaults.set(newValue, forKey: Keys.hasCompletedOnboarding)
        }
    }

    public var languagePreference: AppLanguagePreference {
        get {
            Self.storedLanguagePreference(in: defaults)
        }
        set {
            let previous = languagePreference
            if previous == newValue {
                if newValue == .system, Self.appOverriddenAppleLanguages(in: defaults) != nil {
                    defaults.removeObject(forKey: Keys.appleLanguages)
                }
                return
            }
            objectWillChange.send()
            defaults.set(newValue.rawValue, forKey: Keys.languagePreference)
            switch newValue {
            case .system:
                defaults.removeObject(forKey: Keys.appleLanguages)
            case .zhHans, .zhHant, .en:
                defaults.set([newValue.rawValue], forKey: Keys.appleLanguages)
            }
            languagePreferenceDidChange.send(newValue)
        }
    }

    public var resolvedLanguage: ResolvedLanguage {
        switch languagePreference {
        case .system:
            return ResolvedLanguage.resolve(preferredLanguages: systemPreferredLanguagesProvider())
        case .zhHans:
            return .zhHans
        case .zhHant:
            return .zhHant
        case .en:
            return .en
        }
    }

    public var needsRestartForSystemChrome: Bool {
        resolvedLanguage != launchResolvedLanguage
    }

    private static func storedLanguagePreference(in defaults: UserDefaults) -> AppLanguagePreference {
        guard let raw = defaults.string(forKey: Keys.languagePreference),
              let preference = AppLanguagePreference(rawValue: raw) else {
            return .system
        }
        return preference
    }

    /// Reads an app/suite-level `AppleLanguages` override without falsely treating the
    /// inherited macOS `UserDefaults.globalDomain` fallback as an app override.
    private static func appOverriddenAppleLanguages(in defaults: UserDefaults) -> [String]? {
        if let argLanguages = defaults.volatileDomain(forName: UserDefaults.argumentDomain)[Keys.appleLanguages] as? [String],
           !argLanguages.isEmpty {
            return argLanguages
        }

        if defaults === UserDefaults.standard,
           let bundleID = Bundle.main.bundleIdentifier {
            if let appDomainLanguages = defaults.persistentDomain(forName: bundleID)?[Keys.appleLanguages] as? [String],
               !appDomainLanguages.isEmpty {
                return appDomainLanguages
            }
            return nil
        }

        guard let effectiveLanguages = defaults.stringArray(forKey: Keys.appleLanguages),
              !effectiveLanguages.isEmpty else {
            return nil
        }

        let globalLanguages = defaults.persistentDomain(forName: UserDefaults.globalDomain)?[Keys.appleLanguages] as? [String]
        if effectiveLanguages != globalLanguages {
            return effectiveLanguages
        }

        let storedPreference = storedLanguagePreference(in: defaults)
        if storedPreference != .system, effectiveLanguages == [storedPreference.rawValue] {
            return effectiveLanguages
        }

        return nil
    }
}
