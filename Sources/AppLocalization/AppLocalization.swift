import Foundation

public enum AppLocalization {
    private static let missingSentinel = "__APP_LOCALIZATION_MISSING_KEY__"

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var currentLanguage: ResolvedLanguage
        private var bundleCache: [ResolvedLanguage: Bundle] = [:]

        init() {
            self.currentLanguage = ResolvedLanguage.resolve(
                preferredLanguages: ResolvedLanguage.systemPreferredLanguages()
            )
        }

        var activeLanguage: ResolvedLanguage {
            lock.lock()
            defer { lock.unlock() }
            return currentLanguage
        }

        func setActiveLanguage(_ language: ResolvedLanguage) {
            lock.lock()
            currentLanguage = language
            lock.unlock()
        }

        func bundle(for language: ResolvedLanguage) -> Bundle? {
            lock.lock()
            if let cached = bundleCache[language] {
                lock.unlock()
                return cached
            }
            lock.unlock()

            guard let path = Bundle.module.path(forResource: language.lprojName, ofType: "lproj"),
                  let loaded = Bundle(path: path) else {
                return nil
            }

            lock.lock()
            bundleCache[language] = loaded
            lock.unlock()
            return loaded
        }
    }

    private static let state = State()

    public static var activeLanguage: ResolvedLanguage {
        state.activeLanguage
    }

    public static func setActiveLanguage(_ language: ResolvedLanguage) {
        state.setActiveLanguage(language)
    }

    public static func withLanguage<T>(
        _ language: ResolvedLanguage,
        perform body: () throws -> T
    ) rethrows -> T {
        let previous = activeLanguage
        setActiveLanguage(language)
        defer { setActiveLanguage(previous) }
        return try body()
    }

    public static func string(_ key: String, language: ResolvedLanguage? = nil) -> String {
        let target = language ?? activeLanguage

        if let value = lookup(key: key, in: target) {
            return value
        }
        if target != .en, let fallback = lookup(key: key, in: .en) {
            return fallback
        }
        return key
    }

    public static func formatted(
        _ key: String,
        language: ResolvedLanguage? = nil,
        _ args: CVarArg...
    ) -> String {
        let target = language ?? activeLanguage
        let template = string(key, language: target)
        return String(
            format: template,
            locale: Locale(identifier: target.rawValue),
            arguments: args
        )
    }

    public static func stringsTable(for language: ResolvedLanguage) -> [String: String]? {
        guard let subBundle = state.bundle(for: language),
              let url = subBundle.url(forResource: "Localizable", withExtension: "strings"),
              let dictionary = NSDictionary(contentsOf: url) as? [String: String] else {
            return nil
        }
        return dictionary
    }

    private static func lookup(key: String, in language: ResolvedLanguage) -> String? {
        guard let subBundle = state.bundle(for: language) else {
            return nil
        }
        let value = subBundle.localizedString(
            forKey: key,
            value: missingSentinel,
            table: "Localizable"
        )
        return value == missingSentinel ? nil : value
    }
}
