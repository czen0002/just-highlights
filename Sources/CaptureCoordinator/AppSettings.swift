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
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
}
