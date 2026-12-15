import AppKit
import CoreModel
import Foundation
import Storage
import SwiftUI
import UniformTypeIdentifiers

public enum MiddleViewMode: Equatable, Sendable {
    case list
    case board
}

public enum SourceLocalFileStatus: Equatable, Sendable {
    case unknown
    case available(path: String)
    case missing(lastKnownPath: String)
}

public struct HighlightScrollRequest: Equatable, Sendable {
    public let id: UUID
    public let highlightID: UUID

    public init(id: UUID = UUID(), highlightID: UUID) {
        self.id = id
        self.highlightID = highlightID
    }
}

public struct SidebarScrollRequest: Equatable, Sendable {
    public let id: UUID
    public let sourceID: UUID

    public init(id: UUID = UUID(), sourceID: UUID) {
        self.id = id
        self.sourceID = sourceID
    }
}

public enum ExportOpenTarget: Equatable, Sendable {
    case file(URL)
    case directory(URL)

    public var url: URL {
        switch self {
        case .file(let url), .directory(let url):
            return url
        }
    }
}

public struct LibraryBannerNotice: Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let subtitle: String?
    public let isError: Bool
    public let autoDismissDuration: TimeInterval?
    public let openTarget: ExportOpenTarget?

    public init(
        id: UUID = UUID(),
        message: String,
        subtitle: String? = nil,
        isError: Bool,
        autoDismissDuration: TimeInterval? = nil,
        openTarget: ExportOpenTarget? = nil
    ) {
        self.id = id
        self.message = message
        self.subtitle = subtitle
        self.isError = isError
        self.autoDismissDuration = autoDismissDuration
        self.openTarget = openTarget
    }
}

extension Color {
    static let justHighlightsAmber = Color(
        red: 0xD9 / 255.0,
        green: 0x77 / 255.0,
        blue: 0x06 / 255.0
    )
}

extension SourceKind {
    var sidebarSymbolName: String {
        switch self {
        case .pdf:
            return "doc.text"
        case .web:
            return "globe"
        case .app:
            return "app"
        }
    }
}

@MainActor
public final class LibraryViewModel: ObservableObject {
    @Published public var filter: HighlightFilter = .all
    @Published public var searchQuery: String = ""
    @Published public var viewMode: MiddleViewMode = .list
    @Published public var columnVisibility: NavigationSplitViewVisibility = .all
    @Published public var isInspectorVisible: Bool = true
    @Published public private(set) var sources: [SourceSummary] = []
    @Published public private(set) var tags: [TagSummary] = []
    @Published public private(set) var counts: (all: Int, unannotated: Int) = (0, 0)
    @Published public private(set) var highlights: [HighlightDetail] = []
    @Published public var selectedHighlightIDs: Set<UUID> = []
    @Published public private(set) var scrollRequest: HighlightScrollRequest?
    @Published public private(set) var sidebarScrollRequest: SidebarScrollRequest?
    @Published public private(set) var sourceFileStatuses: [UUID: SourceLocalFileStatus] = [:]
    @Published public private(set) var pendingNotice: LibraryBannerNotice?

    public var bannerNotice: String? {
        get { pendingNotice?.message }
        set {
            if let message = newValue {
                pendingNotice = LibraryBannerNotice(
                    message: message,
                    isError: Self.isErrorNotice(message)
                )
            } else {
                pendingNotice = nil
            }
        }
    }

    internal static func isErrorNotice(_ notice: String) -> Bool {
        !(notice.hasPrefix("已导出") || notice.hasPrefix("已更新"))
    }

    public var primarySelectedHighlight: HighlightDetail? {
        guard selectedHighlightIDs.count == 1, let id = selectedHighlightIDs.first else {
            return nil
        }
        return highlights.first(where: { $0.id == id })
    }

    public var isSingleSourceFilter: Bool {
        if case .source = filter {
            return true
        }
        return false
    }

    public var activeSourceSummary: SourceSummary? {
        guard case .source(let sourceID) = filter else {
            return nil
        }
        return sources.first(where: { $0.id == sourceID })
    }

