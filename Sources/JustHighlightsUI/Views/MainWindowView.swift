import AppKit
import AppLocalization
import CoreModel
import Storage
import SwiftUI

enum CollapsedTopbarChipID: Hashable, Sendable {
    case all
    case annotated
    case unannotated
    case sources
    case tags
}

struct CollapsedTopbarChipFramesKey: PreferenceKey {
    static let defaultValue: [CollapsedTopbarChipID: CGRect] = [:]

    static func reduce(
        value: inout [CollapsedTopbarChipID: CGRect],
        nextValue: () -> [CollapsedTopbarChipID: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

enum MainWindowLayout {
    static let sidebarWidth: CGFloat = 256
    static let highlightListMinWidth: CGFloat = 320
    static let inspectorMinWidth: CGFloat = 420
    static let splitDividerThickness: CGFloat = 1
    static let expandedMinimumContentWidth: CGFloat =
        sidebarWidth + SageBorder.hairline + highlightListMinWidth + splitDividerThickness + inspectorMinWidth
    static let minimumWindowWidth: CGFloat = 1000
    static let minimumWindowHeight: CGFloat = 600
    static let paneHeaderHeight: CGFloat = 56
    static let trafficLightClearance: CGFloat = 76
    static let topbarCoordinateSpace = "JustHighlights.MainWindowTopbar"
}

public struct MainWindowView: View {
    public static let minimumWindowWidth: CGFloat = MainWindowLayout.minimumWindowWidth
    public static let minimumWindowHeight: CGFloat = MainWindowLayout.minimumWindowHeight

    @ObservedObject private var appState: AppState
    @StateObject private var session: MainWindowSession

    public init(appState: AppState) {
        self.appState = appState
        _session = StateObject(wrappedValue: MainWindowSession(appState: appState))
    }

    public var body: some View {
        MainWindowContentView(
            appState: appState,
            vm: session.vm,
            revisionBridge: session.revisionBridge
        )
    }
}

struct MainWindowContentView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var vm: LibraryViewModel
    let revisionBridge: LibraryRevisionBridge
    @Environment(\.appLanguage) private var language

    @FocusState private var isSearchFocused: Bool
    @StateObject private var hostWindowBox = MainWindowHostBox()
    @State private var isSourcesPopoverPresented: Bool = false
    @State private var isTagsPopoverPresented: Bool = false
    @State private var sourcePopoverQuery: String = ""

    var body: some View {
        HStack(spacing: 0) {
            if !vm.isSidebarCollapsed {
                HStack(spacing: 0) {
                    SidebarView(vm: vm)
                        .frame(width: MainWindowLayout.sidebarWidth)
                        .frame(maxHeight: .infinity)

                    Rectangle()
                        .fill(SageColors.outlineVariant)
                        .frame(width: SageBorder.hairline)
                        .frame(maxHeight: .infinity)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            workspaceColumn
        }
        .background(SageColors.surface)
        .background(
            WindowAccessorView { window in
                hostWindowBox.window = window
            }
        )
        .ignoresSafeArea(.container, edges: .top)
        .frame(
            minWidth: MainWindowLayout.minimumWindowWidth,
            minHeight: MainWindowLayout.minimumWindowHeight
        )
        .onAppear {
            vm.reload()
            applyPendingHighlightFocusIfNeeded()
            forwardPendingNoticeIfNeeded(vm.pendingNotice)
        }
        .onChange(of: appState.libraryRevision) { _, newRevision in
            if revisionBridge.shouldReload(for: newRevision) {
                vm.reloadAfterExternalChange()
            }
        }
        .onChange(of: appState.pendingHighlightFocus) { _, _ in
            applyPendingHighlightFocusIfNeeded()
        }
        .onChange(of: vm.filter) { _, _ in
            vm.reload()
        }
        .onChange(of: vm.searchQuery) { _, _ in
            vm.reload()
        }
        .onChange(of: vm.pendingNotice) { _, newNotice in
            forwardPendingNoticeIfNeeded(newNotice)
        }
        .onChange(of: vm.isSidebarCollapsed) { _, collapsed in
            if !collapsed {
                isSourcesPopoverPresented = false
                isTagsPopoverPresented = false
            }
        }
        .onChange(of: isSourcesPopoverPresented) { _, presented in
            if !presented {
                sourcePopoverQuery = ""
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .justHighlightsToggleSidebar)) { _ in
            guard Self.shouldHandleWindowCommand(
                hostWindow: hostWindowBox.window,
                keyWindow: NSApp?.keyWindow
            ) else { return }
            toggleSidebarAnimated()
        }
        .onReceive(NotificationCenter.default.publisher(for: .justHighlightsFocusSearch)) { _ in
            guard Self.shouldHandleWindowCommand(
                hostWindow: hostWindowBox.window,
                keyWindow: NSApp?.keyWindow
            ) else { return }
            isSearchFocused = true
        }
    }

    // MARK: - Internal Testable Helpers

    internal static func shouldHandleWindowCommand(
        hostWindow: NSWindow?,
        keyWindow: NSWindow?
    ) -> Bool {
        guard let keyWindow else { return true }
        if keyWindow.attachedSheet != nil {
            return false
        }
        if let hostWindow, keyWindow !== hostWindow {
            return false
        }
        return true
    }

    internal enum ToolbarExportMode: Equatable {
        case single(SourceSummary)
        case multiple([SourceSummary])
        case all
    }

    internal static func toolbarExportMode(for vm: LibraryViewModel) -> ToolbarExportMode {
        if let activeSource = vm.activeSourceSummary {
            return .single(activeSource)
        }
        let selectedSources = vm.selectedSourceSummaries
        if selectedSources.count > 1 {
            return .multiple(selectedSources)
        }
        return .all
    }

    internal static func toolbarExportHelpText(
        for mode: ToolbarExportMode,
        language: ResolvedLanguage? = nil
    ) -> String {
        switch mode {
        case .single:
            return L10n.MainWindow.exportHelpSingle(language: language)
        case .multiple:
            return L10n.MainWindow.exportHelpMultiple(language: language)
        case .all:
            return L10n.MainWindow.exportHelpAll(language: language)
        }
    }

    internal static func isErrorNotice(_ notice: String) -> Bool {
        LibraryViewModel.isErrorNotice(notice)
    }

    internal static func forwardNotice(
        _ notice: LibraryBannerNotice,
        to toastController: ToastPanelController,
        onOpenTarget: @escaping @MainActor (ExportOpenTarget) -> Void
    ) {
        let onTap: (() -> Void)? = notice.openTarget.map { target in
            {
                onOpenTarget(target)
            }
        }
        toastController.showNotice(
            notice.message,
            isError: notice.isError,
            subtitle: notice.subtitle,
            autoDismissDuration: notice.autoDismissDuration,
            onTap: onTap
        )
    }

    internal static func usesCollapsedTopbarFilters(for vm: LibraryViewModel) -> Bool {
        vm.isSidebarCollapsed
    }

    internal static func filteredPopoverSources(
        _ sources: [SourceSummary],
        query: String
    ) -> [SourceSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return sources
        }
        return sources.filter { $0.source.title.localizedCaseInsensitiveContains(trimmed) }
    }

    internal enum ExpandedActiveFilterChipAction: Equatable, Sendable {
        case clearAnnotationScope
        case clearSources
        case removeTag(UUID)
    }

    internal struct ExpandedActiveFilterChipItem: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let systemImage: String?
        let style: SageActiveFilterChip.Style
        let maxTitleWidth: CGFloat?
        let action: ExpandedActiveFilterChipAction
    }

    internal static func expandedActiveFilterChips(
        for vm: LibraryViewModel,
        language: ResolvedLanguage? = nil
    ) -> [ExpandedActiveFilterChipItem] {
        var chips: [ExpandedActiveFilterChipItem] = []

        switch vm.filter.annotationScope {
        case .all:
            break
        case .annotated:
            chips.append(
                ExpandedActiveFilterChipItem(
                    id: "annotation.annotated",
                    title: L10n.Sidebar.annotated(language: language),
                    systemImage: "note.text",
                    style: .standard,
                    maxTitleWidth: nil,
                    action: .clearAnnotationScope
                )
            )
        case .unannotated:
            chips.append(
                ExpandedActiveFilterChipItem(
                    id: "annotation.unannotated",
                    title: L10n.Sidebar.unannotated(language: language),
                    systemImage: "note",
                    style: .standard,
                    maxTitleWidth: nil,
                    action: .clearAnnotationScope
                )
            )
        }

        if !vm.filter.sourceIDs.isEmpty {
            if vm.filter.sourceIDs.count == 1 {
                chips.append(
                    ExpandedActiveFilterChipItem(
                        id: "sources",
                        title: vm.activeSourceSummary?.source.title
                            ?? L10n.MainWindow.sourceHeaderFallback(language: language),
                        systemImage: vm.activeSourceSummary?.source.kind.sidebarSymbolName ?? "folder",
                        style: .standard,
                        maxTitleWidth: 180,
                        action: .clearSources
                    )
                )
            } else {
                let count = vm.selectedSourceSummaries.isEmpty
                    ? vm.filter.sourceIDs.count
                    : vm.selectedSourceSummaries.count
                chips.append(
                    ExpandedActiveFilterChipItem(
                        id: "sources",
                        title: L10n.MainWindow.selectedSourcesHeader(count, language: language),
                        systemImage: "folder",
                        style: .standard,
                        maxTitleWidth: nil,
                        action: .clearSources
                    )
                )
            }
        }

        if !vm.filter.tagIDs.isEmpty {
            let selectedSummaries = vm.selectedTagSummaries
            for summary in selectedSummaries {
                chips.append(
                    ExpandedActiveFilterChipItem(
                        id: "tag.\(summary.id.uuidString)",
                        title: "#\(summary.tag.name)",
                        systemImage: nil,
                        style: .tag,
                        maxTitleWidth: 150,
                        action: .removeTag(summary.id)
                    )
                )
            }

            let matchedTagIDs = Set(selectedSummaries.map(\.id))
            let remainingTagIDs = vm.filter.tagIDs
                .subtracting(matchedTagIDs)
                .sorted { $0.uuidString < $1.uuidString }
            for id in remainingTagIDs {
                chips.append(
                    ExpandedActiveFilterChipItem(
                        id: "tag.\(id.uuidString)",
                        title: L10n.MainWindow.tagHeaderFallback(language: language),
                        systemImage: nil,
                        style: .tag,
                        maxTitleWidth: nil,
                        action: .removeTag(id)
                    )
                )
            }
        }

        return chips
    }

    internal static func applyExpandedFilterChipAction(
        _ action: ExpandedActiveFilterChipAction,
        to filter: HighlightFilter
    ) -> HighlightFilter {
        switch action {
        case .clearAnnotationScope:
            return filter.clearingAnnotationScope()
        case .clearSources:
            return filter.clearingSources()
        case .removeTag(let id):
            var next = filter
            next.tagIDs.remove(id)
            return next
        }
    }

    internal static func collapsedSourcesChipTitle(
        for vm: LibraryViewModel,
        language: ResolvedLanguage? = nil
    ) -> String {
        let selectedIDs = vm.filter.sourceIDs
        if selectedIDs.isEmpty {
            return L10n.Sidebar.sourcesSection(language: language).localizedCapitalized
        }
        if selectedIDs.count == 1 {
            return vm.activeSourceSummary?.source.title
                ?? L10n.MainWindow.sourceHeaderFallback(language: language)
        }
        let count = vm.selectedSourceSummaries.isEmpty ? selectedIDs.count : vm.selectedSourceSummaries.count
        return L10n.MainWindow.selectedSourcesHeader(count, language: language)
    }

    internal static func collapsedTagsChipTitle(
        for vm: LibraryViewModel,
        language: ResolvedLanguage? = nil
    ) -> String {
        let selectedIDs = vm.filter.tagIDs
        if selectedIDs.isEmpty {
            return L10n.Sidebar.tagsSection(language: language).localizedCapitalized
        }
        if selectedIDs.count == 1 {
            return vm.selectedTagSummaries.first.map { "#\($0.tag.name)" }
                ?? L10n.MainWindow.tagHeaderFallback(language: language)
        }
        return vm.selectedTagSummaries.first.map { "#\($0.tag.name) +\(selectedIDs.count - 1)" }
            ?? L10n.MainWindow.selectedTagsHeader(selectedIDs.count, language: language)
    }

    internal static func resolveSourcePopoverTap(
        currentFilter: HighlightFilter,
        tappedSourceID: UUID,
        isCommandPressed: Bool
    ) -> (nextFilter: HighlightFilter, shouldDismissPopover: Bool) {
        if isCommandPressed {
            var nextSourceIDs = currentFilter.sourceIDs
            if nextSourceIDs.contains(tappedSourceID) {
                nextSourceIDs.remove(tappedSourceID)
            } else {
                nextSourceIDs.insert(tappedSourceID)
            }
            return (currentFilter.settingSources(nextSourceIDs), false)
        }

        if currentFilter.sourceIDs == [tappedSourceID] {
            return (currentFilter.clearingSources(), true)
        }

        return (currentFilter.settingSources([tappedSourceID]), true)
    }

    internal static func resolveTagPopoverTap(
        currentFilter: HighlightFilter,
        tappedTagID: UUID?
    ) -> (nextFilter: HighlightFilter, shouldDismissPopover: Bool) {
        guard let tappedTagID else {
            return (currentFilter.clearingTags(), true)
        }
        return (currentFilter.togglingTag(tappedTagID), false)
    }

    // MARK: - Actions & Coordination

    private func toggleSidebarAnimated() {
        let animation = vm.isSidebarCollapsed ? SageMotion.surfaceEnter : SageMotion.surfaceExit
        withAnimation(animation) {
            vm.toggleSidebar()
        }
    }

    private func applyPendingHighlightFocusIfNeeded() {
        guard let request = appState.pendingHighlightFocus else { return }
        appState.consumePendingHighlightFocus(id: request.id)
        _ = vm.focusHighlight(id: request.highlightID)
    }

    private func forwardPendingNoticeIfNeeded(_ notice: LibraryBannerNotice?) {
        guard let notice else { return }
        vm.consumePendingNotice(id: notice.id)
        Self.forwardNotice(notice, to: appState.toastController) { target in
            _ = vm.openExportedTarget(target)
        }
    }

    // MARK: - Workspace Column

    private var workspaceColumn: some View {
        VStack(spacing: 0) {
            unifiedTopCommandBar

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            workspaceContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SageColors.surface)
    }

    private var unifiedTopCommandBar: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            if Self.usesCollapsedTopbarFilters(for: vm) {
                collapsedLeadingControls
            } else if vm.filter.isAll {
                activeFilterStatusPill
                Spacer(minLength: SageSpacing.gutterSM)
            } else {
                activeFilterChipsBar
            }

            trailingCommandControls
                .layoutPriority(1)
        }
        .padding(
            .leading,
            vm.isSidebarCollapsed ? MainWindowLayout.trafficLightClearance : SageSpacing.pageMargin
        )
        .padding(.trailing, SageSpacing.pageMargin)
        .padding(.vertical, SageSpacing.gutterMD)
        .frame(minHeight: MainWindowLayout.paneHeaderHeight)
        .background(SageColors.surfaceContainerLow)
        .coordinateSpace(name: MainWindowLayout.topbarCoordinateSpace)
    }

