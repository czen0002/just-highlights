import AppKit
import AppLocalization
import CaptureEngine
import CoreModel
import KeyboardShortcuts
import Storage
import SwiftUI

// MARK: - Source Click & Context Menu Resolution

internal struct SidebarSourceClickResult: Equatable, Sendable {
    let filter: HighlightFilter
    let anchorSourceID: UUID?
}

internal enum SidebarContextMenuTarget: Equatable {
    case single(SourceSummary)
    case multiple([SourceSummary])
}

internal enum SidebarSourceClickResolver {
    static func nextFilter(
        current: HighlightFilter,
        clickedSourceID: UUID,
        orderedSourceIDs: [UUID],
        modifiers: NSEvent.ModifierFlags,
        anchorSourceID: UUID?
    ) -> SidebarSourceClickResult {
        let isShift = modifiers.contains(.shift)
        let isCommand = modifiers.contains(.command)

        if isShift {
            if let anchorID = anchorSourceID,
               let anchorIndex = orderedSourceIDs.firstIndex(of: anchorID),
               let clickedIndex = orderedSourceIDs.firstIndex(of: clickedSourceID) {
                let lower = min(anchorIndex, clickedIndex)
                let upper = max(anchorIndex, clickedIndex)
                let rangeIDs = Set(orderedSourceIDs[lower...upper])
                let targetIDs = isCommand
                    ? current.sourceIDs.union(rangeIDs)
                    : rangeIDs
                return SidebarSourceClickResult(
                    filter: current.settingSources(targetIDs),
                    anchorSourceID: anchorID
                )
            }
            return SidebarSourceClickResult(
                filter: current.settingSources([clickedSourceID]),
                anchorSourceID: clickedSourceID
            )
        }

        if isCommand {
            var nextSourceIDs = current.sourceIDs
            let wasPresent = nextSourceIDs.contains(clickedSourceID)
            if wasPresent {
                nextSourceIDs.remove(clickedSourceID)
            } else {
                nextSourceIDs.insert(clickedSourceID)
            }

            let nextAnchor: UUID?
            if !wasPresent {
                nextAnchor = clickedSourceID
            } else if nextSourceIDs.isEmpty {
                nextAnchor = nil
            } else if let anchorID = anchorSourceID, nextSourceIDs.contains(anchorID) {
                nextAnchor = anchorID
            } else {
                nextAnchor = orderedSourceIDs.first(where: { nextSourceIDs.contains($0) })
                    ?? nextSourceIDs.first
            }

            return SidebarSourceClickResult(
                filter: current.settingSources(nextSourceIDs),
                anchorSourceID: nextAnchor
            )
        }

        if current.sourceIDs == [clickedSourceID] {
            return SidebarSourceClickResult(
                filter: current.clearingSources(),
                anchorSourceID: nil
            )
        }

        return SidebarSourceClickResult(
            filter: current.settingSources([clickedSourceID]),
            anchorSourceID: clickedSourceID
        )
    }

    static func contextMenuTarget(
        forClickedSource summary: SourceSummary,
        activeFilter: HighlightFilter,
        allSources: [SourceSummary]
    ) -> SidebarContextMenuTarget {
        let selectedIDs = activeFilter.selectedSourceIDs
        if selectedIDs.count > 1 && selectedIDs.contains(summary.id) {
            let selectedSummaries = allSources.filter { selectedIDs.contains($0.id) }
            if selectedSummaries.count > 1 {
                return .multiple(selectedSummaries)
            }
        }
        return .single(summary)
    }

    static func syncedAnchorSourceID(
        currentAnchor: UUID?,
        for filter: HighlightFilter,
        orderedSourceIDs: [UUID]
    ) -> UUID? {
        let selectedIDs = filter.selectedSourceIDs
        if selectedIDs.isEmpty {
            return nil
        }
        if selectedIDs.count == 1, let onlyID = selectedIDs.first {
            return onlyID
        }
        if let currentAnchor, selectedIDs.contains(currentAnchor) {
            return currentAnchor
        }
        return orderedSourceIDs.first(where: { selectedIDs.contains($0) }) ?? selectedIDs.first
    }
}

// MARK: - SidebarView

