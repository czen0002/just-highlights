import AppLocalization
import CoreModel
import Foundation

public struct SourceSummary: Identifiable, Hashable, Sendable {
    public var source: Source
    public var highlightCount: Int

    public var id: UUID { source.id }

    public init(source: Source, highlightCount: Int) {
        self.source = source
        self.highlightCount = highlightCount
    }
}

public struct TagSummary: Identifiable, Hashable, Sendable {
    public var tag: Tag
    public var highlightCount: Int

    public var id: UUID { tag.id }

    public init(tag: Tag, highlightCount: Int) {
        self.tag = tag
        self.highlightCount = highlightCount
    }
}

public struct LibraryCounts: Equatable, Hashable, Sendable {
    public var all: Int
    public var annotated: Int
    public var unannotated: Int

    public static let zero = LibraryCounts(all: 0, annotated: 0, unannotated: 0)

    public init(all: Int, annotated: Int, unannotated: Int) {
        self.all = all
        self.annotated = annotated
        self.unannotated = unannotated
    }
}

public enum AnnotationScope: Hashable, Sendable {
    case all
    case annotated
    case unannotated
}

public struct HighlightFilter: Hashable, Sendable {
    public var annotationScope: AnnotationScope
    public var sourceIDs: Set<UUID>
    public var tagIDs: Set<UUID>

    public init(
        annotationScope: AnnotationScope = .all,
        sourceIDs: Set<UUID> = [],
        tagIDs: Set<UUID> = []
    ) {
        self.annotationScope = annotationScope
        self.sourceIDs = sourceIDs
        self.tagIDs = tagIDs
    }

    public var isAll: Bool {
        annotationScope == .all && sourceIDs.isEmpty && tagIDs.isEmpty
    }

    public var hasActiveFilters: Bool {
        !isAll
    }

    public var selectedSourceIDs: Set<UUID> {
        sourceIDs
    }

    public var selectedTagIDs: Set<UUID> {
        tagIDs
    }

    public static let all = HighlightFilter()
    public static let annotated = HighlightFilter(annotationScope: .annotated)
    public static let unannotated = HighlightFilter(annotationScope: .unannotated)

    public static func source(_ id: UUID) -> HighlightFilter {
        HighlightFilter(sourceIDs: [id])
    }

    public static func sources(_ ids: Set<UUID>) -> HighlightFilter {
        HighlightFilter(sourceIDs: ids)
    }

    public static func forSources(_ ids: Set<UUID>) -> HighlightFilter {
        HighlightFilter(sourceIDs: ids)
    }

    public static func tag(_ id: UUID) -> HighlightFilter {
        HighlightFilter(tagIDs: [id])
    }

    public static func tags(_ ids: Set<UUID>) -> HighlightFilter {
        HighlightFilter(tagIDs: ids)
    }

    public func togglingAnnotated() -> HighlightFilter {
        var copy = self
        copy.annotationScope = (annotationScope == .annotated) ? .all : .annotated
        return copy
    }

    public func togglingUnannotated() -> HighlightFilter {
        var copy = self
        copy.annotationScope = (annotationScope == .unannotated) ? .all : .unannotated
        return copy
    }

    public func clearingAnnotationScope() -> HighlightFilter {
        var copy = self
        copy.annotationScope = .all
        return copy
    }

    public func settingSources(_ ids: Set<UUID>) -> HighlightFilter {
        var copy = self
        copy.sourceIDs = ids
        return copy
    }

    public func clearingSources() -> HighlightFilter {
        var copy = self
        copy.sourceIDs = []
        return copy
    }

    public func togglingTag(_ id: UUID) -> HighlightFilter {
        var copy = self
        if copy.tagIDs.contains(id) {
            copy.tagIDs.remove(id)
        } else {
            copy.tagIDs.insert(id)
        }
        return copy
    }

    public func clearingTags() -> HighlightFilter {
        var copy = self
        copy.tagIDs = []
        return copy
    }
}

public enum LocalFileResolution: Equatable, Sendable {
    case noFilePath
    case available(path: String)
    case relocated(oldPath: String, newPath: String)
    case missing(lastKnownPath: String)
}

public enum StorageError: Error, LocalizedError, Equatable, Sendable {
    case highlightNotFound(UUID)
    case sourceNotFound(UUID)
    case invalidUUID(String)
    case invalidSourceKind(String)
    case duplicateSourceCanonicalKey(String)
    case invalidLocalFilePath(String)
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .highlightNotFound:
            return L10n.StorageError.highlightNotFound()
        case .sourceNotFound:
            return L10n.StorageError.sourceNotFound()
        case .invalidUUID(let raw):
            return L10n.StorageError.invalidUUID(raw)
        case .invalidSourceKind(let raw):
            return L10n.StorageError.invalidSourceKind(raw)
        case .duplicateSourceCanonicalKey:
            return L10n.StorageError.duplicateSourceCanonicalKey()
        case .invalidLocalFilePath:
            return L10n.StorageError.invalidLocalFilePath()
        case .notImplemented(let feature):
            return L10n.StorageError.notImplemented(feature)
        }
    }
}

public protocol HighlightRepository: Sendable {
    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool
    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail
    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail]
    func fetchHighlight(id: UUID) throws -> HighlightDetail?
    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail]
    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail
    func deleteHighlight(id: UUID) throws
    func deleteHighlights(ids: Set<UUID>) throws
    func deleteHighlightAndPruneEmptySource(id: UUID) throws
    func fetchSourceSummaries() throws -> [SourceSummary]
    func fetchTagSummaries() throws -> [TagSummary]
    func fetchCounts() throws -> LibraryCounts
    func renameSource(id: UUID, newTitle: String) throws
    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws
    func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution
    func relocateSourceFile(id: UUID, newPath: String) throws -> Source
    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws
    func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws
    func deleteSource(id: UUID) throws
    func deleteSources(ids: Set<UUID>) throws
    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)
    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)
    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail]
}