    private var activeFilterChipsBar: some View {
        let chips = Self.expandedActiveFilterChips(for: vm, language: language)

        return HStack(spacing: SageSpacing.gutterSM) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SageSpacing.gutterXS) {
                    ForEach(chips) { chip in
                        SageActiveFilterChip(
                            title: chip.title,
                            systemImage: chip.systemImage,
                            style: chip.style,
                            maxTitleWidth: chip.maxTitleWidth,
                            removeAccessibilityLabel: L10n.MainWindow.removeFilterAccessibility(
                                chip.title,
                                language: language
                            )
                        ) {
                            vm.filter = Self.applyExpandedFilterChipAction(chip.action, to: vm.filter)
                        }
                    }
                }
                .padding(.vertical, 1)
            }
            .fixedSize(horizontal: false, vertical: true)

            Text("\(vm.highlights.count)")
                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                .lineLimit(1)
                .fixedSize()

            if chips.count >= 2 {
                Button(L10n.MainWindow.clearAllFilters(language: language)) {
                    vm.filter = .all
                }
                .buttonStyle(SageSecondaryButtonStyle(compact: true))
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var activeFilterStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SageColors.primary)
                .fixedSize()

            Text(vm.headerTitle(language: language))
                .sageText(.labelMd, color: SageColors.onSurface)
                .lineLimit(1)
                .truncationMode(.tail)

            Text("\(vm.highlights.count)")
                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, SageSpacing.gutterMD)
        .padding(.vertical, 5)
        .background(Capsule().fill(SageColors.surfaceContainerLowest))
        .overlay(
            Capsule().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
        )
    }

    private var collapsedLeadingControls: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            Button {
                toggleSidebarAnimated()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(SageIconButtonStyle(size: 32, isCircular: true))
            .background(Circle().fill(SageColors.surfaceContainerLowest))
            .overlay(
                Circle().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
            )
            .help(L10n.Sidebar.toggleShowHelp(language: language))
            .accessibilityLabel(L10n.Sidebar.toggleShowHelp(language: language))

            collapsedFilterBar
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var collapsedFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SageSpacing.gutterXS) {
                SageFilterChip(
                    title: L10n.Sidebar.allHighlights(language: language),
                    count: vm.counts.all,
                    isSelected: vm.filter.isAll
                ) {
                    isSourcesPopoverPresented = false
                    isTagsPopoverPresented = false
                    vm.filter = .all
                }
                .fixedSize(horizontal: true, vertical: false)
                .reportCollapsedChipFrame(.all)

                SageFilterChip(
                    title: L10n.Sidebar.annotated(language: language),
                    count: vm.counts.annotated,
                    isSelected: vm.filter.annotationScope == .annotated
                ) {
                    isSourcesPopoverPresented = false
                    isTagsPopoverPresented = false
                    vm.filter = vm.filter.togglingAnnotated()
                }
                .fixedSize(horizontal: true, vertical: false)
                .reportCollapsedChipFrame(.annotated)

                SageFilterChip(
                    title: L10n.Sidebar.unannotated(language: language),
                    count: vm.counts.unannotated,
                    isSelected: vm.filter.annotationScope == .unannotated
                ) {
                    isSourcesPopoverPresented = false
                    isTagsPopoverPresented = false
                    vm.filter = vm.filter.togglingUnannotated()
                }
                .fixedSize(horizontal: true, vertical: false)
                .reportCollapsedChipFrame(.unannotated)

                MaxWidthCapLayout(maxWidth: 184) {
                    SageFilterChip(
                        title: Self.collapsedSourcesChipTitle(for: vm, language: language),
                        count: vm.sources.count,
                        systemImage: "folder",
                        showChevron: true,
                        isSelected: !vm.filter.sourceIDs.isEmpty
                    ) {
                        isTagsPopoverPresented = false
                        isSourcesPopoverPresented.toggle()
                    }
                }
                .reportCollapsedChipFrame(.sources)
                .popover(isPresented: $isSourcesPopoverPresented, arrowEdge: .bottom) {
                    CollapsedSourcesPopoverView(
                        vm: vm,
                        query: $sourcePopoverQuery,
                        onDismiss: {
                            isSourcesPopoverPresented = false
                        }
                    )
                }

                MaxWidthCapLayout(maxWidth: 168) {
                    SageFilterChip(
                        title: Self.collapsedTagsChipTitle(for: vm, language: language),
                        count: vm.tags.count,
                        systemImage: "tag",
                        showChevron: true,
                        isSelected: !vm.filter.tagIDs.isEmpty
                    ) {
                        isSourcesPopoverPresented = false
                        isTagsPopoverPresented.toggle()
                    }
                }
                .reportCollapsedChipFrame(.tags)
                .popover(isPresented: $isTagsPopoverPresented, arrowEdge: .bottom) {
                    CollapsedTagsPopoverView(
                        vm: vm,
                        onDismiss: {
                            isTagsPopoverPresented = false
                        }
                    )
                }
            }
            .padding(.vertical, 1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var trailingCommandControls: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            SageSearchField(
                placeholder: L10n.MainWindow.searchPlaceholder(language: language),
                text: $vm.searchQuery,
                shortcutHint: "⌘F",
                isFocused: $isSearchFocused
            )
            .frame(minWidth: 150, idealWidth: 184, maxWidth: 184)

            Button {
                vm.toggleBoardMode()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: vm.viewMode == .list ? "square.grid.2x2" : "list.bullet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SageColors.primary)
                    Text(
                        vm.viewMode == .list
                            ? L10n.MainWindow.boardMode(language: language)
                            : L10n.MainWindow.listMode(language: language)
                    )
                    .lineLimit(1)
                    Text("⌘2")
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                }
            }
            .buttonStyle(SageSecondaryButtonStyle(isActive: vm.viewMode == .board))
            .fixedSize(horizontal: true, vertical: false)
            .keyboardShortcut("2", modifiers: .command)
            .help(L10n.MainWindow.toggleViewModeHelp(language: language))

            Button {
                switch Self.toolbarExportMode(for: vm) {
                case .single(let activeSource):
                    LibraryExportPanels.exportSource(activeSource.source, using: vm)
                case .multiple(let selectedSources):
                    LibraryExportPanels.exportSources(selectedSources, using: vm)
                case .all:
                    LibraryExportPanels.exportAllSources(using: vm)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .medium))
                    Text(L10n.MainWindow.exportButton(language: language))
                        .lineLimit(1)
                }
            }
            .buttonStyle(SagePrimaryButtonStyle())
            .fixedSize(horizontal: true, vertical: false)
            .help(Self.toolbarExportHelpText(for: Self.toolbarExportMode(for: vm), language: language))
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        if vm.viewMode == .list {
            HSplitView {
                HighlightListView(vm: vm)
                    .frame(
                        minWidth: MainWindowLayout.highlightListMinWidth,
                        idealWidth: 420,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                HighlightInspectorView(vm: vm)
                    .frame(
                        minWidth: MainWindowLayout.inspectorMinWidth,
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            BoardGridView(vm: vm)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Collapsed Filter Popovers

private struct CollapsedSourcesPopoverView: View {
    @ObservedObject var vm: LibraryViewModel
    @Binding var query: String
    let onDismiss: () -> Void
    @Environment(\.appLanguage) private var language

    private var filteredSources: [SourceSummary] {
        MainWindowContentView.filteredPopoverSources(vm.sources, query: query)
    }

    private var isAllSourcesSelected: Bool {
        vm.filter.sourceIDs.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            SageSearchField(
                placeholder: L10n.MainWindow.collapsedFilterSourcesPlaceholder(language: language),
                text: $query
            )
            .padding(SageSpacing.gutterSM)
            .background(SageColors.surfaceContainerLow)

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    PopoverOptionRow(isSelected: isAllSourcesSelected) {
                        vm.filter = vm.filter.clearingSources()
                        onDismiss()
                    } content: {
                        HStack(spacing: SageSpacing.gutterSM) {
                            Image(systemName: isAllSourcesSelected ? "checkmark" : "folder")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(
                                    isAllSourcesSelected ? SageColors.primary : SageColors.onSurfaceVariant
                                )
                                .frame(width: 14)

                            Text(L10n.MainWindow.collapsedAllSources(language: language))
                                .sageText(.labelMd, color: SageColors.onSurface)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: SageSpacing.gutterSM)

                            Text("\(vm.counts.all)")
                                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                        }
                    }

                    if filteredSources.isEmpty {
                        Text(L10n.Sidebar.emptySources(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .padding(.horizontal, SageSpacing.gutterSM)
                            .padding(.vertical, SageSpacing.gutterMD)
                    } else {
                        ForEach(filteredSources) { summary in
                            let isSelected = vm.filter.sourceIDs.contains(summary.id)
                            PopoverOptionRow(isSelected: isSelected) {
                                let isCommandPressed = NSEvent.modifierFlags.contains(.command)
                                let result = MainWindowContentView.resolveSourcePopoverTap(
                                    currentFilter: vm.filter,
                                    tappedSourceID: summary.id,
                                    isCommandPressed: isCommandPressed
                                )
                                vm.filter = result.nextFilter
                                if result.shouldDismissPopover {
                                    onDismiss()
                                }
                            } content: {
                                HStack(spacing: SageSpacing.gutterSM) {
                                    Image(
                                        systemName: isSelected
                                            ? "checkmark"
                                            : summary.source.kind.sidebarSymbolName
                                    )
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(
                                        isSelected ? SageColors.primary : SageColors.onSurfaceVariant
                                    )
                                    .frame(width: 14)

                                    Text(summary.source.title)
                                        .sageText(.bodySm, color: SageColors.onSurface)
                                        .lineLimit(1)
                                        .truncationMode(.tail)

                                    Spacer(minLength: SageSpacing.gutterSM)

                                    Text("\(summary.highlightCount)")
                                        .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                                }
                            }
                        }
                    }
                }
                .padding(SageSpacing.gutterXS)
            }
            .frame(maxHeight: 256)
        }
        .frame(width: 320)
        .background(SageColors.surface)
    }
}

private struct CollapsedTagsPopoverView: View {
    @ObservedObject var vm: LibraryViewModel
    let onDismiss: () -> Void
    @Environment(\.appLanguage) private var language

    private var isAllTagsSelected: Bool {
        vm.filter.tagIDs.isEmpty
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                PopoverOptionRow(isSelected: isAllTagsSelected) {
                    let result = MainWindowContentView.resolveTagPopoverTap(
                        currentFilter: vm.filter,
                        tappedTagID: nil
                    )
                    vm.filter = result.nextFilter
                    if result.shouldDismissPopover {
                        onDismiss()
                    }
                } content: {
                    HStack(spacing: SageSpacing.gutterSM) {
                        Image(systemName: isAllTagsSelected ? "checkmark" : "tag")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(
                                isAllTagsSelected ? SageColors.primary : SageColors.onSurfaceVariant
                            )
                            .frame(width: 14)

                        Text(L10n.MainWindow.collapsedAllTags(language: language))
                            .sageText(.labelMd, color: SageColors.onSurface)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: SageSpacing.gutterSM)

                        Text("\(vm.counts.all)")
                            .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                    }
                }

                if vm.tags.isEmpty {
                    Text(L10n.Sidebar.emptyTags(language: language))
                        .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                        .padding(.horizontal, SageSpacing.gutterSM)
                        .padding(.vertical, SageSpacing.gutterMD)
                } else {
                    ForEach(vm.tags) { summary in
                        let isSelected = vm.filter.tagIDs.contains(summary.id)
                        PopoverOptionRow(isSelected: isSelected) {
                            let result = MainWindowContentView.resolveTagPopoverTap(
                                currentFilter: vm.filter,
                                tappedTagID: summary.id
                            )
                            vm.filter = result.nextFilter
                            if result.shouldDismissPopover {
                                onDismiss()
                            }
                        } content: {
                            HStack(spacing: SageSpacing.gutterSM) {
                                SageTagChip(name: summary.tag.name, isSelected: isSelected)

                                Spacer(minLength: SageSpacing.gutterSM)

                                Text("\(summary.highlightCount)")
                                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                            }
                        }
                    }
                }
            }
            .padding(SageSpacing.gutterXS)
        }
        .frame(width: 256)
        .frame(maxHeight: 280)
        .background(SageColors.surface)
    }
}

