import Foundation
import Storage

public enum SidebarSelectionItem: Hashable, Sendable {
    case all
    case annotated
    case unannotated
    case source(UUID)
    case tag(UUID)

    public var sourceID: UUID? {
        if case .source(let id) = self {
            return id
        }
        return nil
    }
}

public enum SidebarSelectionResolver {
    public static func items(for filter: HighlightFilter) -> Set<SidebarSelectionItem> {
        if filter.isAll {
            return [.all]
        }

        var result: Set<SidebarSelectionItem> = []
        switch filter.annotationScope {
        case .all:
            break
        case .annotated:
            result.insert(.annotated)
        case .unannotated:
            result.insert(.unannotated)
        }
        for id in filter.sourceIDs {
            result.insert(.source(id))
        }
        for id in filter.tagIDs {
            result.insert(.tag(id))
        }
        return result
    }

    public static func contextMenuSourceIDs(for items: Set<SidebarSelectionItem>) -> Set<UUID> {
        guard !items.isEmpty else {
            return []
        }

        var sourceIDs: Set<UUID> = []
        sourceIDs.reserveCapacity(items.count)
        for item in items {
            guard let id = item.sourceID else {
                return []
            }
            sourceIDs.insert(id)
        }
        return sourceIDs
    }

    public static func defaultMergeTargetID(for sources: [SourceSummary]) -> UUID? {
        guard var best = sources.first else {
            return nil
        }
        for summary in sources.dropFirst() where summary.highlightCount > best.highlightCount {
            best = summary
        }
        return best.id
    }
}
