import Foundation

public struct MergedHighlightContent: Equatable, Sendable {
    public var targetID: UUID
    public var removedIDs: [UUID]
    public var quote: String
    public var note: String
    public var tagIDs: [UUID]

    public init(
        targetID: UUID,
        removedIDs: [UUID],
        quote: String,
        note: String,
        tagIDs: [UUID]
    ) {
        self.targetID = targetID
        self.removedIDs = removedIDs
        self.quote = quote
        self.note = note
        self.tagIDs = tagIDs
    }
}

public enum HighlightMerger {
    public static func mergeDrag(target: HighlightDetail, dropped: HighlightDetail) throws -> MergedHighlightContent {
        let ordered = [target, dropped]
        try validate(ordered)
        return combineOrdered(ordered)
    }

    public static func mergeSelection(_ items: [HighlightDetail]) throws -> MergedHighlightContent {
        try validate(items)
        let ordered = items.sorted { lhs, rhs in
            if lhs.highlight.createdAt != rhs.highlight.createdAt {
                return lhs.highlight.createdAt < rhs.highlight.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return combineOrdered(ordered)
    }

    private static func validate(_ items: [HighlightDetail]) throws {
        guard items.count >= 2 else {
            throw MergeError.insufficientHighlights
        }

        var seenIDs = Set<UUID>()
        seenIDs.reserveCapacity(items.count)
        for item in items {
            if !seenIDs.insert(item.id).inserted {
                throw MergeError.duplicateHighlightIDs
            }
        }

        let sourceID = items[0].highlight.sourceID
        for item in items.dropFirst() where item.highlight.sourceID != sourceID {
            throw MergeError.differentSources
        }
    }

    private static func combineOrdered(_ ordered: [HighlightDetail]) -> MergedHighlightContent {
        let target = ordered[0]
        let removedIDs = ordered.dropFirst().map(\.id)
        let quote = ordered.map(\.highlight.quote).joined(separator: "\n\n")
        let note = ordered
            .map { $0.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")

        var seenTagIDs = Set<UUID>()
        var tagIDs: [UUID] = []
        for item in ordered {
            for tag in item.tags where seenTagIDs.insert(tag.id).inserted {
                tagIDs.append(tag.id)
            }
        }

        return MergedHighlightContent(
            targetID: target.id,
            removedIDs: removedIDs,
            quote: quote,
            note: note,
            tagIDs: tagIDs
        )
    }
}
