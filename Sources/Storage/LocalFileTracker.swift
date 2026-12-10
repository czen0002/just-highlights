import Foundation

public struct ResolvedLocalFile: Equatable, Sendable {
    public let path: String
    public let isStale: Bool

    public init(path: String, isStale: Bool) {
        self.path = path
        self.isStale = isStale
    }
}

public protocol LocalFileTracking: Sendable {
    func normalizePath(_ rawPath: String) -> String?
    func isAccessibleLocalFile(atPath path: String) -> Bool
    func createBookmark(forPath path: String) -> Data?
    func resolveBookmark(_ data: Data) -> ResolvedLocalFile?
    func isSameFile(pathA: String, pathB: String) -> Bool
}

public struct LiveLocalFileTracker: LocalFileTracking, Sendable {
    public init() {}

    public func normalizePath(_ rawPath: String) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = (expanded as NSString).standardizingPath
        guard standardized.hasPrefix("/") else {
            return nil
        }
        return standardized
    }

    public func isAccessibleLocalFile(atPath path: String) -> Bool {
        guard let normalized = normalizePath(path) else {
            return false
        }

        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectory)
        guard exists, !isDirectory.boolValue else {
            return false
        }

        let url = URL(fileURLWithPath: normalized, isDirectory: false)
        return !Self.isTrashURL(url)
    }

    public func createBookmark(forPath path: String) -> Data? {
        guard let normalized = normalizePath(path),
              isAccessibleLocalFile(atPath: normalized) else {
            return nil
        }

        let url = URL(fileURLWithPath: normalized, isDirectory: false)
        return try? url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    public func resolveBookmark(_ data: Data) -> ResolvedLocalFile? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }

        guard url.isFileURL,
              let resolvedPath = normalizePath(url.path(percentEncoded: false)),
              isAccessibleLocalFile(atPath: resolvedPath) else {
            return nil
        }

        return ResolvedLocalFile(path: resolvedPath, isStale: isStale)
    }

    public func isSameFile(pathA: String, pathB: String) -> Bool {
        guard let normA = normalizePath(pathA),
              let normB = normalizePath(pathB) else {
            return false
        }

        let urlA = URL(fileURLWithPath: normA, isDirectory: false).resolvingSymlinksInPath()
        let urlB = URL(fileURLWithPath: normB, isDirectory: false).resolvingSymlinksInPath()

        if let idA = try? urlA.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
           let idB = try? urlB.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier {
            return idA.isEqual(idB)
        }

        return urlA.standardizedFileURL.path(percentEncoded: false)
            == urlB.standardizedFileURL.path(percentEncoded: false)
    }

    internal static func isTrashURL(_ url: URL, fileManager: FileManager = .default) -> Bool {
        let standardized = url.standardizedFileURL
        if isDirectTrashURL(standardized, fileManager: fileManager) {
            return true
        }

        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        if resolved != standardized {
            return isDirectTrashURL(resolved, fileManager: fileManager)
        }

        return false
    }

    private static func isDirectTrashURL(_ url: URL, fileManager: FileManager) -> Bool {
        var relationship: FileManager.URLRelationship = .other
        if (try? fileManager.getRelationship(
            &relationship,
            of: .trashDirectory,
            in: .userDomainMask,
            toItemAt: url
        )) != nil,
           relationship == .contains || relationship == .same {
            return true
        }

        let components = url.pathComponents
        return components.contains(".Trash") || components.contains(".Trashes")
    }
}
