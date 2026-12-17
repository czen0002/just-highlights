import AppLocalization
import Foundation
import SwiftUI

private struct AppLanguageEnvironmentKey: EnvironmentKey {
    static var defaultValue: ResolvedLanguage {
        AppLocalization.activeLanguage
    }
}

extension EnvironmentValues {
    public var appLanguage: ResolvedLanguage {
        get { self[AppLanguageEnvironmentKey.self] }
        set { self[AppLanguageEnvironmentKey.self] = newValue }
    }
}

extension Notification.Name {
    public static let justHighlightsFlushPendingEdits = Notification.Name("justhighlights.flushPendingEdits")
}
