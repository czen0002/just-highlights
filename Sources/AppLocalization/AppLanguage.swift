import Foundation

public enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"

    public var id: String { rawValue }

    public func displayName(in language: ResolvedLanguage) -> String {
        switch self {
        case .system:
            return L10n.App.followSystem(language: language)
        case .zhHans:
            return "简体中文"
        case .zhHant:
            return "繁體中文"
        case .en:
            return "English"
        }
    }
}

public enum ResolvedLanguage: String, CaseIterable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"

    public var id: String { rawValue }

    /// Directory name (without `.lproj`) inside `AppLocalization`'s resource bundle.
    public var lprojName: String { rawValue }

    /// `.lproj` code used by the vendored `KeyboardShortcuts` package (uses `zh-TW` for Traditional Chinese).
    public var keyboardShortcutsCode: String {
        switch self {
        case .zhHans:
            return "zh-Hans"
        case .zhHant:
            return "zh-TW"
        case .en:
            return "en"
        }
    }

    public static func resolve(preferredLanguages: [String]) -> ResolvedLanguage {
        for raw in preferredLanguages {
            let normalized = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "_", with: "-")
            guard !normalized.isEmpty else { continue }

            if matchesLanguagePrefix(normalized, "zh-hant")
                || matchesLanguagePrefix(normalized, "zh-tw")
                || matchesLanguagePrefix(normalized, "zh-hk")
                || matchesLanguagePrefix(normalized, "zh-mo") {
                return .zhHant
            }

            if matchesLanguagePrefix(normalized, "zh-hans")
                || matchesLanguagePrefix(normalized, "zh-cn")
                || matchesLanguagePrefix(normalized, "zh-sg")
                || normalized == "zh" {
                return .zhHans
            }

            if matchesLanguagePrefix(normalized, "en") {
                return .en
            }
        }

        return .en
    }

    public static func systemPreferredLanguages(from defaults: UserDefaults = .standard) -> [String] {
        if let globalDomain = defaults.persistentDomain(forName: UserDefaults.globalDomain),
           let languages = globalDomain["AppleLanguages"] as? [String],
           !languages.isEmpty {
            return languages
        }
        return Locale.preferredLanguages
    }

    private static func matchesLanguagePrefix(_ normalized: String, _ prefix: String) -> Bool {
        normalized == prefix || normalized.hasPrefix(prefix + "-")
    }
}
