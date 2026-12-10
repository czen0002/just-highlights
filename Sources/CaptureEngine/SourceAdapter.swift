import CoreModel
import Foundation

public struct FrontmostAppInfo: Equatable, Sendable {
    public let pid: pid_t
    public let name: String
    public let bundleID: String

    public init(pid: pid_t, name: String, bundleID: String) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
    }
}

public protocol AppleScriptRunner: Sendable {
    func run(_ script: String) -> String?
}

public final class LiveAppleScriptRunner: AppleScriptRunner, Sendable {
    private let executionLock = NSLock()

    public init() {}

    public func run(_ script: String) -> String? {
        executionLock.withLock {
            guard let appleScript = NSAppleScript(source: script) else {
                return nil
            }
            var errorInfo: NSDictionary?
            let descriptor = appleScript.executeAndReturnError(&errorInfo)
            guard errorInfo == nil else {
                return nil
            }
            guard let output = descriptor.stringValue, !output.isEmpty else {
                return nil
            }
            return output
        }
    }
}

public protocol SourceAdapter: Sendable {
    func canHandle(bundleID: String) -> Bool
    func resolve(
        app: FrontmostAppInfo,
        ax: any AccessibilityClient,
        scriptRunner: any AppleScriptRunner
    ) -> CapturedSource
}

internal enum SourceAdapterUtilities {
    private static let titleSeparators = [" — ", " - ", " – "]
    private static let leadingSeparatorPrefixes = ["— ", "- ", "– "]

    static func escapeAppleScriptString(_ raw: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(raw.count)
        for scalar in raw.unicodeScalars {
            switch scalar {
            case "\\":
                escaped.append("\\\\")
            case "\"":
                escaped.append("\\\"")
            case "\n":
                escaped.append("\\n")
            case "\r":
                escaped.append("\\r")
            case "\t":
                escaped.append("\\t")
            default:
                escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }

    static func cleanWindowTitle(
        _ rawTitle: String?,
        strippingAppNames appNames: [String],
        fallback: String
    ) -> String {
        cleanWindowTitleOptional(rawTitle, strippingAppNames: appNames) ?? fallback
    }

    static func cleanWindowTitleOptional(
        _ rawTitle: String?,
        strippingAppNames appNames: [String]
    ) -> String? {
        guard let rawTitle else {
            return nil
        }
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        var uniqueNames: [String] = []
        for rawName in appNames {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && !uniqueNames.contains(name) {
                uniqueNames.append(name)
            }
        }

        for name in uniqueNames {
            if trimmed == name {
                return nil
            }
            for prefix in leadingSeparatorPrefixes {
                if trimmed == "\(prefix)\(name)" {
                    return nil
                }
            }
            for separator in titleSeparators {
                let suffix = "\(separator)\(name)"
                if trimmed.hasSuffix(suffix) {
                    let stripped = String(trimmed.dropLast(suffix.count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if stripped.isEmpty || uniqueNames.contains(stripped) {
                        return nil
                    }
                    return stripped
                }
            }
        }

        return trimmed
    }

    static func parseScriptURLAndTitle(_ rawOutput: String?) -> (url: String?, title: String?) {
        guard let rawOutput else {
            return (nil, nil)
        }
        let normalized = rawOutput
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let urlPart: String
        let titlePart: String?
        if let newlineIndex = normalized.firstIndex(of: "\n") {
            urlPart = String(normalized[..<newlineIndex])
            titlePart = String(normalized[normalized.index(after: newlineIndex)...])
        } else {
            urlPart = normalized
            titlePart = nil
        }

        let trimmedURL = urlPart.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = titlePart?.trimmingCharacters(in: .whitespacesAndNewlines)

        let url = (!trimmedURL.isEmpty && trimmedURL.caseInsensitiveCompare("missing value") != .orderedSame)
            ? trimmedURL
            : nil
        let title: String?
        if let trimmedTitle,
           !trimmedTitle.isEmpty,
           trimmedTitle.caseInsensitiveCompare("missing value") != .orderedSame {
            title = trimmedTitle
        } else {
            title = nil
        }
        return (url, title)
    }
}
