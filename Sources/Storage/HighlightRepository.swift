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
    case tag(UUID)
}

public enum StorageError: Error, LocalizedError, Equatable, Sendable {
    case highlightNotFound(UUID)
    case sourceNotFound(UUID)
    case invalidUUID(String)
    case invalidSourceKind(String)
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .highlightNotFound:
            return "找不到指定的高亮记录"
        case .sourceNotFound:
            return "找不到指定的来源记录"
        case .invalidUUID(let raw):
            return "无效的标识符：\(raw)"
        case .invalidSourceKind(let raw):
            return "无效的来源类型：\(raw)"
        case .notImplemented(let feature):
            return "功能尚未实现：\(feature)"
        }
    }
}

public protocol HighlightRepository: Sendable {
    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail
    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail]
    func fetchHighlight(id: UUID) throws -> HighlightDetail?
    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail]
    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail
    func deleteHighlight(id: UUID) throws
    func deleteHighlightAndPruneEmptySource(id: UUID) throws
    func fetchSourceSummaries() throws -> [SourceSummary]
    func fetchTagSummaries() throws -> [TagSummary]
    func fetchCounts() throws -> (all: Int, unannotated: Int)
    func renameSource(id: UUID, newTitle: String) throws
    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws
    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws
    func deleteSource(id: UUID) throws
    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)
    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)
    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail]
}