public struct SidebarView: View {
    private static let fallbackCaptureShortcut = "⌥⇧H"
    private static let shortcutDidChangeNotification = Notification.Name(
        "KeyboardShortcuts_shortcutByNameDidChange"
    )

    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.appLanguage) private var language
    @Environment(\.openSettings) private var openSettings

    @State private var isSourcesExpanded: Bool = true
    @State private var isTagsExpanded: Bool = true
    @State private var anchorSourceID: UUID?
    @State private var captureShortcutText: String = SidebarView.resolvedCaptureShortcutDisplay()
    @State private var isSettingsHovered: Bool = false

    @State private var renamingSource: SourceSummary?
    @State private var renameDraft: String = ""
    @State private var mergingSource: SourceSummary?
    @State private var mergeTargetID: UUID?
    @State private var batchMergeContext: BatchMergeContext?
    @State private var batchMergeTargetID: UUID?
    @State private var pendingDeleteSources: [SourceSummary] = []
    @State private var isConfirmingDeleteSources: Bool = false

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    @MainActor
    internal static func resolvedCaptureShortcutDisplay(
        shortcut: KeyboardShortcuts.Shortcut? = KeyboardShortcuts.getShortcut(for: .captureSilent)
    ) -> String {
        guard let shortcut else {
            return fallbackCaptureShortcut
        }
        let text = shortcut.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallbackCaptureShortcut : text
    }

    public var body: some View {
        VStack(spacing: 0) {
            topWindowChromeRow
            brandIdentityRow

            ScrollViewReader { scrollProxy in
                ScrollView {
                    scrollBodyContent
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear {
                    captureShortcutText = Self.resolvedCaptureShortcutDisplay()
                    syncAnchorWithFilter(vm.filter)
                    handlePendingSidebarScrollIfNeeded(using: scrollProxy)
                }
                .onChange(of: vm.sidebarScrollRequest) { _, _ in
                    handlePendingSidebarScrollIfNeeded(using: scrollProxy)
                }
                .onChange(of: vm.filter) { _, newFilter in
                    syncAnchorWithFilter(newFilter)
                }
                .onReceive(
                    NotificationCenter.default.publisher(for: Self.shortcutDidChangeNotification)
                ) { _ in
                    captureShortcutText = Self.resolvedCaptureShortcutDisplay()
                }
            }

            footerBar
        }
        .background(SageColors.surfaceContainerLow)
        .sheet(item: $renamingSource) { summary in
            RenameSourceSheet(
                originalTitle: summary.source.title,
                highlightCount: summary.highlightCount,
                titleDraft: $renameDraft,
                onCancel: {
                    renamingSource = nil
                },
                onConfirm: {
                    vm.renameSource(id: summary.id, newTitle: renameDraft)
                    renamingSource = nil
                }
            )
        }
        .sheet(item: $mergingSource) { summary in
            MergeSourceSheet(
                source: summary,
                candidates: vm.sources.filter { $0.id != summary.id },
                selectedTargetID: $mergeTargetID,
                onCancel: {
                    mergingSource = nil
                    mergeTargetID = nil
                },
                onConfirm: { targetID in
                    vm.mergeSources(from: summary.id, into: targetID)
                    mergingSource = nil
                    mergeTargetID = nil
                }
            )
        }
        .sheet(item: $batchMergeContext) { context in
            MergeMultipleSourcesSheet(
                sources: context.sources,
                selectedTargetID: $batchMergeTargetID,
                onCancel: {
                    batchMergeContext = nil
                    batchMergeTargetID = nil
                },
                onConfirm: { targetID in
                    vm.mergeSources(
                        from: Set(context.sources.map(\.id)),
                        into: targetID
                    )
                    batchMergeContext = nil
                    batchMergeTargetID = nil
                }
            )
        }
        .alert(
            pendingDeleteSources.count > 1
                ? L10n.Sidebar.deleteSourcesAlertTitle(language: language)
                : L10n.Sidebar.deleteSourceAlertTitle(language: language),
            isPresented: $isConfirmingDeleteSources
        ) {
            Button(L10n.App.cancel(language: language), role: .cancel) {}
            Button(L10n.App.delete(language: language), role: .destructive) {
                let ids = Set(pendingDeleteSources.map(\.id))
                vm.deleteSources(ids: ids)
            }
        } message: {
            if pendingDeleteSources.count > 1 {
                let totalHighlights = pendingDeleteSources.reduce(0) { $0 + $1.highlightCount }
                Text(
                    L10n.Sidebar.deleteMultipleSourcesMessage(
                        sourceCount: pendingDeleteSources.count,
                        highlightCount: totalHighlights,
                        language: language
                    )
                )
            } else if let summary = pendingDeleteSources.first {
                Text(
                    L10n.Sidebar.deleteSingleSourceMessage(
                        sourceTitle: summary.source.title,
                        highlightCount: summary.highlightCount,
                        language: language
                    )
                )
            }
        }
    }

    // MARK: - Top Chrome & Brand Identity

    private var topWindowChromeRow: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            Color.clear
                .frame(width: MainWindowLayout.trafficLightClearance, height: 1)

            Spacer(minLength: SageSpacing.gutterSM)

            Button {
                withAnimation(SageMotion.surfaceExit) {
                    vm.toggleSidebar()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(SageIconButtonStyle(size: 32, isCircular: true))
            .background(Circle().fill(SageColors.surfaceContainerLowest))
            .overlay(
                Circle().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
            )
            .help(Text(verbatim: L10n.Sidebar.toggleHideHelp(language: language)))
            .accessibilityLabel(Text(verbatim: L10n.Sidebar.toggleHideHelp(language: language)))
        }
        .padding(.horizontal, SageSpacing.gutterLG)
        .padding(.top, SageSpacing.gutterMD)
        .padding(.bottom, SageSpacing.gutterXS)
    }

    private var brandIdentityRow: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                .fill(SageColors.primary)
                .frame(width: 24, height: 24)
                .overlay {
                    Image(systemName: "highlighter")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SageColors.onPrimary)
                }

            Text("JustHighlights")
                .sageText(.titleLg, color: SageColors.onSurface)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, SageSpacing.gutterLG)
        .padding(.top, SageSpacing.gutterXS)
        .padding(.bottom, SageSpacing.gutterMD)
    }

    // MARK: - Sections

    internal var scrollBodyContent: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
            SageSearchField(
                placeholder: L10n.Sidebar.filterPlaceholder(language: language),
                text: $vm.sidebarSearchQuery,
                icon: "line.3.horizontal.decrease"
            )

            librarySection
            sourcesSection
            tagsSection
        }
        .padding(.horizontal, SageSpacing.gutterMD)
        .padding(.bottom, SageSpacing.gutterMD)
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            Text(L10n.Sidebar.librarySection(language: language))
                .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                .textCase(.uppercase)
                .padding(.horizontal, SageSpacing.gutterSM)

            SidebarNavRow(
                title: L10n.Sidebar.allHighlights(language: language),
                systemImage: "tray",
                count: vm.counts.all,
                isSelected: vm.filter.isAll
            ) {
                vm.filter = .all
                anchorSourceID = nil
            }

            SidebarNavRow(
                title: L10n.Sidebar.annotated(language: language),
                systemImage: "note.text",
                count: vm.counts.annotated,
                isSelected: vm.filter.annotationScope == .annotated
            ) {
                vm.filter = vm.filter.togglingAnnotated()
            }

            SidebarNavRow(
                title: L10n.Sidebar.unannotated(language: language),
                systemImage: "note",
                count: vm.counts.unannotated,
                isSelected: vm.filter.annotationScope == .unannotated
            ) {
                vm.filter = vm.filter.togglingUnannotated()
            }
        }
    }

    private var sourcesSection: some View {
        let displayedSources = vm.filteredSourcesForSidebar

        return VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            SidebarSectionDisclosureButton(
                title: L10n.Sidebar.sourcesSection(language: language),
                count: displayedSources.count,
                isExpanded: $isSourcesExpanded
            )

            if isSourcesExpanded {
                if vm.sources.isEmpty || displayedSources.isEmpty {
                    Text(L10n.Sidebar.emptySources(language: language))
                        .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                        .padding(.horizontal, SageSpacing.gutterSM)
                        .padding(.vertical, SageSpacing.gutterXS)
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(displayedSources) { summary in
                            let isSelected = vm.filter.selectedSourceIDs.contains(summary.id)
                            SidebarSourceRow(
                                summary: summary,
                                isSelected: isSelected,
                                actionsHelp: L10n.Sidebar.sourceActionsHelp(language: language),
                                onSelect: {
                                    handleSourceClick(
                                        summary.id,
                                        orderedSourceIDs: displayedSources.map(\.id)
                                    )
                                },
                                menuContent: {
                                    sourceContextMenu(for: summary)
                                }
                            )
                            .id(SidebarSelectionItem.source(summary.id))
                            .contextMenu {
                                switch SidebarSourceClickResolver.contextMenuTarget(
                                    forClickedSource: summary,
                                    activeFilter: vm.filter,
                                    allSources: vm.sources
                                ) {
                                case .single(let singleSummary):
                                    sourceContextMenu(for: singleSummary)
                                case .multiple(let selectedSummaries):
                                    multiSourceContextMenu(for: selectedSummaries)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var tagsSection: some View {
        let displayedTags = vm.filteredTagsForSidebar

        return VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
            SidebarSectionDisclosureButton(
                title: L10n.Sidebar.tagsSection(language: language),
                count: displayedTags.count,
                isExpanded: $isTagsExpanded
            )

            if isTagsExpanded {
                if vm.tags.isEmpty || displayedTags.isEmpty {
                    Text(L10n.Sidebar.emptyTags(language: language))
                        .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                        .padding(.horizontal, SageSpacing.gutterSM)
                        .padding(.vertical, SageSpacing.gutterXS)
                } else {
                    SageFlowLayout(
                        horizontalSpacing: SageSpacing.gutterXS,
                        verticalSpacing: SageSpacing.gutterXS
                    ) {
                        ForEach(displayedTags) { summary in
                            let isSelected = vm.filter.tagIDs.contains(summary.id)
                            SageTagChip(
                                name: summary.tag.name,
                                count: summary.highlightCount,
                                isSelected: isSelected,
                                onTap: {
                                    vm.filter = vm.filter.togglingTag(summary.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, SageSpacing.gutterXS)
                }
            }
        }
    }

    private var footerBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            HStack(spacing: SageSpacing.gutterSM) {
                Text(
                    L10n.Sidebar.footerCaptureShortcut(
                        captureShortcutText,
                        language: language
                    )
                )
                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                .lineLimit(1)

                Spacer(minLength: SageSpacing.gutterSM)

                Button {
                    NSApp?.activate(ignoringOtherApps: true)
                    openSettings()
                } label: {
                    HStack(spacing: SageSpacing.gutterXS) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                        Text("⌘,")
                            .sageText(.monoSm, tabularNums: true)
                    }
                    .foregroundStyle(
                        isSettingsHovered ? SageColors.onSurface : SageColors.onSurfaceVariant
                    )
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isSettingsHovered = hovering
                    }
                }
                .help(Text(verbatim: "\(L10n.MenuBar.settings(language: language)) (⌘,)"))
                .accessibilityLabel(Text(verbatim: L10n.MenuBar.settings(language: language)))
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .background(SageColors.surfaceContainerLow)
        }
    }

    // MARK: - Interaction & Scroll Sync

    private func handleSourceClick(_ sourceID: UUID, orderedSourceIDs: [UUID]) {
        let result = SidebarSourceClickResolver.nextFilter(
            current: vm.filter,
            clickedSourceID: sourceID,
            orderedSourceIDs: orderedSourceIDs,
            modifiers: NSEvent.modifierFlags,
            anchorSourceID: anchorSourceID
        )
        vm.filter = result.filter
        anchorSourceID = result.anchorSourceID
    }

    private func syncAnchorWithFilter(_ filter: HighlightFilter) {
        anchorSourceID = SidebarSourceClickResolver.syncedAnchorSourceID(
            currentAnchor: anchorSourceID,
            for: filter,
            orderedSourceIDs: vm.sources.map(\.id)
        )
    }

    private func handlePendingSidebarScrollIfNeeded(using scrollProxy: ScrollViewProxy) {
        guard let request = vm.sidebarScrollRequest else { return }
        vm.consumeSidebarScrollRequest(id: request.id)
        guard vm.sources.contains(where: { $0.id == request.sourceID }) else { return }

        if !isSourcesExpanded {
            isSourcesExpanded = true
        }
        if !vm.filteredSourcesForSidebar.contains(where: { $0.id == request.sourceID }) {
            vm.sidebarSearchQuery = ""
        }

        DispatchQueue.main.async {
            scrollProxy.scrollTo(SidebarSelectionItem.source(request.sourceID), anchor: .center)
        }
    }

    // MARK: - Context Menus

    @ViewBuilder
    private func sourceContextMenu(for summary: SourceSummary) -> some View {
        Button(L10n.Sidebar.renameSource(language: language)) {
            renameDraft = summary.source.title
            renamingSource = summary
        }

        Button(L10n.Sidebar.mergeIntoOther(language: language)) {
            mergeTargetID = vm.sources.first(where: { $0.id != summary.id })?.id
            mergingSource = summary
        }
        .disabled(vm.sources.count < 2)

        Button(L10n.Sidebar.exportMarkdown(language: language)) {
            LibraryExportPanels.exportSource(summary.source, using: vm)
        }

        Divider()

        Button(L10n.Sidebar.deleteSource(language: language), role: .destructive) {
            pendingDeleteSources = [summary]
            isConfirmingDeleteSources = true
        }
    }

    @ViewBuilder
    private func multiSourceContextMenu(for summaries: [SourceSummary]) -> some View {
        Button(L10n.Sidebar.mergeSelectedSources(language: language)) {
            batchMergeTargetID = SidebarSelectionResolver.defaultMergeTargetID(for: summaries)
            batchMergeContext = BatchMergeContext(sources: summaries)
        }

        Button(L10n.Sidebar.exportSelectedMarkdown(language: language)) {
            LibraryExportPanels.exportSources(summaries, using: vm)
        }

        Divider()

        Button(L10n.Sidebar.deleteSelectedSources(language: language), role: .destructive) {
            pendingDeleteSources = summaries
            isConfirmingDeleteSources = true
        }
    }
}

// MARK: - Sidebar Subcomponents

private struct SidebarNavRow: View {
    let title: String
    let systemImage: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

        Button(action: action) {
            HStack(spacing: SageSpacing.gutterSM) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(
                            isSelected ? SageColors.onPrimary : SageColors.onSurfaceVariant
                        )
                        .frame(width: 16)

                    Text(title)
                        .sageText(
                            .labelMd,
                            color: isSelected ? SageColors.onPrimary : SageColors.onSurface
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: SageSpacing.gutterXS)

                if isSelected {
                    Text("\(count)")
                        .sageText(
                            .monoSm,
                            color: SageColors.onPrimary.opacity(0.85),
                            tabularNums: true
                        )
                        .fixedSize()
                } else {
                    Text("\(count)")
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(SageColors.surfaceContainer))
                        .fixedSize()
                }
            }
            .padding(.horizontal, SageSpacing.gutterSM)
            .padding(.vertical, SageSpacing.gutterXS)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(backgroundColor))
            .contentShape(shape)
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
            return SageColors.primary
        }
        return isHovered ? SageColors.surfaceContainer : .clear
    }
}

private struct SidebarSectionDisclosureButton: View {
    let title: String
    let count: Int
    @Binding var isExpanded: Bool

    @State private var isHovered: Bool = false

    var body: some View {
        Button {
            withAnimation(SageMotion.stateChange) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: SageSpacing.gutterXS) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 12)

                Text(title)
                    .sageText(.labelSm)
                    .textCase(.uppercase)

                Text("\(count)")
                    .sageText(.monoSm, tabularNums: true)

                Spacer(minLength: 0)
            }
            .foregroundStyle(isHovered ? SageColors.onSurface : SageColors.onSurfaceVariant)
            .padding(.horizontal, SageSpacing.gutterSM)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }
}

