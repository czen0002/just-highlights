import AppKit
import AppLocalization
import CaptureEngine
import CoreModel
import KeyboardShortcuts
import Storage
import SwiftUI

internal enum LibraryEmptyStateKind: Equatable, Sendable {
    case emptyLibrary
    case emptyFiltered
    case emptySearch(hasActiveFilters: Bool)

    static func resolve(searchQuery: String, filter: HighlightFilter) -> LibraryEmptyStateKind {
        let hasQuery = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasQuery {
            return .emptySearch(hasActiveFilters: filter.hasActiveFilters)
        }
        return filter.hasActiveFilters ? .emptyFiltered : .emptyLibrary
    }
}

enum WorkspacePaneHeaderID: Hashable, Sendable {
    case highlightListSubheader
    case highlightListDivider
    case inspectorToolbar
    case inspectorDivider
}

struct WorkspacePaneHeaderFramesKey: PreferenceKey {
    static let defaultValue: [WorkspacePaneHeaderID: CGRect] = [:]

    static func reduce(
        value: inout [WorkspacePaneHeaderID: CGRect],
        nextValue: () -> [WorkspacePaneHeaderID: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func reportWorkspacePaneHeaderFrame(_ id: WorkspacePaneHeaderID) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: WorkspacePaneHeaderFramesKey.self,
                    value: [id: proxy.frame(in: .global)]
                )
            }
        )
    }
}

