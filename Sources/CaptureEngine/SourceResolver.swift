import CoreModel
import Foundation

public protocol SourceResolving: Sendable {
    func resolve(app: FrontmostAppInfo) -> CapturedSource
}

public final class SourceResolver: SourceResolving, Sendable {
    private let adapters: [any SourceAdapter]
    private let fallback: any SourceAdapter
    private let ax: any AccessibilityClient
    private let scriptRunner: any AppleScriptRunner

    public init(
        adapters: [any SourceAdapter],
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner,
        fallback: any SourceAdapter = GenericWindowAdapter()
    ) {
        self.adapters = adapters
        self.fallback = fallback
        self.ax = ax
        self.scriptRunner = scriptRunner
    }

    public static func makeDefault(
        ax: any AccessibilityClient = LiveAccessibilityClient(),
        scriptRunner: any AppleScriptRunner = LiveAppleScriptRunner(),
        openFileInspector: any ProcessOpenFileInspecting = LiveProcessOpenFileInspector()
    ) -> SourceResolver {
        SourceResolver(
            adapters: [
                SafariAdapter(),
                ChromiumAdapter(),
                FirefoxAdapter(),
                PDFReaderAdapter(openFileInspector: openFileInspector),
                GenericWindowAdapter()
            ],
            ax: ax,
            scriptRunner: scriptRunner
        )
    }

    public func resolve(app: FrontmostAppInfo) -> CapturedSource {
        let adapter = adapters.first { $0.canHandle(bundleID: app.bundleID) } ?? fallback
        return adapter.resolve(app: app, ax: ax, scriptRunner: scriptRunner)
    }
}