private struct SidebarSourceRow<MenuContent: View>: View {
    let summary: SourceSummary
    let isSelected: Bool
    let actionsHelp: String
    let onSelect: () -> Void
    private let menuContent: () -> MenuContent

    @State private var isHovered: Bool = false

    init(
        summary: SourceSummary,
        isSelected: Bool,
        actionsHelp: String,
        onSelect: @escaping () -> Void,
        @ViewBuilder menuContent: @escaping () -> MenuContent
    ) {
        self.summary = summary
        self.isSelected = isSelected
        self.actionsHelp = actionsHelp
        self.onSelect = onSelect
        self.menuContent = menuContent
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

        HStack(spacing: SageSpacing.gutterXS) {
            Button(action: onSelect) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Image(systemName: summary.source.kind.sidebarSymbolName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(
                            isSelected ? SageColors.onPrimary : SageColors.onSurfaceVariant
                        )
                        .frame(width: 16)

                    Text(summary.source.title)
                        .sageText(
                            .bodySm,
                            color: isSelected ? SageColors.onPrimary : SageColors.onSurface
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: SageSpacing.gutterXS)

                    Text("\(summary.highlightCount)")
                        .sageText(
                            .monoSm,
                            color: isSelected
                                ? SageColors.onPrimary.opacity(0.85)
                                : SageColors.onSurfaceVariant,
                            tabularNums: true
                        )
                        .fixedSize()
                }
                .padding(.leading, SageSpacing.gutterSM)
                .padding(.vertical, SageSpacing.gutterXS)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                menuContent()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        isSelected
                            ? SageColors.onPrimary.opacity(0.9)
                            : SageColors.onSurfaceVariant
                    )
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, SageSpacing.gutterSM)
            .padding(.vertical, SageSpacing.gutterXS)
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
            .help(Text(verbatim: actionsHelp))
            .accessibilityLabel(Text(verbatim: actionsHelp))
        }
        .background(shape.fill(backgroundColor))
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }

    private var backgroundColor: Color {
        if isSelected {
            return SageColors.primary
        }
        return isHovered ? SageColors.surfaceContainer : .clear
    }
}