public struct HighlightListView: View {
    private static let fallbackQuickSaveShortcut = "⌥⇧H"
    private static let fallbackCaptureWithNoteShortcut = "⌥⇧N"
    private static let shortcutDidChangeNotification = Notification.Name(
        "KeyboardShortcuts_shortcutByNameDidChange"
    )

    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.undoManager) private var undoManager
    @Environment(\.appLanguage) private var language

    @State private var pendingDeleteIDs: Set<UUID> = []
    @State private var isConfirmingDelete: Bool = false
    @State private var quickSaveShortcutText: String = HighlightListView.resolvedShortcutDisplay(
        shortcut: KeyboardShortcuts.getShortcut(for: .captureSilent),
        fallback: HighlightListView.fallbackQuickSaveShortcut
    )
    @State private var captureWithNoteShortcutText: String = HighlightListView.resolvedShortcutDisplay(
        shortcut: KeyboardShortcuts.getShortcut(for: .captureWithNote),
        fallback: HighlightListView.fallbackCaptureWithNoteShortcut
    )

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    @MainActor
    internal static func resolvedShortcutDisplay(
        shortcut: KeyboardShortcuts.Shortcut?,
        fallback: String
    ) -> String {
        guard let shortcut else {
            return fallback
        }
        let text = shortcut.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallback : text
    }

    public var body: some View {
        VStack(spacing: 0) {
            streamSubheader
                .reportWorkspacePaneHeaderFrame(.highlightListSubheader)

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)
                .reportWorkspacePaneHeaderFrame(.highlightListDivider)

            Group {
                if vm.highlights.isEmpty {
                    emptyStateView
                } else {
                    streamListView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SageColors.surfaceContainerLow)
        .onAppear {
            refreshShortcutLabels()
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.shortcutDidChangeNotification)) { _ in
            refreshShortcutLabels()
        }
        .alert(
            pendingDeleteIDs.count > 1
                ? L10n.HighlightList.deleteSelectedHighlights(language: language)
                : L10n.HighlightList.deleteHighlight(language: language),
            isPresented: $isConfirmingDelete
        ) {
            Button(L10n.App.cancel(language: language), role: .cancel) {}
            Button(L10n.App.delete(language: language), role: .destructive) {
                let ids = pendingDeleteIDs
                vm.deleteHighlights(ids: ids)
            }
        } message: {
            if pendingDeleteIDs.count > 1 {
                Text(L10n.HighlightList.deleteMultipleMessage(pendingDeleteIDs.count, language: language))
            } else {
                Text(L10n.HighlightList.deleteSingleMessage(language: language))
            }
        }
    }

    private var streamSubheader: some View {
        HStack(spacing: SageSpacing.gutterSM) {
            HStack(alignment: .firstTextBaseline, spacing: SageSpacing.gutterSM) {
                Text(vm.headerTitle(language: language))
                    .sageText(.titleLg, color: SageColors.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(L10n.MainWindow.highlightCount(vm.highlights.count, language: language))
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                    .lineLimit(1)
                    .fixedSize()
            }

            Spacer(minLength: SageSpacing.gutterSM)

            Text(L10n.Sidebar.shortcutHint(language: language))
                .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .frame(height: MainWindowLayout.paneHeaderHeight)
        .background(SageColors.surfaceContainerLow)
    }

    private var streamListView: some View {
        ScrollViewReader { scrollProxy in
            List(vm.highlights, selection: $vm.selectedHighlightIDs) { detail in
                HighlightListCardView(
                    detail: detail,
                    isSelected: vm.selectedHighlightIDs.contains(detail.id)
                )
                .id(detail.id)
                .tag(detail.id)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, 10, for: .scrollContent)
            .background(HighlightListRowHeightRefresher(rowIDs: vm.highlights.map(\.id)))
            .onAppear {
                handlePendingScrollIfNeeded(using: scrollProxy)
            }
            .onChange(of: vm.scrollRequest) { _, _ in
                handlePendingScrollIfNeeded(using: scrollProxy)
            }
            .contextMenu(forSelectionType: UUID.self) { selectedIDs in
                Button(L10n.HighlightList.mergeSelected(language: language)) {
                    vm.selectedHighlightIDs = selectedIDs
                    vm.mergeSelected(undoManager: undoManager)
                }
                .disabled(!vm.canMerge(ids: selectedIDs))

                if selectedIDs.count == 1, let id = selectedIDs.first {
                    Divider()

                    Button(L10n.HighlightList.copyText(language: language)) {
                        _ = vm.copyHighlightText(id: id)
                    }

                    Button(L10n.HighlightList.deleteHighlight(language: language), role: .destructive) {
                        pendingDeleteIDs = [id]
                        isConfirmingDelete = true
                    }
                } else if selectedIDs.count > 1 {
                    Divider()

                    Button(L10n.HighlightList.deleteSelectedHighlights(language: language), role: .destructive) {
                        pendingDeleteIDs = selectedIDs
                        isConfirmingDelete = true
                    }
                }
            }
        }
    }

    private func refreshShortcutLabels() {
        quickSaveShortcutText = Self.resolvedShortcutDisplay(
            shortcut: KeyboardShortcuts.getShortcut(for: .captureSilent),
            fallback: Self.fallbackQuickSaveShortcut
        )
        captureWithNoteShortcutText = Self.resolvedShortcutDisplay(
            shortcut: KeyboardShortcuts.getShortcut(for: .captureWithNote),
            fallback: Self.fallbackCaptureWithNoteShortcut
        )
    }

    private func handlePendingScrollIfNeeded(using scrollProxy: ScrollViewProxy) {
        guard let request = vm.scrollRequest else { return }
        vm.consumeScrollRequest(id: request.id)
        guard vm.highlights.contains(where: { $0.id == request.highlightID }) else { return }
        DispatchQueue.main.async {
            scrollProxy.scrollTo(request.highlightID, anchor: .center)
        }
    }

    private var emptyStateView: some View {
        let emptyState = LibraryEmptyStateKind.resolve(
            searchQuery: vm.searchQuery,
            filter: vm.filter
        )

        let iconName: String
        let iconColor: Color
        let title: String
        let description: String

        switch emptyState {
        case .emptySearch:
            iconName = "magnifyingglass"
            iconColor = SageColors.onSurfaceVariant
            title = L10n.HighlightList.emptySearchTitle(language: language)
            description = L10n.HighlightList.emptySearchDescription(language: language)
        case .emptyFiltered:
            iconName = "line.3.horizontal.decrease.circle"
            iconColor = SageColors.onSurfaceVariant
            title = L10n.HighlightList.emptyFilteredTitle(language: language)
            description = L10n.HighlightList.emptyFilteredDescription(language: language)
        case .emptyLibrary:
            iconName = "highlighter"
            iconColor = SageColors.primary
            title = L10n.HighlightList.emptyTitle(language: language)
            description = L10n.HighlightList.emptyDescription(language: language)
        }

        return VStack(spacing: SageSpacing.gutterMD) {
            Circle()
                .fill(SageColors.surfaceContainerLowest)
                .overlay(
                    Circle().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
                )
                .frame(width: 48, height: 48)
                .overlay {
                    Image(systemName: iconName)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(iconColor)
                }

            VStack(spacing: SageSpacing.gutterXS) {
                Text(title)
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(description)
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }

            switch emptyState {
            case .emptySearch(let hasActiveFilters):
                HStack(spacing: SageSpacing.gutterSM) {
                    Button {
                        vm.searchQuery = ""
                    } label: {
                        Label(
                            L10n.HighlightList.clearSearchButton(language: language),
                            systemImage: "xmark"
                        )
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))

                    if hasActiveFilters {
                        Button {
                            vm.filter = .all
                        } label: {
                            Label(
                                L10n.HighlightList.clearFiltersButton(language: language),
                                systemImage: "line.3.horizontal.decrease.circle"
                            )
                        }
                        .buttonStyle(SageSecondaryButtonStyle(compact: true))
                    }
                }
            case .emptyFiltered:
                Button {
                    vm.filter = .all
                } label: {
                    Label(
                        L10n.HighlightList.clearFiltersButton(language: language),
                        systemImage: "xmark"
                    )
                }
                .buttonStyle(SageSecondaryButtonStyle(compact: true))
            case .emptyLibrary:
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SageSpacing.gutterSM) {
                        emptyShortcutPill(
                            shortcut: quickSaveShortcutText,
                            label: L10n.Settings.quickSaveLabel(language: language)
                        )
                        emptyShortcutPill(
                            shortcut: captureWithNoteShortcutText,
                            label: L10n.Settings.captureWithNoteLabel(language: language)
                        )
                    }

                    VStack(spacing: SageSpacing.gutterSM) {
                        emptyShortcutPill(
                            shortcut: quickSaveShortcutText,
                            label: L10n.Settings.quickSaveLabel(language: language)
                        )
                        emptyShortcutPill(
                            shortcut: captureWithNoteShortcutText,
                            label: L10n.Settings.captureWithNoteLabel(language: language)
                        )
                    }
                }
                .padding(.top, SageSpacing.gutterXS)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(SageSpacing.section)
    }

    private func emptyShortcutPill(shortcut: String, label: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
        return Text("\(shortcut) \(label)")
            .sageText(.monoSm, color: SageColors.onSurface, tabularNums: true)
            .lineLimit(1)
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterXS)
            .background(shape.fill(SageColors.surfaceContainerLowest))
            .overlay(shape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
    }
}

