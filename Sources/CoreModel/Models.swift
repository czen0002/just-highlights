import Foundation

public enum SourceKind: String, Codable, Sendable, CaseIterable {
    case web
    case pdf
    case app
}

public struct Source: Identifiable, Hashable, Codable, Sendable {
    public static let webBrowserAppName = "Web Browser"

    public var id: UUID
    public var kind: SourceKind
    public var canonicalKey: String
    public var title: String
    public var url: String?
    public var filePath: String?
    public var fileBookmark: Data?
    public var appName: String
    public var appBundleID: String
    public var createdAt: Date
    public var updatedAt: Date

    public var displayAppName: String {
        kind == .web ? Self.webBrowserAppName : appName
    }

    public init(
        id: UUID = UUID(),
        kind: SourceKind,
        canonicalKey: String,
        title: String,
        url: String? = nil,
        filePath: String? = nil,
        fileBookmark: Data? = nil,
        appName: String,
        appBundleID: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.canonicalKey = canonicalKey
        self.title = title
        self.url = url
        self.filePath = filePath
        self.fileBookmark = fileBookmark
        self.appName = appName
        self.appBundleID = appBundleID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Tag: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var normalizedName: String

    public init(
        id: UUID = UUID(),
        name: String,
        normalizedName: String
    ) {
        self.id = id
        self.name = name
        self.normalizedName = normalizedName
    }

    public static func normalize(_ raw: String) -> (name: String, normalized: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.drop(while: { $0 == "#" })
        let name = String(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return nil
        }
        return (name: name, normalized: name.lowercased())
    }
}

public struct Highlight: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var sourceID: UUID
    public var quote: String
    public var note: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        sourceID: UUID,
        quote: String,
        note: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.sourceID = sourceID
        self.quote = quote
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct HighlightDetail: Identifiable, Hashable, Sendable {
    public var highlight: Highlight
    public var source: Source
    public var tags: [Tag]

    public var id: UUID { highlight.id }

    public init(
        highlight: Highlight,
        source: Source,
        tags: [Tag] = []
    ) {
        self.highlight = highlight
        self.source = source
        self.tags = tags
    }
}

public struct CapturedSource: Hashable, Sendable {
    public var kind: SourceKind
    public var title: String
    public var url: String?
    public var filePath: String?
    public var appName: String
    public var appBundleID: String
    public var canonicalKey: String

    public init(
        kind: SourceKind,
        title: String,
        url: String? = nil,
        filePath: String? = nil,
        appName: String,
        appBundleID: String,
        canonicalKey: String
    ) {
        self.kind = kind
        self.title = title
        self.url = url
        self.filePath = filePath
        self.appName = appName
        self.appBundleID = appBundleID
        self.canonicalKey = canonicalKey
    }
}

public struct CapturedPayload: Hashable, Sendable {
    public var quote: String
    public var source: CapturedSource
    public var capturedAt: Date

    public init(
        quote: String,
        source: CapturedSource,
        capturedAt: Date = Date()
    ) {
        self.quote = quote
        self.source = source
        self.capturedAt = capturedAt
    }
}

public struct HighlightSnapshot: Hashable, Sendable {
    public var highlight: Highlight
    public var tagIDs: [UUID]

    public init(highlight: Highlight, tagIDs: [UUID]) {
        self.highlight = highlight
        self.tagIDs = tagIDs
    }
}

public struct HighlightMergeSnapshot: Hashable, Sendable {
    public var targetBefore: HighlightSnapshot
    public var removedBefore: [HighlightSnapshot]
    public var mergedTargetID: UUID

    public init(
        targetBefore: HighlightSnapshot,
        removedBefore: [HighlightSnapshot],
        mergedTargetID: UUID
    ) {
        self.targetBefore = targetBefore
        self.removedBefore = removedBefore
        self.mergedTargetID = mergedTargetID
    }
}

public enum MergeError: Error, Equatable, Sendable {
    case insufficientHighlights
    case duplicateHighlightIDs
    case differentSources
}
