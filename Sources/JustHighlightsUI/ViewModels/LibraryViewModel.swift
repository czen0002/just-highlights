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
    @Published public var bannerNotice: String?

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

    public var currentHeaderTitle: String {
        switch filter {
        case .all:
            return "全部高亮"
        case .unannotated:
            return "无批注"
        case .source(let sourceID):
            return sources.first(where: { $0.id == sourceID })?.source.title ?? "来源"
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

    private let repository: any HighlightRepository
    private let onMutation: (@MainActor () -> Void)?
    private let onCopyText: (@MainActor (String) -> Void)?

    private var priorColumnVisibility: NavigationSplitViewVisibility = .all
    private var priorInspectorVisible: Bool = true

    public init(
        repository: any HighlightRepository,
        onMutation: (@MainActor () -> Void)? = nil,
        onCopyText: (@MainActor (String) -> Void)? = nil
    ) {
        self.repository = repository
        self.onMutation = onMutation
        self.onCopyText = onCopyText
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

            switch filter {
            case .source(let sourceID) where !fetchedSources.contains(where: { $0.id == sourceID }):
                filter = .all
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
        bannerNotice = nil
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
        do {
            try repository.deleteHighlight(id: id)
            selectedHighlightIDs.remove(id)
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

    public func updateSourceMetadata(
        id: UUID,
        title: String,
        url: String?,
        filePath: String?,
        ignoreNotFound: Bool = false
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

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
        } catch StorageError.sourceNotFound where ignoreNotFound {
            // Target source was deleted before a pending debounced edit flushed.
        } catch {
            bannerNotice = "更新来源信息失败：\(error.localizedDescription)"
        }
    }

    public func mergeSources(from sourceID: UUID, into targetSourceID: UUID) {
        guard sourceID != targetSourceID else { return }
        do {
            try repository.mergeSources(from: sourceID, into: targetSourceID)
            if filter == .source(sourceID) {
                filter = .source(targetSourceID)
            }
            reload()
            onMutation?()
        } catch {
            bannerNotice = "合并来源失败：\(error.localizedDescription)"
        }
    }

    public func deleteSource(id: UUID) {
        do {
            try repository.deleteSource(id: id)
            if filter == .source(id) {
                filter = .all
            }
            reload()
            onMutation?()
        } catch {
            bannerNotice = "删除来源失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Markdown Copy & Export

    @discardableResult
    public func copySingleMarkdown(id: UUID) -> String? {
        let detail = highlights.first(where: { $0.id == id })
            ?? (try? repository.fetchHighlight(id: id))
        guard let detail else {
            return nil
        }
        let markdown = MarkdownExporter.formatSingle(detail)
        onCopyText?(markdown)
        return markdown
    }

    public func exportSource(_ sourceID: UUID, to fileURL: URL) {
        do {
            try ExportService.exportSource(sourceID, from: repository, to: fileURL)
            bannerNotice = "已导出 \(fileURL.lastPathComponent)"
        } catch {
            bannerNotice = "导出失败：\(error.localizedDescription)"
        }
    }

    public func exportAllSources(to directoryURL: URL) {
        do {
            let exportedURLs = try ExportService.exportAllSources(from: repository, to: directoryURL)
            if exportedURLs.isEmpty {
                bannerNotice = "当前没有可导出的来源"
            } else {
                bannerNotice = "已导出 \(exportedURLs.count) 个 Markdown 文件"
            }
        } catch {
            bannerNotice = "导出失败：\(error.localizedDescription)"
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
}