private struct BatchMergeContext: Identifiable {
    let id = UUID()
    let sources: [SourceSummary]
}

// MARK: - Source Management Sheets

internal struct RenameSourceSheet: View {
    let originalTitle: String
    let highlightCount: Int
    @Binding var titleDraft: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @Environment(\.appLanguage) private var language
    @FocusState private var isTitleFieldFocused: Bool

    private var canSave: Bool {
        !titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let fieldShape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
            VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                Text(L10n.Sidebar.renameSheetTitle(language: language))
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(L10n.Sidebar.renameSubtitle(highlightCount, language: language))
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                Text(L10n.Sidebar.sourceTitlePlaceholder(language: language))
                    .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                    .textCase(.uppercase)

                TextField(
                    L10n.Sidebar.sourceTitlePlaceholder(language: language),
                    text: $titleDraft
                )
                .textFieldStyle(.plain)
                .sageText(.bodyMd, color: SageColors.onSurface)
                .focused($isTitleFieldFocused)
                .onSubmit {
                    if canSave {
                        onConfirm()
                    }
                }
                .padding(.horizontal, SageSpacing.gutterMD)
                .padding(.vertical, SageSpacing.gutterSM)
                .background(
                    fieldShape.fill(
                        isTitleFieldFocused
                            ? SageColors.surfaceContainerLowest
                            : SageColors.surfaceContainerLow
                    )
                )
                .overlay(
                    fieldShape.strokeBorder(
                        isTitleFieldFocused ? SageColors.primary : SageColors.outlineVariant,
                        lineWidth: SageBorder.hairline
                    )
                )
                .animation(SageMotion.stateChange, value: isTitleFieldFocused)
            }

