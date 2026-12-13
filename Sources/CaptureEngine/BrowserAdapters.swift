import CoreModel
import Foundation

public struct SafariAdapter: SourceAdapter, Sendable {
    public init() {}

    public func canHandle(bundleID: String) -> Bool {
        bundleID == "com.apple.Safari"
    }

    public func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource {
        let script = """
        tell application "Safari"
            if (count of documents) > 0 then
                set rawURL to URL of front document
                if rawURL is missing value then set rawURL to ""
                set rawTitle to name of front document
                if rawTitle is missing value then set rawTitle to ""
                return (rawURL as text) & "\\n" & (rawTitle as text)
            end if
        end tell
        """
        let parsed = SourceAdapterUtilities.parseScriptURLAndTitle(scriptRunner.run(script))
        let fallbackTitle = SourceAdapterUtilities.cleanWindowTitle(
            ax.focusedWindowTitle(pid: app.pid),
            strippingAppNames: [app.name, "Safari"],
            fallback: app.name
        )
        let title = parsed.title ?? fallbackTitle
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .web,
            url: parsed.url,
            filePath: nil,
            appBundleID: app.bundleID,
            cleanedTitle: title
        )

        return CapturedSource(
            kind: .web,
            title: title,
            url: parsed.url,
            filePath: nil,
            appName: Source.webBrowserAppName,
            appBundleID: app.bundleID,
            canonicalKey: canonicalKey
        )
    }
}

public struct ChromiumAdapter: SourceAdapter, Sendable {
    public static let supportedBundleIDs: Set<String> = [
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "com.operasoftware.OperaGX",
        "com.operasoftware.OperaNext",
        "com.operasoftware.OperaDeveloper"
    ]

    public init() {}

    public func canHandle(bundleID: String) -> Bool {
        Self.supportedBundleIDs.contains(bundleID)
    }

    public func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource {
        let escapedAppName = SourceAdapterUtilities.escapeAppleScriptString(app.name)
        let script = """
        tell application "\(escapedAppName)"
            if (count of windows) > 0 then
                set rawURL to URL of active tab of front window
                if rawURL is missing value then set rawURL to ""
                set rawTitle to title of active tab of front window
                if rawTitle is missing value then set rawTitle to ""
                return (rawURL as text) & "\\n" & (rawTitle as text)
            end if
        end tell
        """
        let parsed = SourceAdapterUtilities.parseScriptURLAndTitle(scriptRunner.run(script))
        let fallbackTitle = SourceAdapterUtilities.cleanWindowTitle(
            ax.focusedWindowTitle(pid: app.pid),
            strippingAppNames: [app.name],
            fallback: app.name
        )
        let title = parsed.title ?? fallbackTitle
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .web,
            url: parsed.url,
            filePath: nil,
            appBundleID: app.bundleID,
            cleanedTitle: title
        )

        return CapturedSource(
            kind: .web,
            title: title,
            url: parsed.url,
            filePath: nil,
            appName: Source.webBrowserAppName,
            appBundleID: app.bundleID,
            canonicalKey: canonicalKey
        )
    }
}

public struct FirefoxAdapter: SourceAdapter, Sendable {
    public static let supportedBundleIDs: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly"
    ]

    public init() {}

    public func canHandle(bundleID: String) -> Bool {
        Self.supportedBundleIDs.contains(bundleID)
    }

    public func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource {
        let title = SourceAdapterUtilities.cleanWindowTitle(
            ax.focusedWindowTitle(pid: app.pid),
            strippingAppNames: [
                "Mozilla Firefox",
                "Firefox Developer Edition",
                "Firefox Nightly",
                app.name
            ],
            fallback: app.name
        )
        let rawURL = ax.firefoxAddressBarURL(pid: app.pid)
        let url = rawURL.flatMap { LiveAccessibilityClient.extractBrowserURL(from: $0) }
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .web,
            url: url,
            filePath: nil,
            appBundleID: app.bundleID,
            cleanedTitle: title
        )

        return CapturedSource(
            kind: .web,
            title: title,
            url: url,
            filePath: nil,
            appName: Source.webBrowserAppName,
            appBundleID: app.bundleID,
            canonicalKey: canonicalKey
        )
    }
}
