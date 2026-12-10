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

    private static let titleSuffixDelimiters = [" (", " [", " — ", " - ", " – "]

    private let openFileInspector: any ProcessOpenFileInspecting

    public init(openFileInspector: any ProcessOpenFileInspecting = LiveProcessOpenFileInspector()) {
        self.openFileInspector = openFileInspector
    }

    public func canHandle(bundleID: String) -> Bool {
        Self.supportedBundleIDs.contains(bundleID)
    }

    public func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource {
        let rawWindowTitle = ax.focusedWindowTitle(pid: app.pid)
        let cleanedWindowTitle = SourceAdapterUtilities.cleanWindowTitleOptional(
            rawWindowTitle,
            strippingAppNames: [app.name]
        )

        let rawAXPath = ax.focusedWindowDocumentPath(pid: app.pid)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryPath = (rawAXPath?.isEmpty == false) ? rawAXPath : nil

        let filePath: String?
        if let primaryPath {
            filePath = primaryPath
        } else {
            let candidates = openFileInspector.openPDFFilePaths(pid: app.pid)
            filePath = Self.matchOpenPDFPath(
                candidates: candidates,
                cleanedWindowTitle: cleanedWindowTitle
            )
        }

        let documentFallbackTitle: String
        if let filePath {
            let baseName = (filePath as NSString).lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            documentFallbackTitle = baseName.isEmpty ? app.name : baseName
        } else {
            documentFallbackTitle = app.name
        }

        let title = cleanedWindowTitle ?? documentFallbackTitle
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

    internal static func matchOpenPDFPath(
        candidates: [String],
        cleanedWindowTitle: String?
    ) -> String? {
        let filteredCandidates = LiveProcessOpenFileInspector.filterCandidatePDFPaths(candidates)
        guard !filteredCandidates.isEmpty else { return nil }

        let normalizedTitle = cleanedWindowTitle.map(Self.normalizeForComparison)
        if let normalizedTitle, !normalizedTitle.isEmpty {
            let entries = filteredCandidates.map { path -> (path: String, normalizedFileName: String, normalizedStem: String) in
                let fileName = (path as NSString).lastPathComponent
                let stem: String
                if fileName.lowercased().hasSuffix(".pdf") {
                    stem = String(fileName.dropLast(4))
                } else {
                    stem = fileName
                }
                return (
                    path: path,
                    normalizedFileName: Self.normalizeForComparison(fileName),
                    normalizedStem: Self.normalizeForComparison(stem)
                )
            }

            // Tier 1: Exact match against normalized filename or stem.
            let exactMatches = entries.filter { entry in
                normalizedTitle == entry.normalizedFileName
                    || (!entry.normalizedStem.isEmpty && normalizedTitle == entry.normalizedStem)
            }
            if !exactMatches.isEmpty {
                return exactMatches.count == 1 ? exactMatches[0].path : nil
            }

            // Tier 2: Title starts with normalized filename or stem followed by a trailing suffix delimiter.
            var suffixMatches: [(path: String, prefixLength: Int)] = []
            for entry in entries {
                var bestPrefixLength = 0
                for base in [entry.normalizedFileName, entry.normalizedStem] where !base.isEmpty {
                    for delimiter in Self.titleSuffixDelimiters {
                        let prefix = base + delimiter
                        if normalizedTitle.hasPrefix(prefix) {
                            bestPrefixLength = max(bestPrefixLength, prefix.count)
                        }
                    }
                }
                if bestPrefixLength > 0 {
                    suffixMatches.append((entry.path, bestPrefixLength))
                }
            }
            if let maxPrefixLength = suffixMatches.map(\.prefixLength).max() {
                let bestMatches = suffixMatches.filter { $0.prefixLength == maxPrefixLength }
                return bestMatches.count == 1 ? bestMatches[0].path : nil
            }
        }

        // Tier 3: Single open PDF fallback (e.g. internal PDF metadata title or missing window title).
        if filteredCandidates.count == 1 {
            return filteredCandidates[0]
        }

        return nil
    }

    private static func normalizeForComparison(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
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