            VStack(spacing: SageSpacing.gutterMD) {
                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(spacing: SageSpacing.gutterSM) {
                    Spacer()

                    Button(L10n.App.cancel(language: language), action: onCancel)
                        .buttonStyle(SageSecondaryButtonStyle())
                        .keyboardShortcut(.cancelAction)

                    Button(L10n.App.save(language: language), action: onConfirm)
                        .buttonStyle(SagePrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                }
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(SageColors.surface)
        .onAppear {
            isTitleFieldFocused = true
        }
    }
}

internal struct MergeSourceSheet: View {
    let source: SourceSummary
    let candidates: [SourceSummary]
    @Binding var selectedTargetID: UUID?
    let onCancel: () -> Void
    let onConfirm: (UUID) -> Void

    @Environment(\.appLanguage) private var language

    internal var validSelectedTargetID: UUID? {
        guard let selectedTargetID, candidates.contains(where: { $0.id == selectedTargetID }) else {
            return nil
        }
        return selectedTargetID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
            VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                Text(L10n.Sidebar.mergeSingleSheetTitle(language: language))
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(
                    L10n.Sidebar.mergeSingleSubtitle(
                        sourceTitle: source.source.title,
                        highlightCount: source.highlightCount,
                        language: language
                    )
                )
                .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            }