internal struct HighlightListCardView: View {
    let detail: HighlightDetail
    let isSelected: Bool

    @State private var isHovered: Bool = false

    private var trimmedNote: String {
        detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    internal static func resolvedBorderColor(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected || isHovered {
            return SageColors.primary
        }
        return SageColors.outlineVariant
    }

    internal static func resolvedBorderWidth(isSelected: Bool) -> CGFloat {
        isSelected ? SageBorder.selectedCard : SageBorder.hairline
    }

    internal static func resolvedSourceAccentColor(isSelected: Bool) -> Color {
        isSelected ? SageColors.primary : SageColors.onSurfaceVariant
    }

    internal static func resolvedCardBackgroundColor(isSelected: Bool) -> Color {
        _ = isSelected
        return SageColors.surfaceContainerLowest
    }

    private var borderColor: Color {
        Self.resolvedBorderColor(isSelected: isSelected, isHovered: isHovered)
    }

    private var borderWidth: CGFloat {
        Self.resolvedBorderWidth(isSelected: isSelected)
    }

    private var sourceAccentColor: Color {
        Self.resolvedSourceAccentColor(isSelected: isSelected)
    }

    private var cardBackgroundColor: Color {
        Self.resolvedCardBackgroundColor(isSelected: isSelected)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            HStack(spacing: SageSpacing.gutterSM) {
                HStack(spacing: SageSpacing.gutterXS) {
                    Image(systemName: detail.source.kind.sidebarSymbolName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(sourceAccentColor)
                        .fixedSize()

                    Text(detail.source.title)
                        .sageText(
                            .labelMd,
                            color: sourceAccentColor
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: SageSpacing.gutterSM)

                Text(Self.formatTimestamp(detail.highlight.createdAt))
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                    .lineLimit(1)
                    .fixedSize()
            }

            Text(detail.highlight.quote)
                .sageText(.quoteMd, color: SageColors.onSurface)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if !trimmedNote.isEmpty {
                Text(trimmedNote)
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant, italic: true)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
            }

            if !detail.tags.isEmpty {
                SageFlowLayout(
                    horizontalSpacing: SageSpacing.gutterXS,
                    verticalSpacing: SageSpacing.gutterXS
                ) {
                    ForEach(detail.tags) { tag in
                        SageTagChip(name: tag.name)
                    }
                }
                .padding(.top, SageSpacing.gutterXS)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SageSpacing.gutterLG)
        .background(shape.fill(cardBackgroundColor))
        .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
        .animation(SageMotion.stateChange, value: isSelected)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static func formatTimestamp(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }
}

/// Configures the middle `List`'s backing `NSTableView` (disabling system selection highlight chrome
/// and invalidating AppKit's automatic row-height cache for newly inserted rows) without replacing
/// SwiftUI's native `List` selection, focus, or context menu behavior.
private struct HighlightListRowHeightRefresher: NSViewRepresentable {
    let rowIDs: [UUID]

    final class AnchorView: NSView {
        var onWindowAttached: ((NSView) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            onWindowAttached?(self)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        view.isHidden = true
        let coordinator = context.coordinator
        view.onWindowAttached = { [weak coordinator] anchorView in
            coordinator?.configureSelectionStyle(anchorView: anchorView, scheduleFollowUp: true)
        }
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.update(rowIDs: rowIDs, anchorView: nsView)
    }

    @MainActor
    final class Coordinator {
        private var lastRowIDs: [UUID] = []
        private var pendingInsertedIDs: Set<UUID> = []
        private var isRefreshScheduled = false
        private var isSelectionStylePassScheduled = false

        func update(rowIDs: [UUID], anchorView: NSView) {
            let rowsChanged = rowIDs != lastRowIDs
            configureSelectionStyle(anchorView: anchorView, scheduleFollowUp: rowsChanged)
            if rowsChanged {
                recordRowIDs(rowIDs, anchorView: anchorView)
            }
        }

        func configureSelectionStyle(anchorView: NSView, scheduleFollowUp: Bool) {
            let applied = applySelectionStyleIfAvailable(anchorView: anchorView)
            guard (scheduleFollowUp || !applied), !isSelectionStylePassScheduled else {
                return
            }
            isSelectionStylePassScheduled = true

            DispatchQueue.main.async { [weak self, weak anchorView] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSelectionStylePassScheduled = false
                    guard let anchorView else { return }
                    _ = self.applySelectionStyleIfAvailable(anchorView: anchorView)
                }
            }
        }

        @discardableResult
        private func applySelectionStyleIfAvailable(anchorView: NSView) -> Bool {
            guard anchorView.window != nil,
                  let tableView = HighlightListRowHeightHelper.locateEnclosingTableView(from: anchorView) else {
                return false
            }

            applySelectionStyle(to: tableView)
            return true
        }

        private func applySelectionStyle(to tableView: NSTableView) {
            if tableView.selectionHighlightStyle != .none {
                tableView.selectionHighlightStyle = .none
            }

            tableView.enumerateAvailableRowViews { rowView, _ in
                if rowView.selectionHighlightStyle != .none {
                    rowView.selectionHighlightStyle = .none
                }
            }
        }

        private func recordRowIDs(_ rowIDs: [UUID], anchorView: NSView) {
            let insertedIDs = HighlightListRowHeightHelper.insertedRowIDs(
                previous: lastRowIDs,
                current: rowIDs
            )
            lastRowIDs = rowIDs

            guard !insertedIDs.isEmpty else { return }
            pendingInsertedIDs.formUnion(insertedIDs)

            guard !isRefreshScheduled else { return }
            isRefreshScheduled = true

            DispatchQueue.main.async { [weak self, weak anchorView] in
                MainActor.assumeIsolated {
                    self?.flushPendingRefresh(anchorView: anchorView)
                }
            }
        }

        private func flushPendingRefresh(anchorView: NSView?) {
            isRefreshScheduled = false
            let pendingIDs = pendingInsertedIDs
            pendingInsertedIDs.removeAll()

            guard let anchorView,
                  anchorView.window != nil,
                  let tableView = HighlightListRowHeightHelper.locateEnclosingTableView(from: anchorView) else {
                return
            }

            let indexes = HighlightListRowHeightHelper.resolvedRowIndexes(
                for: pendingIDs,
                in: lastRowIDs,
                rowCount: tableView.numberOfRows
            )
            if !indexes.isEmpty {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    context.allowsImplicitAnimation = false
                    tableView.noteHeightOfRows(withIndexesChanged: indexes)
                }
            }

            applySelectionStyle(to: tableView)
        }
    }
}

enum HighlightListRowHeightHelper {
    static func insertedRowIDs(previous: [UUID], current: [UUID]) -> Set<UUID> {
        guard !previous.isEmpty else { return [] }
        return Set(current).subtracting(previous)
    }

    static func resolvedRowIndexes(
        for pendingIDs: Set<UUID>,
        in currentRowIDs: [UUID],
        rowCount: Int
    ) -> IndexSet {
        guard !pendingIDs.isEmpty, rowCount > 0 else { return IndexSet() }
        var indexes = IndexSet()
        let upperBound = min(currentRowIDs.count, rowCount)
        for index in 0..<upperBound where pendingIDs.contains(currentRowIDs[index]) {
            indexes.insert(index)
        }
        return indexes
    }

    @MainActor
    static func locateEnclosingTableView(from anchorView: NSView) -> NSTableView? {
        var current = anchorView.superview
        while let container = current {
            if container is NSSplitView {
                return nil
            }
            let tables = descendantTableViews(in: container)
            if tables.count == 1 {
                return tables[0]
            }
            if tables.count > 1 {
                return nil
            }
            current = container.superview
        }
        return nil
    }

    @MainActor
    private static func descendantTableViews(in root: NSView) -> [NSTableView] {
        var result: [NSTableView] = []
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if view is NSSplitView {
                continue
            }
            if let tableView = view as? NSTableView {
                result.append(tableView)
                continue
            }
            stack.append(contentsOf: view.subviews)
        }
        return result
    }
}
