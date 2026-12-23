import AppKit
import AppLocalization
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
    @Published public var isSidebarCollapsed: Bool = false
    @Published public var sidebarSearchQuery: String = ""
    @Published public var isInspectorVisible: Bool = true
    @Published public private(set) var sources: [SourceSummary] = []
    @Published public private(set) var tags: [TagSummary] = []
    @Published public private(set) var counts: LibraryCounts = .zero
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
        for language in ResolvedLanguage.allCases {
            let exportedPrefix = L10n.Notice.exportedPrefix(language: language)
            if notice.hasPrefix(exportedPrefix) {
                return false
            }
            if notice == L10n.Notice.relocatedLocalFile(language: language) {
                return false
            }
        }
        return true
    }

    private func setNotice(_ message: String, isError: Bool) {
        pendingNotice = LibraryBannerNotice(
            message: message,
            isError: isError
        )
    }

    public var primarySelectedHighlight: HighlightDetail? {
        guard selectedHighlightIDs.count == 1, let id = selectedHighlightIDs.first else {
            return nil
        }
        return highlights.first(where: { $0.id == id })
    }

    public var isSingleSourceFilter: Bool {
        filter.sourceIDs.count == 1
    }

    public var activeSourceSummary: SourceSummary? {
        guard filter.sourceIDs.count == 1, let onlyID = filter.sourceIDs.first else {
            return nil
        }
        return sources.first(where: { $0.id == onlyID })
    }

    public var selectedSourceSummaries: [SourceSummary] {
        let selectedIDs = filter.sourceIDs
        guard !selectedIDs.isEmpty else {
            return []
        }
        return sources.filter { selectedIDs.contains($0.id) }
    }

    public var selectedTagSummaries: [TagSummary] {
        let selectedIDs = filter.tagIDs
        guard !selectedIDs.isEmpty else {
            return []
        }
        return tags.filter { selectedIDs.contains($0.id) }
    }

    public func canGoToSource(sourceID: UUID) -> Bool {
        let hasActiveSearchQuery = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isPureSingleTargetSource = (filter == .source(sourceID))
        return !(isPureSingleTargetSource && !hasActiveSearchQuery)
    }

    public var currentHeaderTitle: String {
        headerTitle(language: nil)
    }

    public func headerTitle(language: ResolvedLanguage?) -> String {
        if filter.isAll {
            return L10n.Sidebar.allHighlights(language: language)
        }

        var segments: [String] = []

        switch filter.annotationScope {
        case .all:
            break
        case .annotated:
            segments.append(L10n.Sidebar.annotated(language: language))
        case .unannotated:
            segments.append(L10n.Sidebar.unannotated(language: language))
        }

        if !filter.sourceIDs.isEmpty {
            if filter.sourceIDs.count == 1 {
                segments.append(
                    activeSourceSummary?.source.title
                        ?? L10n.MainWindow.sourceHeaderFallback(language: language)
                )
            } else {
                let count = selectedSourceSummaries.isEmpty ? filter.sourceIDs.count : selectedSourceSummaries.count
                segments.append(L10n.MainWindow.selectedSourcesHeader(count, language: language))
            }
        }

        if !filter.tagIDs.isEmpty {
            if filter.tagIDs.count == 1 {
                if let first = selectedTagSummaries.first {
                    segments.append("#\(first.tag.name)")
                } else {
                    segments.append(L10n.MainWindow.tagHeaderFallback(language: language))
                }
            } else {
                if let first = selectedTagSummaries.first {
                    segments.append("#\(first.tag.name) +\(filter.tagIDs.count - 1)")
                } else {
                    segments.append(L10n.MainWindow.selectedTagsHeader(filter.tagIDs.count, language: language))
                }
            }
        }

        return segments.isEmpty
            ? L10n.Sidebar.allHighlights(language: language)
            : segments.joined(separator: " · ")
    }

    public var filteredSourcesForSidebar: [SourceSummary] {
        let query = sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return sources
        }
        return sources.filter { summary in
            summary.source.title.localizedCaseInsensitiveContains(query)
        }
    }

    public var filteredTagsForSidebar: [TagSummary] {
        let query = sidebarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return tags
        }
        let stripped = query.hasPrefix("#") ? String(query.dropFirst()) : query
        guard !stripped.isEmpty else {
            return tags
        }
        return tags.filter { summary in
            summary.tag.name.localizedCaseInsensitiveContains(stripped)
        }
    }

    public var canMergeSelected: Bool {
        canMerge(ids: selectedHighlightIDs)
    }

    private static var missingLocalFileNotice: String { L10n.Notice.missingLocalFile() }
    private static var relocatedLocalFileNotice: String { L10n.Notice.relocatedLocalFile() }

    private let repository: any HighlightRepository
    private let onMutation: (@MainActor () -> Void)?
    private let onCopyText: (@MainActor (String) -> Void)?
    private let onOpenURL: @MainActor (URL) -> Void
    private let onRevealFile: @MainActor (URL) -> Void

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

            let existingSourceIDs = Set(fetchedSources.map(\.id))
            let existingTagIDs = Set(fetchedTags.map(\.id))
            let prunedFilter = HighlightFilter(
                annotationScope: filter.annotationScope,
                sourceIDs: filter.sourceIDs.intersection(existingSourceIDs),
                tagIDs: filter.tagIDs.intersection(existingTagIDs)
            )
            if prunedFilter != filter {
                filter = prunedFilter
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
            setNotice(L10n.Notice.loadHighlightsFailed(error.localizedDescription), isError: true)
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
            setNotice(L10n.Notice.focusHighlightFailed(error.localizedDescription), isError: true)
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

    public func toggleSidebar() {
        isSidebarCollapsed.toggle()
    }

    public func toggleBoardMode() {
        switch viewMode {
        case .list:
            priorInspectorVisible = isInspectorVisible
            viewMode = .board
            isInspectorVisible = false
        case .board:
            viewMode = .list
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
            setNotice(L10n.Notice.saveHighlightFailed(error.localizedDescription), isError: true)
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
            setNotice(L10n.Notice.deleteHighlightFailed(error.localizedDescription), isError: true)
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
            setNotice(L10n.Notice.renameSourceFailed(error.localizedDescription), isError: true)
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
                setNotice(error.localizedDescription, isError: true)
            default:
                setNotice(L10n.Notice.updateSourceMetadataFailed(error.localizedDescription), isError: true)
            }
            return false
        } catch {
            setNotice(L10n.Notice.updateSourceMetadataFailed(error.localizedDescription), isError: true)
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
            formatFailure: { L10n.Notice.openLocalFileFailed($0) },
            action: onOpenURL
        )
    }

    public func revealLocalFileInFinder(for sourceID: UUID) {
        resolveAndPerformLocalFileAction(
            for: sourceID,
            formatFailure: { L10n.Notice.revealLocalFileFailed($0) },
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
            setNotice(Self.relocatedLocalFileNotice, isError: false)
        } catch let error as StorageError {
            switch error {
            case .duplicateSourceCanonicalKey, .invalidLocalFilePath:
                setNotice(error.localizedDescription, isError: true)
            default:
                setNotice(L10n.Notice.relocateLocalFileFailed(error.localizedDescription), isError: true)
            }
        } catch {
            setNotice(L10n.Notice.relocateLocalFileFailed(error.localizedDescription), isError: true)
        }
    }

    private func resolveAndPerformLocalFileAction(
        for sourceID: UUID,
        formatFailure: (String) -> String,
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
                setNotice(Self.missingLocalFileNotice, isError: true)
            case .noFilePath:
                applyNoFilePathStatus(for: sourceID)
                setNotice(Self.missingLocalFileNotice, isError: true)
            }
        } catch {
            setNotice(formatFailure(error.localizedDescription), isError: true)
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
            if !filter.sourceIDs.isDisjoint(with: movingIDs) {
                filter = filter.settingSources(
                    filter.sourceIDs.subtracting(movingIDs).union([targetSourceID])
                )
            }
            reload()
            onMutation?()
        } catch {
            setNotice(L10n.Notice.mergeSourcesFailed(error.localizedDescription), isError: true)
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
            if !filter.sourceIDs.isDisjoint(with: ids) {
                filter = filter.settingSources(filter.sourceIDs.subtracting(ids))
            }
            reload()
            onMutation?()
        } catch {
            setNotice(L10n.Notice.deleteSourcesFailed(error.localizedDescription), isError: true)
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
                message: L10n.Notice.exportedFile(fileURL.lastPathComponent),
                subtitle: L10n.Notice.clickToOpenFile(),
                isError: false,
                autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
                openTarget: .file(fileURL)
            )
        } catch {
            setNotice(L10n.Notice.exportFailed(error.localizedDescription), isError: true)
        }
    }

    public func exportAllSources(to directoryURL: URL) {
        do {
            let exportedURLs = try ExportService.exportAllSources(from: repository, to: directoryURL)
            applyBatchExportNotice(exportedURLs: exportedURLs, directoryURL: directoryURL)
        } catch {
            setNotice(L10n.Notice.exportFailed(error.localizedDescription), isError: true)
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
            setNotice(L10n.Notice.exportFailed(error.localizedDescription), isError: true)
        }
    }

    private func applyBatchExportNotice(exportedURLs: [URL], directoryURL: URL) {
        if exportedURLs.isEmpty {
            setNotice(L10n.Notice.noSourcesToExport(), isError: true)
        } else if exportedURLs.count == 1 {
            pendingNotice = LibraryBannerNotice(
                message: L10n.Notice.exportedMarkdownFiles(1),
                subtitle: L10n.Notice.clickToOpenFile(),
                isError: false,
                autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
                openTarget: .file(exportedURLs[0])
            )
        } else {
            pendingNotice = LibraryBannerNotice(
                message: L10n.Notice.exportedMarkdownFiles(exportedURLs.count),
                subtitle: L10n.Notice.clickToOpenFolder(),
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
                setNotice(L10n.Notice.cannotOpenExportedFile(), isError: true)
                return false
            }
            onOpenURL(url)
            return true
        case .directory(let url):
            guard exists && isDirectory.boolValue else {
                setNotice(L10n.Notice.cannotOpenExportedFolder(), isError: true)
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

            pendingNotice = nil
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
            setNotice(NoticeMessage.differentSourcesMergeRejected, isError: true)
        } catch MergeError.duplicateHighlightIDs, MergeError.insufficientHighlights {
            // Ignore self-drop or selections with fewer than 2 items.
        } catch {
            setNotice(L10n.Notice.mergeHighlightsFailed(error.localizedDescription), isError: true)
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
            undoManager.setActionName(L10n.Undo.mergeHighlights())
        }
    }

    private func undoMerge(
        snapshot: HighlightMergeSnapshot,
        redoOperation: MergeOperation,
        undoManager: UndoManager
    ) {
        do {
            let restored = try repository.restoreMergeSnapshot(snapshot)
            pendingNotice = nil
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
            undoManager.setActionName(L10n.Undo.mergeHighlights())
        } catch {
            setNotice(L10n.Notice.undoMergeFailed(error.localizedDescription), isError: true)
        }
    }
}

@MainActor
enum LibraryExportPanels {
    static func exportSource(_ source: Source, using vm: LibraryViewModel) {
        let panel = NSSavePanel()
        panel.title = L10n.Panels.exportSourceTitle()
        panel.prompt = L10n.Panels.exportSourcePrompt()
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
        panel.title = L10n.Panels.exportAllTitle()
        panel.message = L10n.Panels.exportAllMessage()
        panel.prompt = L10n.Panels.exportHerePrompt()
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
        panel.title = L10n.Panels.exportSelectedTitle()
        panel.message = L10n.Panels.exportSelectedMessage(sources.count)
        panel.prompt = L10n.Panels.exportHerePrompt()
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
        panel.title = L10n.Panels.choosePDFTitle()
        panel.prompt = L10n.Panels.choosePrompt()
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