            MergeCandidateListView(
                candidates: candidates,
                selectedTargetID: $selectedTargetID
            )

            VStack(spacing: SageSpacing.gutterMD) {
                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(spacing: SageSpacing.gutterSM) {
                    Spacer()

                    Button(L10n.App.cancel(language: language), action: onCancel)
                        .buttonStyle(SageSecondaryButtonStyle())
                        .keyboardShortcut(.cancelAction)

                    Button(L10n.App.merge(language: language)) {
                        if let targetID = validSelectedTargetID {
                            onConfirm(targetID)
                        }
                    }
                    .buttonStyle(SagePrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(validSelectedTargetID == nil)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(SageColors.surface)
    }
}

internal struct MergeMultipleSourcesSheet: View {
    let sources: [SourceSummary]
    @Binding var selectedTargetID: UUID?
    let onCancel: () -> Void
    let onConfirm: (UUID) -> Void

    @Environment(\.appLanguage) private var language

    private var validSelectedTargetID: UUID? {
        guard let selectedTargetID, sources.contains(where: { $0.id == selectedTargetID }) else {
            return nil
        }
        return selectedTargetID
    }

    private var subtitleText: String {
        guard let targetID = validSelectedTargetID else {
            return L10n.Sidebar.mergeMultipleSubtitleUnselected(language: language)
        }
        let movingSources = sources.filter { $0.id != targetID }
        let movingHighlightCount = movingSources.reduce(0) { $0 + $1.highlightCount }
        return L10n.Sidebar.mergeMultipleSubtitleSelected(
            movingSourceCount: movingSources.count,
            movingHighlightCount: movingHighlightCount,
            language: language
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
            VStack(alignment: .leading, spacing: SageSpacing.gutterXS) {
                Text(L10n.Sidebar.mergeMultipleSheetTitle(language: language))
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(subtitleText)
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            MergeCandidateListView(
                candidates: sources,
                selectedTargetID: $selectedTargetID
            )

            VStack(spacing: SageSpacing.gutterMD) {
                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(spacing: SageSpacing.gutterSM) {
                    Spacer()

                    Button(L10n.App.cancel(language: language), action: onCancel)
                        .buttonStyle(SageSecondaryButtonStyle())
                        .keyboardShortcut(.cancelAction)

                    Button(L10n.App.merge(language: language)) {
                        if let targetID = validSelectedTargetID {
                            onConfirm(targetID)
                        }
                    }
                    .buttonStyle(SagePrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(validSelectedTargetID == nil)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(SageColors.surface)
    }
}

private struct MergeCandidateListView: View {
    let candidates: [SourceSummary]
    @Binding var selectedTargetID: UUID?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                    if index > 0 {
                        Rectangle()
                            .fill(SageColors.outlineVariant)
                            .frame(height: SageBorder.hairline)
                    }

                    MergeCandidateRow(
                        candidate: candidate,
                        isSelected: selectedTargetID == candidate.id
                    ) {
                        selectedTargetID = candidate.id
                    }
                }
            }
        }
        .frame(maxHeight: 220)
        .fixedSize(horizontal: false, vertical: candidates.count <= 5)
        .background(shape.fill(SageColors.surfaceContainerLowest))
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
        )
    }
}

private struct MergeCandidateRow: View {
    let candidate: SourceSummary
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.appLanguage) private var language
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: SageSpacing.gutterMD) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(
                            isSelected ? SageColors.primary : SageColors.onSurfaceVariant
                        )

                    Image(systemName: candidate.source.kind.sidebarSymbolName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SageColors.onSurfaceVariant)
                        .frame(width: 16)

                    Text(candidate.source.title)
                        .sageText(.bodyMd, color: SageColors.onSurface)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: SageSpacing.gutterSM)

                Text(
                    L10n.Sidebar.candidateHighlightCount(
                        candidate.highlightCount,
                        language: language
                    )
                )
                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                .fixedSize()
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(backgroundColor)
            .contentShape(Rectangle())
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
        return isHovered ? SageColors.surfaceContainerLow.opacity(0.6) : SageColors.surfaceContainerLowest
    }
}
