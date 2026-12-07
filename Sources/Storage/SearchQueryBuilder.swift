import Foundation

public enum SearchStrategy: Equatable, Sendable {
    case none
    case like(patterns: [String])
    case fts5(matchExpression: String)
    case combined(fts5MatchExpression: String, likePatterns: [String])
}

public enum SearchQueryBuilder {
    public static func strategy(for rawQuery: String) -> SearchStrategy {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .none
        }

        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        var ftsTokens: [String] = []
        var likePatterns: [String] = []

        for token in tokens {
            if token.count >= 3 {
                ftsTokens.append(quoteFTS5(token))
            } else {
                likePatterns.append("%\(escapeLike(token))%")
            }
        }

        switch (ftsTokens.isEmpty, likePatterns.isEmpty) {
        case (true, true):
            return .none
        case (true, false):
            return .like(patterns: likePatterns)
        case (false, true):
            return .fts5(matchExpression: ftsTokens.joined(separator: " "))
        case (false, false):
            return .combined(
                fts5MatchExpression: ftsTokens.joined(separator: " "),
                likePatterns: likePatterns
            )
        }
    }

    private static func escapeLike(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func quoteFTS5(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