private struct PopoverOptionRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    private let content: () -> Content

    @State private var isHovered: Bool = false

    init(
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.isSelected = isSelected
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content()
                .padding(.horizontal, SageSpacing.gutterSM)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }

    private var backgroundColor: Color {
        if isSelected {
            return SageColors.surfaceContainerLow
        }
        return isHovered ? SageColors.surfaceContainer : .clear
    }
}

private extension View {
    func reportCollapsedChipFrame(_ id: CollapsedTopbarChipID) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: CollapsedTopbarChipFramesKey.self,
                    value: [id: proxy.frame(in: .named(MainWindowLayout.topbarCoordinateSpace))]
                )
            }
        )
    }
}

// MARK: - Window Host Accessor

@MainActor
private final class MainWindowHostBox: ObservableObject {
    weak var window: NSWindow?
}

private struct WindowAccessorView: NSViewRepresentable {
    let onResolve: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> WindowObserverNSView {
        let view = WindowObserverNSView()
        view.onWindowChange = onResolve
        return view
    }

    func updateNSView(_ nsView: WindowObserverNSView, context: Context) {
        nsView.onWindowChange = onResolve
        onResolve(nsView.window)
    }
}

private final class WindowObserverNSView: NSView {
    var onWindowChange: (@MainActor (NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }
}

// MARK: - MainWindow Session & Revision Bridge

@MainActor
final class MainWindowSession: ObservableObject {
    let revisionBridge: LibraryRevisionBridge
    let vm: LibraryViewModel

    init(appState: AppState) {
        let bridge = LibraryRevisionBridge(appState: appState)
        self.revisionBridge = bridge
        self.vm = LibraryViewModel(
            repository: appState.repository,
            onMutation: {
                bridge.notifyLocalMutation()
            },
            onCopyText: { text in
                appState.copyQuoteToPasteboard(text)
            }
        )
    }
}

@MainActor
final class LibraryRevisionBridge {
    private weak var appState: AppState?
    private var expectedLocalRevision: Int?

    init(appState: AppState) {
        self.appState = appState
    }

    func notifyLocalMutation() {
        guard let appState else { return }
        appState.refreshLibraryState()
        expectedLocalRevision = appState.libraryRevision
    }

    func shouldReload(for newRevision: Int) -> Bool {
        if expectedLocalRevision == newRevision {
            expectedLocalRevision = nil
            return false
        }
        expectedLocalRevision = nil
        return true
    }
}
