import Foundation
import Storage

public enum SidebarSelectionItem: Hashable, Sendable {
    case all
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
        switch filter {
        case .all:
            return [.all]
        case .unannotated:
            return [.unannotated]
        case .source(let id):
            return [.source(id)]
        case .sources(let ids):
            return ids.isEmpty ? [.all] : Set(ids.map { .source($0) })
        case .tag(let id):
            return [.tag(id)]
        }
    }

    public static func resolve(
        previous: Set<SidebarSelectionItem>,
        next: Set<SidebarSelectionItem>
    ) -> HighlightFilter {
        guard !next.isEmpty else {
            return .all
        }

        let (nextSourceIDs, nextNonSources) = partition(next)

        if nextNonSources.isEmpty {
            return HighlightFilter.forSources(nextSourceIDs)
        }

        if nextSourceIDs.isEmpty {
            let addedNonSources = nextNonSources.subtracting(previous)
            if addedNonSources.count == 1, let singleAdded = addedNonSources.first {
                return filter(forNonSource: singleAdded)
            }
            if previous.count == 1,
               let onlyPrevious = previous.first,
               nextNonSources.contains(onlyPrevious) {
                return filter(forNonSource: onlyPrevious)
            }
            return deterministicNonSourceFilter(from: nextNonSources)
        }

        let added = next.subtracting(previous)
        let (addedSourceIDs, addedNonSources) = partition(added)

        if !addedNonSources.isEmpty && addedSourceIDs.isEmpty {
            if addedNonSources.count == 1, let singleAdded = addedNonSources.first {
                return filter(forNonSource: singleAdded)
            }
            return deterministicNonSourceFilter(from: addedNonSources)
        }

        return HighlightFilter.forSources(nextSourceIDs)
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

    private static func partition(
        _ items: Set<SidebarSelectionItem>
    ) -> (sourceIDs: Set<UUID>, nonSources: Set<SidebarSelectionItem>) {
        var sourceIDs: Set<UUID> = []
        var nonSources: Set<SidebarSelectionItem> = []
        for item in items {
            if let id = item.sourceID {
                sourceIDs.insert(id)
            } else {
                nonSources.insert(item)
            }
        }
        return (sourceIDs, nonSources)
    }

    private static func filter(forNonSource item: SidebarSelectionItem) -> HighlightFilter {
        switch item {
        case .all:
            return .all
        case .unannotated:
            return .unannotated
        case .tag(let id):
            return .tag(id)
        case .source(let id):
            return .source(id)
        }
    }

    private static func deterministicNonSourceFilter(
        from items: Set<SidebarSelectionItem>
    ) -> HighlightFilter {
        if items.contains(.all) {
            return .all
        }
        if items.contains(.unannotated) {
            return .unannotated
        }
        let smallestTagID = items
            .compactMap { item -> UUID? in
                if case .tag(let id) = item {
                    return id
                }
                return nil
            }
            .min(by: { $0.uuidString < $1.uuidString })
        if let smallestTagID {
            return .tag(smallestTagID)
        }
        return .all
    }
}
