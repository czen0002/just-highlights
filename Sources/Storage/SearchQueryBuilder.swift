import Foundation

public enum SearchStrategy: Equatable, Sendable {
    case none
    case like(pattern: String)
    case fts5(matchExpression: String)
}

public enum SearchQueryBuilder {
    public static func strategy(for rawQuery: String) -> SearchStrategy {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .none
        }

        if trimmed.count < 3 {
            return .like(pattern: "%\(escapeLike(trimmed))%")
        }

        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        if !tokens.isEmpty && tokens.allSatisfy({ $0.count >= 3 }) {
            let matchExpression = tokens.map(quoteFTS5).joined(separator: " ")
            return .fts5(matchExpression: matchExpression)
        } else {
            return .fts5(matchExpression: quoteFTS5(trimmed))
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
