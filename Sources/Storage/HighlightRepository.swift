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

public enum HighlightFilter: Hashable, Sendable {
    case all
    case unannotated
    case source(UUID)
    case sources(Set<UUID>)
    case tag(UUID)

    public static func forSources(_ ids: Set<UUID>) -> HighlightFilter {
        switch ids.count {
        case 0:
            return .all
        case 1:
            return .source(ids.first!)
        default:
            return .sources(ids)
        }
    }

    public var selectedSourceIDs: Set<UUID> {
        switch self {
        case .source(let id):
            return [id]
        case .sources(let ids):
            return ids
        case .all, .unannotated, .tag:
            return []
        }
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
    func fetchCounts() throws -> (all: Int, unannotated: Int)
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
