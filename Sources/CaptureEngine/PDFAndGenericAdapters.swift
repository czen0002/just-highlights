import CoreModel
import Foundation

public struct PDFReaderAdapter: SourceAdapter, Sendable {
    public static let supportedBundleIDs: Set<String> = [
        "com.apple.Preview",
        "com.readdle.PDFExpert-Mac",
        "net.sourceforge.skim-app.skim",
        "org.zotero.zotero",
        "com.adobe.Reader",
        "com.adobe.Acrobat.Pro"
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
        let rawPath = ax.focusedWindowDocumentPath(pid: app.pid)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filePath = (rawPath?.isEmpty == false) ? rawPath : nil

        let documentFallbackTitle: String
        if let filePath {
            let baseName = (filePath as NSString).lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            documentFallbackTitle = baseName.isEmpty ? app.name : baseName
        } else {
            documentFallbackTitle = app.name
        }

        let title = SourceAdapterUtilities.cleanWindowTitle(
            ax.focusedWindowTitle(pid: app.pid),
            strippingAppNames: [app.name],
            fallback: documentFallbackTitle
        )
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .pdf,
            url: nil,
            filePath: filePath,
            appBundleID: app.bundleID,
            cleanedTitle: title
        )

        return CapturedSource(
            kind: .pdf,
            title: title,
            url: nil,
            filePath: filePath,
            appName: app.name,
            appBundleID: app.bundleID,
            canonicalKey: canonicalKey
        )
    }
}

public struct GenericWindowAdapter: SourceAdapter, Sendable {
    public init() {}

    public func canHandle(bundleID: String) -> Bool {
        true
    }

    public func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource {
        let title = SourceAdapterUtilities.cleanWindowTitle(
            ax.focusedWindowTitle(pid: app.pid),
            strippingAppNames: [app.name],
            fallback: app.name
        )
        let canonicalKey = URLNormalizer.canonicalKey(
            kind: .app,
            url: nil,
            filePath: nil,
            appBundleID: app.bundleID,
            cleanedTitle: title
        )

        return CapturedSource(
            kind: .app,
            title: title,
            url: nil,
            filePath: nil,
            appName: app.name,
            appBundleID: app.bundleID,
            canonicalKey: canonicalKey
        )
    }
}