    public var selectedSourceSummaries: [SourceSummary] {
        let selectedIDs = filter.selectedSourceIDs
        guard !selectedIDs.isEmpty else {
            return []
        }
        return sources.filter { selectedIDs.contains($0.id) }
    }

    public func canGoToSource(sourceID: UUID) -> Bool {
        let hasActiveSearchQuery = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isAlreadySingleTargetSource = filter.selectedSourceIDs == [sourceID]
        return !(isAlreadySingleTargetSource && !hasActiveSearchQuery)
    }

    public var currentHeaderTitle: String {
        switch filter {
        case .all:
            return "全部高亮"
        case .unannotated:
            return "无批注"
        case .source(let sourceID):
            return sources.first(where: { $0.id == sourceID })?.source.title ?? "来源"
        case .sources(let sourceIDs):
            let count = selectedSourceSummaries.isEmpty ? sourceIDs.count : selectedSourceSummaries.count
            return "已选 \(count) 个来源"
        case .tag(let tagID):
            if let tag = tags.first(where: { $0.id == tagID })?.tag {
                return "#\(tag.name)"
            }
            return "标签"
        }
    }

    public var canMergeSelected: Bool {
        canMerge(ids: selectedHighlightIDs)
    }

    private static let missingLocalFileNotice = "本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。"
    private static let relocatedLocalFileNotice = "已更新本地文件路径"

    private let repository: any HighlightRepository
    private let onMutation: (@MainActor () -> Void)?
    private let onCopyText: (@MainActor (String) -> Void)?
    private let onOpenURL: @MainActor (URL) -> Void
    private let onRevealFile: @MainActor (URL) -> Void

    private var priorColumnVisibility: NavigationSplitViewVisibility = .all
    private var priorInspectorVisible: Bool = true

