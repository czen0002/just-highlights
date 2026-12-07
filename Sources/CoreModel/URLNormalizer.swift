import Foundation

public enum URLNormalizer {
    private static let trackingParams: Set<String> = [
        "fbclid",
        "gclid",
        "spm",
        "ref"
    ]

    public static func normalizeURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return nil
        }
        guard let scheme = components.scheme, !scheme.isEmpty,
              let host = components.host, !host.isEmpty else {
            return nil
        }

        components.scheme = scheme.lowercased()
        components.host = host.lowercased()
        components.fragment = nil

        if let queryItems = components.queryItems {
            let filtered = queryItems.filter { item in
                let lowerName = item.name.lowercased()
                return !lowerName.hasPrefix("utm_") && !trackingParams.contains(lowerName)
            }
            if filtered.isEmpty {
                components.queryItems = nil
            } else {
                components.queryItems = filtered.sorted { lhs, rhs in
                    if lhs.name != rhs.name {
                        return lhs.name < rhs.name
                    }
                    return (lhs.value ?? "") < (rhs.value ?? "")
                }
            }
        }

        return components.string
    }

    public static func canonicalKey(
        kind: SourceKind,
        url: String?,
        filePath: String?,
        appBundleID: String,
        cleanedTitle: String
    ) -> String {
        switch kind {
        case .web:
            if let url, let normalized = normalizeURL(url) {
                return "web:\(normalized)"
            }
            return "app:\(appBundleID):\(cleanedTitle)"
        case .pdf:
            if let filePath {
                let trimmedPath = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedPath.isEmpty {
                    let standardized = (trimmedPath as NSString).standardizingPath
                    return "file:\(standardized)"
                }
            }
            return "app:\(appBundleID):\(cleanedTitle)"
        case .app:
            return "app:\(appBundleID):\(cleanedTitle)"
        }
    }
}
