import Foundation

public enum PDFTextCleaner {
    public static func clean(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            return ""
        }

        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        var paragraphs: [[String]] = []
        var currentParagraph: [String] = []

        for rawLine in rawLines {
            let line = stripTrailingHorizontalWhitespace(rawLine)
            if line.isEmpty {
                if !currentParagraph.isEmpty {
                    paragraphs.append(currentParagraph)
                    currentParagraph.removeAll(keepingCapacity: true)
                }
            } else {
                currentParagraph.append(line)
            }
        }
        if !currentParagraph.isEmpty {
            paragraphs.append(currentParagraph)
        }

        let cleanedParagraphs = paragraphs.map(cleanParagraph)
        return cleanedParagraphs
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanParagraph(_ lines: [String]) -> String {
        let joined = lines.joined(separator: "\n")
        let dehyphenated = joined.replacingOccurrences(
            of: "([A-Za-z])-\\n(?=[A-Za-z])",
            with: "$1",
            options: .regularExpression
        )

        let remainingLines = dehyphenated.split(separator: "\n", omittingEmptySubsequences: false)
        var result = ""
        for segment in remainingLines {
            let line = String(segment)
            if result.isEmpty {
                result = line
            } else if let prevScalar = result.unicodeScalars.last,
                      let nextScalar = line.unicodeScalars.first,
                      isCJKScalar(prevScalar) && isCJKScalar(nextScalar) {
                result += line
            } else {
                result += " " + line
            }
        }
        return result
    }

    private static func stripTrailingHorizontalWhitespace(_ line: Substring) -> String {
        var end = line.endIndex
        while end > line.startIndex {
            let prev = line.index(before: end)
            if line[prev] == " " || line[prev] == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(line[..<end])
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF,
             0x3400...0x4DBF,
             0x3000...0x303F,
             0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }
}