    public init(
        repository: any HighlightRepository,
        onMutation: (@MainActor () -> Void)? = nil,
        onCopyText: (@MainActor (String) -> Void)? = nil,
        onOpenURL: (@MainActor (URL) -> Void)? = nil,
        onRevealFile: (@MainActor (URL) -> Void)? = nil
    ) {
        self.repository = repository
        self.onMutation = onMutation
        self.onCopyText = onCopyText
        self.onOpenURL = onOpenURL ?? { url in
            NSWorkspace.shared.open(url)
        }
        self.onRevealFile = onRevealFile ?? { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - Loading & Navigation

    public func reload() {
        do {
            let fetchedSources = try repository.fetchSourceSummaries()
            let fetchedTags = try repository.fetchTagSummaries()
            let fetchedCounts = try repository.fetchCounts()

            sources = fetchedSources
            tags = fetchedTags
            counts = fetchedCounts

            let storedPathsBySourceID: [UUID: String?] = Dictionary(
                uniqueKeysWithValues: fetchedSources.map { summary in
                    let trimmed = summary.source.filePath?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let nonEmpty = (trimmed?.isEmpty == false) ? trimmed : nil
                    return (summary.id, nonEmpty)
                }
            )
            let prunedStatuses = sourceFileStatuses.filter { sourceID, status in
                guard let storedPathEntry = storedPathsBySourceID[sourceID] else {
                    return false
                }
                switch status {
                case .unknown:
                    return false
                case .available(let cachedPath), .missing(let cachedPath):
                    guard let storedPath = storedPathEntry else {
                        return false
                    }
                    return Self.cachedPathMatchesStoredPath(
                        cachedPath: cachedPath,
                        storedPath: storedPath
                    )
                }
            }
            if prunedStatuses != sourceFileStatuses {
                sourceFileStatuses = prunedStatuses
            }

            switch filter {
            case .source(let sourceID) where !fetchedSources.contains(where: { $0.id == sourceID }):
                filter = .all
            case .sources(let sourceIDs):
                let existingIDs = Set(fetchedSources.map(\.id))
                let normalized = HighlightFilter.forSources(sourceIDs.intersection(existingIDs))
                if normalized != filter {
                    filter = normalized
                }
            case .tag(let tagID) where !fetchedTags.contains(where: { $0.id == tagID }):
                filter = .all
            default:
                break
            }

            let fetchedHighlights = try repository.fetchHighlights(
                filter: filter,
                searchQuery: searchQuery
            )
            highlights = fetchedHighlights

            let visibleIDs = Set(fetchedHighlights.map(\.id))
            let prunedSelection = selectedHighlightIDs.intersection(visibleIDs)
            if prunedSelection != selectedHighlightIDs {
                selectedHighlightIDs = prunedSelection
            }
        } catch {
            bannerNotice = "加载高亮失败：\(error.localizedDescription)"
        }
    }

    public func reloadAfterExternalChange() {
        reload()
        guard let source = primarySelectedHighlight?.source else { return }
        let hasFilePath = !(source.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard source.kind == .pdf || hasFilePath else { return }
        refreshLocalFileStatus(for: source.id)
    }

    @discardableResult
    public func focusHighlight(id: UUID) -> Bool {
        do {
            guard let detail = try repository.fetchHighlight(id: id) else {
                return false
            }

            if viewMode == .board {
                toggleBoardMode()
            }
            isInspectorVisible = true
            searchQuery = ""
            filter = .source(detail.source.id)
            reload()

            guard highlights.contains(where: { $0.id == detail.id }) else {
                return false
            }

            selectedHighlightIDs = [detail.id]
            let hasFilePath = !(detail.source.filePath ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            if detail.source.kind == .pdf || hasFilePath {
                refreshLocalFileStatus(for: detail.source.id)
            }
            scrollRequest = HighlightScrollRequest(highlightID: detail.id)
            sidebarScrollRequest = SidebarScrollRequest(sourceID: detail.source.id)
            return true
        } catch {
            bannerNotice = "定位高亮失败：\(error.localizedDescription)"
            return false
        }
    }

    public func consumeScrollRequest(id requestID: UUID) {
        guard scrollRequest?.id == requestID else { return }
        scrollRequest = nil
    }

    public func consumeSidebarScrollRequest(id requestID: UUID) {
        guard sidebarScrollRequest?.id == requestID else { return }
        sidebarScrollRequest = nil
    }

    private static func cachedPathMatchesStoredPath(cachedPath: String, storedPath: String) -> Bool {
        if cachedPath == storedPath {
            return true
        }
        let expanded = (storedPath as NSString).expandingTildeInPath
        let standardized = (expanded as NSString).standardizingPath
        return cachedPath == standardized
    }

    public func toggleBoardMode() {
        switch viewMode {
        case .list:
            priorColumnVisibility = columnVisibility
            priorInspectorVisible = isInspectorVisible
            viewMode = .board
            columnVisibility = .detailOnly
            isInspectorVisible = false
        case .board:
            viewMode = .list
            columnVisibility = priorColumnVisibility
            isInspectorVisible = priorInspectorVisible
        }
    }

    public func setViewMode(_ mode: MiddleViewMode) {
        guard mode != viewMode else { return }
        toggleBoardMode()
    }

    public func dismissBanner() {
        pendingNotice = nil
    }

    public func consumePendingNotice(id noticeID: UUID) {
        guard pendingNotice?.id == noticeID else { return }
        pendingNotice = nil
    }

    // MARK: - Highlight Editing & Deletion

    public func updateSelectedHighlight(quote: String, note: String, tagNames: [String]) {
        guard let selected = primarySelectedHighlight else { return }
        updateHighlight(id: selected.id, quote: quote, note: note, tagNames: tagNames)
    }

    public func updateHighlight(
        id: UUID,
        quote: String,
        note: String,
        tagNames: [String],
        ignoreNotFound: Bool = false
    ) {
        do {
            _ = try repository.updateHighlight(
                id: id,
                quote: quote,
                note: note,
                tagNames: tagNames
            )
            reload()
            onMutation?()
        } catch StorageError.highlightNotFound where ignoreNotFound {
            // Target highlight was deleted before a pending debounced edit flushed.
        } catch {
            bannerNotice = "保存高亮失败：\(error.localizedDescription)"
        }
    }

    public func deleteHighlight(id: UUID) {
        deleteHighlights(ids: [id])
    }

    public func deleteHighlights(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        do {
            try repository.deleteHighlights(ids: ids)
            selectedHighlightIDs.subtract(ids)
            reload()
            onMutation?()
        } catch {
            bannerNotice = "删除高亮失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Source Management

    public func renameSource(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try repository.renameSource(id: id, newTitle: trimmed)
            reload()
            onMutation?()
        } catch {
            bannerNotice = "重命名来源失败：\(error.localizedDescription)"
        }
    }

    @discardableResult
    public func updateSourceMetadata(
        id: UUID,
        title: String,
        url: String?,
        filePath: String?,
        ignoreNotFound: Bool = false
    ) -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return false }

        let normalizedURL = url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalURL = (normalizedURL?.isEmpty == false) ? normalizedURL : nil
        let normalizedPath = filePath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalPath = (normalizedPath?.isEmpty == false) ? normalizedPath : nil

        do {
            try repository.updateSourceMetadata(
                id: id,
                title: trimmedTitle,
                url: finalURL,
                filePath: finalPath
            )
            reload()
            onMutation?()
            refreshLocalFileStatus(for: id)
            return true
        } catch StorageError.sourceNotFound where ignoreNotFound {
            // Target source was deleted before a pending debounced edit flushed.
            clearLocalFileStatus(for: id)
            return false
        } catch let error as StorageError {
            switch error {
            case .duplicateSourceCanonicalKey, .invalidLocalFilePath:
                bannerNotice = error.localizedDescription
            default:
                bannerNotice = "更新来源信息失败：\(error.localizedDescription)"
            }
            return false
        } catch {
            bannerNotice = "更新来源信息失败：\(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Local File Resolution & Relocation

    public func localFileStatus(for sourceID: UUID) -> SourceLocalFileStatus {
        sourceFileStatuses[sourceID] ?? .unknown
    }

    public func refreshLocalFileStatus(for sourceID: UUID) {
        do {
            let resolution = try repository.resolveLocalFile(sourceID: sourceID)
            switch resolution {
            case .available(let path):
                setLocalFileStatus(.available(path: path), for: sourceID)
            case .relocated(_, let newPath):
                setLocalFileStatus(.available(path: newPath), for: sourceID)
                reload()
                onMutation?()
            case .missing(let lastKnownPath):
                setLocalFileStatus(.missing(lastKnownPath: lastKnownPath), for: sourceID)
            case .noFilePath:
                applyNoFilePathStatus(for: sourceID)
            }
        } catch StorageError.sourceNotFound {
            clearLocalFileStatus(for: sourceID)
        } catch {
            // Passive status refresh does not surface transient errors as user banners.
        }
    }

    public func openLocalFile(for sourceID: UUID) {
        resolveAndPerformLocalFileAction(
            for: sourceID,
            failurePrefix: "打开本地文件失败",
            action: onOpenURL
        )
    }

    public func revealLocalFileInFinder(for sourceID: UUID) {
        resolveAndPerformLocalFileAction(
            for: sourceID,
            failurePrefix: "定位本地文件失败",
            action: onRevealFile
        )
    }

    public func relocateSourceFile(id sourceID: UUID, to fileURL: URL) {
        let newPath = fileURL.path(percentEncoded: false)
        do {
            let updated = try repository.relocateSourceFile(id: sourceID, newPath: newPath)
            setLocalFileStatus(.available(path: updated.filePath ?? newPath), for: sourceID)
            reload()
            onMutation?()
            bannerNotice = Self.relocatedLocalFileNotice
        } catch let error as StorageError {
            switch error {
            case .duplicateSourceCanonicalKey, .invalidLocalFilePath:
                bannerNotice = error.localizedDescription
            default:
                bannerNotice = "更新本地文件路径失败：\(error.localizedDescription)"
            }
        } catch {
            bannerNotice = "更新本地文件路径失败：\(error.localizedDescription)"
        }
    }

    private func resolveAndPerformLocalFileAction(
        for sourceID: UUID,
        failurePrefix: String,
        action: @MainActor (URL) -> Void
    ) {
        do {
            let resolution = try repository.resolveLocalFile(sourceID: sourceID)
            switch resolution {
            case .available(let path):
                setLocalFileStatus(.available(path: path), for: sourceID)
                action(URL(fileURLWithPath: path, isDirectory: false))
            case .relocated(_, let newPath):
                setLocalFileStatus(.available(path: newPath), for: sourceID)
                reload()
                onMutation?()
                action(URL(fileURLWithPath: newPath, isDirectory: false))
            case .missing(let lastKnownPath):
                setLocalFileStatus(.missing(lastKnownPath: lastKnownPath), for: sourceID)
                bannerNotice = Self.missingLocalFileNotice
            case .noFilePath:
                applyNoFilePathStatus(for: sourceID)
                bannerNotice = Self.missingLocalFileNotice
            }
        } catch {
            bannerNotice = "\(failurePrefix)：\(error.localizedDescription)"
        }
    }

    private func applyNoFilePathStatus(for sourceID: UUID) {
        if let rawPath = storedTrimmedFilePath(for: sourceID) {
            setLocalFileStatus(.missing(lastKnownPath: rawPath), for: sourceID)
        } else {
            clearLocalFileStatus(for: sourceID)
        }
    }

    private func storedTrimmedFilePath(for sourceID: UUID) -> String? {
        let rawPath: String?
        if let summary = sources.first(where: { $0.id == sourceID }) {
            rawPath = summary.source.filePath
        } else if let detail = highlights.first(where: { $0.source.id == sourceID }) {
            rawPath = detail.source.filePath
        } else {
            rawPath = (try? repository.fetchSourceSummaries())?
                .first(where: { $0.id == sourceID })?
                .source.filePath
        }
        guard let trimmed = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func setLocalFileStatus(_ status: SourceLocalFileStatus, for sourceID: UUID) {
        if sourceFileStatuses[sourceID] != status {
            sourceFileStatuses[sourceID] = status
        }
    }

    private func clearLocalFileStatus(for sourceID: UUID) {
        if sourceFileStatuses[sourceID] != nil {
            sourceFileStatuses.removeValue(forKey: sourceID)
        }
    }

    public func mergeSources(from sourceID: UUID, into targetSourceID: UUID) {
        mergeSources(from: [sourceID], into: targetSourceID)
    }

    public func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) {
        let movingIDs = sourceIDs.subtracting([targetSourceID])
        guard !movingIDs.isEmpty else { return }
        do {
            try repository.mergeSources(from: movingIDs, into: targetSourceID)
            for id in movingIDs {
                clearLocalFileStatus(for: id)
            }
            switch filter {
            case .source(let currentID) where movingIDs.contains(currentID):
                filter = .source(targetSourceID)
            case .sources(let activeIDs) where !activeIDs.isDisjoint(with: movingIDs):
                filter = HighlightFilter.forSources(
                    activeIDs.subtracting(movingIDs).union([targetSourceID])
                )
            default:
                break
            }
            reload()
            onMutation?()
        } catch {
            bannerNotice = "合并来源失败：\(error.localizedDescription)"
        }
    }

    public func deleteSource(id: UUID) {
        deleteSources(ids: [id])
    }

    public func deleteSources(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        do {
            try repository.deleteSources(ids: ids)
            for id in ids {
                clearLocalFileStatus(for: id)
            }
            switch filter {
            case .source(let currentID) where ids.contains(currentID):
                filter = .all
            case .sources(let activeIDs) where !activeIDs.isDisjoint(with: ids):
                filter = HighlightFilter.forSources(activeIDs.subtracting(ids))
            default:
                break
            }
            reload()
            onMutation?()
        } catch {
            bannerNotice = "删除来源失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Copy & Markdown Export

    @discardableResult
    public func copyHighlightText(id: UUID) -> String? {
        let detail = highlights.first(where: { $0.id == id })
            ?? (try? repository.fetchHighlight(id: id))
        guard let detail else {
            return nil
        }
        let text = detail.highlight.quote
        onCopyText?(text)
        return text
    }

    public func exportSource(_ sourceID: UUID, to fileURL: URL) {
        do {
            try ExportService.exportSource(sourceID, from: repository, to: fileURL)
            pendingNotice = LibraryBannerNotice(
                message: "已导出 \(fileURL.lastPathComponent)",
                subtitle: "点击打开文件",
                isError: false,
                autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
                openTarget: .file(fileURL)
            )
        } catch {
            bannerNotice = "导出失败：\(error.localizedDescription)"
        }
    }

    public func exportAllSources(to directoryURL: URL) {
        do {
            let exportedURLs = try ExportService.exportAllSources(from: repository, to: directoryURL)
            applyBatchExportNotice(exportedURLs: exportedURLs, directoryURL: directoryURL)
        } catch {
            bannerNotice = "导出失败：\(error.localizedDescription)"
        }
    }

    public func exportSources(_ sourceIDs: Set<UUID>, to directoryURL: URL) {
        do {
            let exportedURLs = try ExportService.exportSources(
                sourceIDs,
                from: repository,
                to: directoryURL
            )
            applyBatchExportNotice(exportedURLs: exportedURLs, directoryURL: directoryURL)
        } catch {
            bannerNotice = "导出失败：\(error.localizedDescription)"
        }
    }

    private func applyBatchExportNotice(exportedURLs: [URL], directoryURL: URL) {
        if exportedURLs.isEmpty {
            bannerNotice = "当前没有可导出的来源"
        } else if exportedURLs.count == 1 {
            pendingNotice = LibraryBannerNotice(
                message: "已导出 1 个 Markdown 文件",
                subtitle: "点击打开文件",
                isError: false,
                autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
                openTarget: .file(exportedURLs[0])
            )
        } else {
            pendingNotice = LibraryBannerNotice(
                message: "已导出 \(exportedURLs.count) 个 Markdown 文件",
                subtitle: "点击打开文件夹",
                isError: false,
                autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
                openTarget: .directory(directoryURL)
            )
        }
    }

    @discardableResult
    public func openExportedTarget(_ target: ExportOpenTarget) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: target.url.path(percentEncoded: false),
            isDirectory: &isDirectory
        )
        switch target {
        case .file(let url):
            guard exists && !isDirectory.boolValue else {
                pendingNotice = LibraryBannerNotice(
                    message: "无法打开导出文件：文件不存在",
                    isError: true
                )
                return false
            }
            onOpenURL(url)
            return true
        case .directory(let url):
            guard exists && isDirectory.boolValue else {
                pendingNotice = LibraryBannerNotice(
                    message: "无法打开导出文件夹：文件夹不存在",
                    isError: true
                )
                return false
            }
            onOpenURL(url)
            return true
        }
    }

    // MARK: - Highlight Merge & Undo/Redo

    public func canMerge(ids: Set<UUID>) -> Bool {
        guard ids.count >= 2 else { return false }
        var commonSourceID: UUID?
        var matchedCount = 0
        for detail in highlights where ids.contains(detail.id) {
            matchedCount += 1
            if let existing = commonSourceID {
                if detail.source.id != existing {
                    return false
                }
            } else {
                commonSourceID = detail.source.id
            }
        }
        return matchedCount == ids.count && commonSourceID != nil
    }

    public func mergeDrag(targetID: UUID, droppedID: UUID, undoManager: UndoManager?) {
        performMerge(
            operation: .drag(targetID: targetID, droppedID: droppedID),
            undoManager: undoManager
        )
    }

    public func mergeSelected(undoManager: UndoManager?) {
        let orderedIDs = highlights
            .filter { selectedHighlightIDs.contains($0.id) }
            .map(\.id)
        let idsToMerge = orderedIDs.count == selectedHighlightIDs.count
            ? orderedIDs
            : Array(selectedHighlightIDs)
        performMerge(
            operation: .selection(ids: idsToMerge),
            undoManager: undoManager
        )
    }

    private enum MergeOperation: Sendable {
        case drag(targetID: UUID, droppedID: UUID)
        case selection(ids: [UUID])
    }

    private func performMerge(operation: MergeOperation, undoManager: UndoManager?) {
        do {
            let result: (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)
            switch operation {
            case .drag(let targetID, let droppedID):
                result = try repository.mergeHighlightsDrag(targetID: targetID, droppedID: droppedID)
            case .selection(let ids):
                result = try repository.mergeHighlightsSelection(ids: ids)
            }

            bannerNotice = nil
            reload()
            let visibleIDs = Set(highlights.map(\.id))
            selectedHighlightIDs = Set([result.merged.id]).intersection(visibleIDs)
            onMutation?()

            if let undoManager {
                registerUndoRestore(
                    snapshot: result.snapshot,
                    redoOperation: operation,
                    undoManager: undoManager
                )
            }
        } catch MergeError.differentSources {
            bannerNotice = NoticeMessage.differentSourcesMergeRejected
        } catch MergeError.duplicateHighlightIDs, MergeError.insufficientHighlights {
            // Ignore self-drop or selections with fewer than 2 items.
        } catch {
            bannerNotice = "合并高亮失败：\(error.localizedDescription)"
        }
    }

    private func registerUndoRestore(
        snapshot: HighlightMergeSnapshot,
        redoOperation: MergeOperation,
        undoManager: UndoManager
    ) {
        undoManager.registerUndo(withTarget: self) { [weak undoManager] target in
            MainActor.assumeIsolated {
                guard let undoManager else { return }
                target.undoMerge(
                    snapshot: snapshot,
                    redoOperation: redoOperation,
                    undoManager: undoManager
                )
            }
        }
        if !undoManager.isUndoing && !undoManager.isRedoing {
            undoManager.setActionName("合并高亮")
        }
    }

    private func undoMerge(
        snapshot: HighlightMergeSnapshot,
        redoOperation: MergeOperation,
        undoManager: UndoManager
    ) {
        do {
            let restored = try repository.restoreMergeSnapshot(snapshot)
            bannerNotice = nil
            reload()
            let visibleIDs = Set(highlights.map(\.id))
            selectedHighlightIDs = Set(restored.map(\.id)).intersection(visibleIDs)
            onMutation?()

            undoManager.registerUndo(withTarget: self) { [weak undoManager] target in
                MainActor.assumeIsolated {
                    guard let undoManager else { return }
                    target.performMerge(operation: redoOperation, undoManager: undoManager)
                }
            }
            undoManager.setActionName("合并高亮")
        } catch {
            bannerNotice = "撤销合并失败：\(error.localizedDescription)"
        }
    }
}

@MainActor
enum LibraryExportPanels {
    static func exportSource(_ source: Source, using vm: LibraryViewModel) {
        let panel = NSSavePanel()
        panel.title = "导出为 Markdown"
        panel.prompt = "导出"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = MarkdownExporter.safeFileName(
            forTitle: source.title,
            existingNames: []
        )
        if let markdownType = UTType(filenameExtension: "md") {
            panel.allowedContentTypes = [markdownType]
        }
        if panel.runModal() == .OK, let url = panel.url {
            vm.exportSource(source.id, to: url)
        }
    }

    static func exportAllSources(using vm: LibraryViewModel) {
        let panel = NSOpenPanel()
        panel.title = "导出全部来源为 Markdown"
        panel.message = "请选择用于保存 Markdown 文件的文件夹"
        panel.prompt = "导出到此处"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let directoryURL = panel.url {
            vm.exportAllSources(to: directoryURL)
        }
    }

    static func exportSources(_ sources: [SourceSummary], using vm: LibraryViewModel) {
        let panel = NSOpenPanel()
        panel.title = "导出所选来源为 Markdown"
        panel.message = "请选择用于保存 \(sources.count) 个 Markdown 文件的文件夹"
        panel.prompt = "导出到此处"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let directoryURL = panel.url {
            vm.exportSources(Set(sources.map(\.id)), to: directoryURL)
        }
    }
}

@MainActor
enum LibraryFilePanels {
    static func initialDirectoryURL(for initialPath: String?) -> URL? {
        guard let initialPath else { return nil }
        let trimmed = initialPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        let parentDir = URL(fileURLWithPath: expanded).deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: parentDir.path(percentEncoded: false),
            isDirectory: &isDir
        ), isDir.boolValue else {
            return nil
        }
        return parentDir
    }

    static func choosePDFFile(initialPath: String?) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "选择本地 PDF 文件"
        panel.prompt = "选择"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.pdf]
        if let directoryURL = initialDirectoryURL(for: initialPath) {
            panel.directoryURL = directoryURL
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
