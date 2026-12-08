import Foundation

public enum MarkdownExporter {
    public static func formatSingle(_ detail: HighlightDetail) -> String {
        var sections: [String] = [blockquote(detail.highlight.quote)]

        let trimmedNote = detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            sections.append("批注：\(trimmedNote)")
        }

        var footerLines: [String] = []
        let tagTokens = detail.tags
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { "#\($0)" }
        if !tagTokens.isEmpty {
            footerLines.append(tagTokens.joined(separator: " "))
        }
        footerLines.append("— \(sourceReference(for: detail.source))")
        sections.append(footerLines.joined(separator: "\n"))

        return sections.joined(separator: "\n\n")
    }

    public static func formatSource(
        _ source: Source,
        highlights: [HighlightDetail],
        exportedAt: Date = Date()
    ) -> String {
        let sortedHighlights = highlights.sorted { lhs, rhs in
            if lhs.highlight.createdAt != rhs.highlight.createdAt {
                return lhs.highlight.createdAt < rhs.highlight.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var tagByNormalized: [String: String] = [:]
        for detail in sortedHighlights {
            for tag in detail.tags {
                let display = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !display.isEmpty else { continue }
                let key = tag.normalizedName.isEmpty ? display.lowercased() : tag.normalizedName
                if tagByNormalized[key] == nil {
                    tagByNormalized[key] = display
                }
            }
        }

        let sortedTags = tagByNormalized
            .sorted { lhs, rhs in
                if lhs.key != rhs.key {
                    return lhs.key < rhs.key
                }
                return lhs.value < rhs.value
            }
            .map { yamlFlowScalar($0.value) }

        var frontmatter: [String] = [
            "---",
            "title: \(yamlQuoted(source.title))",
            "source_type: \(source.kind.rawValue)"
        ]
        if let url = source.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            frontmatter.append("url: \(yamlQuoted(url))")
        }
        if let filePath = source.filePath?.trimmingCharacters(in: .whitespacesAndNewlines), !filePath.isEmpty {
            frontmatter.append("file: \(yamlQuoted(filePath))")
        }
        frontmatter.append("app: \(yamlQuoted(source.displayAppName))")
        frontmatter.append("tags: [\(sortedTags.joined(separator: ", "))]")
        frontmatter.append("exported_at: \(yamlQuoted(formatISO8601(exportedAt)))")
        frontmatter.append("---")

        let headingTitle = singleLine(source.title)
        let heading = headingTitle.isEmpty ? "# Untitled" : "# \(headingTitle)"
        var documentParts: [String] = [frontmatter.joined(separator: "\n"), heading]

        if !sortedHighlights.isEmpty {
            let timestampFormatter = DateFormatter()
            timestampFormatter.locale = Locale(identifier: "en_US_POSIX")
            timestampFormatter.dateFormat = "yyyy-MM-dd HH:mm"

            let highlightBlocks = sortedHighlights.map { detail -> String in
                var parts: [String] = [blockquote(detail.highlight.quote)]

                let trimmedNote = detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedNote.isEmpty {
                    parts.append("**Note:** \(trimmedNote)")
                }

                let formattedTags = detail.tags
                    .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .map { "`#\($0)`" }
                let timestamp = timestampFormatter.string(from: detail.highlight.createdAt)
                if !formattedTags.isEmpty {
                    parts.append("\(formattedTags.joined(separator: " ")) · \(timestamp)")
                } else {
                    parts.append(timestamp)
                }

                return parts.joined(separator: "\n\n")
            }

            documentParts.append(highlightBlocks.joined(separator: "\n\n---\n\n"))
        }

        return documentParts.joined(separator: "\n\n") + "\n"
    }

    public static func safeFileName(forTitle title: String, existingNames: Set<String>) -> String {
        let normalizedNewlines = title.replacingOccurrences(of: "\r\n", with: "\n")

        var replaced = ""
        replaced.reserveCapacity(normalizedNewlines.count)
        for scalar in normalizedNewlines.unicodeScalars {
            switch scalar {
            case "/", ":", "\0", "\n", "\r":
                replaced.append("-")
            default:
                replaced.unicodeScalars.append(scalar)
            }
        }

        let collapsedWhitespace = replaced
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        var stem = collapsedWhitespace
        while let first = stem.first, first == "." || first.isWhitespace {
            stem.removeFirst()
        }
        stem = stem.trimmingCharacters(in: .whitespaces)

        if stem.count > 80 {
            stem = String(stem.prefix(80)).trimmingCharacters(in: .whitespaces)
        }

        if stem.isEmpty {
            stem = "Untitled"
        }

        let lowercasedExisting = Set(existingNames.map { $0.lowercased() })
        let baseCandidate = "\(stem).md"
        if !lowercasedExisting.contains(baseCandidate.lowercased()) {
            return baseCandidate
        }

        var suffix = 2
        while true {
            let candidate = "\(stem)-\(suffix).md"
            if !lowercasedExisting.contains(candidate.lowercased()) {
                return candidate
            }
            suffix += 1
        }
    }

    private static func blockquote(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                line.trimmingCharacters(in: .whitespaces).isEmpty ? ">" : "> \(line)"
            }
            .joined(separator: "\n")
    }

    private static func singleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sourceReference(for source: Source) -> String {
        let displayTitle = singleLine(source.title)
        let escapedTitle = escapeMarkdownLinkText(displayTitle)

        if let rawURL = source.url?.trimmingCharacters(in: .whitespacesAndNewlines), !rawURL.isEmpty {
            return "[\(escapedTitle)](\(escapeMarkdownLinkDestination(rawURL)))"
        }

        if let rawFilePath = source.filePath?.trimmingCharacters(in: .whitespacesAndNewlines), !rawFilePath.isEmpty {
            return "[\(escapedTitle)](\(fileURLString(forPath: rawFilePath)))"
        }

        return displayTitle
    }

    private static func escapeMarkdownLinkText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private static func escapeMarkdownLinkDestination(_ destination: String) -> String {
        destination
            .replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
    }

    private static func fileURLString(forPath path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let raw = URL(fileURLWithPath: expanded, isDirectory: false).absoluteString
        return escapeMarkdownLinkDestination(raw)
    }

    private static func formatISO8601(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    private static func yamlQuoted(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.count + 2)
        escaped.append("\"")
        for scalar in value.unicodeScalars {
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
            case "\0":
                escaped.append("\\0")
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    escaped.append(String(format: "\\u%04X", scalar.value))
                } else {
                    escaped.unicodeScalars.append(scalar)
                }
            }
        }
        escaped.append("\"")
        return escaped
    }

    private static func yamlFlowScalar(_ value: String) -> String {
        guard !value.isEmpty else {
            return yamlQuoted(value)
        }

        let reservedWords: Set<String> = ["true", "false", "null", "~", "yes", "no", "on", "off"]
        if reservedWords.contains(value.lowercased()) {
            return yamlQuoted(value)
        }

        if value.first?.isWhitespace == true || value.last?.isWhitespace == true {
            return yamlQuoted(value)
        }

        let leadingIndicators: Set<Character> = ["-", "?", ":", ",", "[", "]", "{", "}", "#", "&", "*", "!", "|", ">", "'", "\"", "%", "@", "`"]
        if let first = value.first, leadingIndicators.contains(first) {
            return yamlQuoted(value)
        }

        for scalar in value.unicodeScalars {
            switch scalar {
            case ",", "[", "]", "{", "}", ":", "#", "\"", "'", "\\", "\n", "\r", "\t", "\0":
                return yamlQuoted(value)
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    return yamlQuoted(value)
                }
            }
        }

        return value
    }
}
