import AppLocalization
import CoreModel
import Storage
import SwiftUI

public struct BoardGridView: View {
    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.undoManager) private var undoManager
    @Environment(\.appLanguage) private var language

    @State private var targetedHighlightID: UUID?
    @State private var editingHighlight: HighlightDetail?
    @State private var deletingHighlightID: UUID?

    private let columns = [
        GridItem(.adaptive(minimum: 280, maximum: 420), spacing: SageSpacing.gutterLG)
    ]

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            boardSubheader

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            Group {
                if vm.highlights.isEmpty {
                    emptyStateView
                } else {
                    boardGridScrollView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SageColors.surface)
        .sheet(item: $editingHighlight) { detail in
            QuickEditHighlightSheet(
                detail: detail,
                availableTags: vm.tags.map(\.tag)
            ) { quote, note, tagNames in
                vm.updateHighlight(
                    id: detail.id,
                    quote: quote,
                    note: note,
                    tagNames: tagNames
                )
            }
        }
        .alert(
            L10n.HighlightList.deleteHighlight(language: language),
            isPresented: Binding(
                get: { deletingHighlightID != nil },
                set: { presented in
                    if !presented {
                        deletingHighlightID = nil
                    }
                }
            ),
            presenting: deletingHighlightID
        ) { highlightID in
            Button(L10n.App.cancel(language: language), role: .cancel) {
                deletingHighlightID = nil
            }
            Button(L10n.App.delete(language: language), role: .destructive) {
                deletingHighlightID = nil
                vm.deleteHighlight(id: highlightID)
            }
        } message: { _ in
            Text(L10n.HighlightList.deleteSingleMessage(language: language))
        }
    }

    private var boardSubheader: some View {
        HStack(spacing: SageSpacing.gutterMD) {
            HStack(alignment: .firstTextBaseline, spacing: SageSpacing.gutterSM) {
                Text(L10n.Board.title(language: language))
                    .sageText(.titleLg, color: SageColors.onSurface)
                    .lineLimit(1)
                    .fixedSize()

                Text(L10n.Board.cardCount(vm.highlights.count, language: language))
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                    .lineLimit(1)
                    .fixedSize()
            }

            Spacer(minLength: SageSpacing.gutterSM)

            HStack(spacing: SageSpacing.gutterMD) {
                Text(L10n.Board.dragHintShort(language: language))
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)

                SageShortcutBadge(L10n.Board.undoBadge(language: language))
                    .fixedSize()
            }
        }
        .padding(.horizontal, SageSpacing.pageMargin)
        .padding(.vertical, SageSpacing.gutterMD)
        .background(SageColors.surface)
    }

    private var boardGridScrollView: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: SageSpacing.gutterLG) {
                ForEach(vm.highlights) { detail in
                    BoardCardView(
                        detail: detail,
                        isDropTargeted: targetedHighlightID == detail.id
                    )
                    .onTapGesture(count: 2) {
                        editingHighlight = detail
                    }
                    .contextMenu {
                        Button(L10n.Board.quickEdit(language: language)) {
                            editingHighlight = detail
                        }

                        Button(L10n.HighlightList.copyText(language: language)) {
                            _ = vm.copyHighlightText(id: detail.id)
                        }

                        Divider()

                        Button(L10n.HighlightList.deleteHighlight(language: language), role: .destructive) {
                            deletingHighlightID = detail.id
                        }
                    }
                    .draggable(detail.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        handleDrop(items: items, onto: detail.id)
                    } isTargeted: { isTargeted in
                        if isTargeted {
                            targetedHighlightID = detail.id
                        } else if targetedHighlightID == detail.id {
                            targetedHighlightID = nil
                        }
                    }
                }
            }
            .padding(SageSpacing.pageMargin)
        }
    }

    private func handleDrop(items: [String], onto targetID: UUID) -> Bool {
        targetedHighlightID = nil
        guard let raw = items.first,
              let droppedID = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              droppedID != targetID
        else {
            return false
        }

        vm.mergeDrag(targetID: targetID, droppedID: droppedID, undoManager: undoManager)
        return vm.bannerNotice == nil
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
            description = L10n.Board.emptySearchDescription(language: language)
        case .emptyFiltered:
            iconName = "line.3.horizontal.decrease.circle"
            iconColor = SageColors.onSurfaceVariant
            title = L10n.HighlightList.emptyFilteredTitle(language: language)
            description = L10n.HighlightList.emptyFilteredDescription(language: language)
        case .emptyLibrary:
            iconName = "square.grid.2x2"
            iconColor = SageColors.primary
            title = L10n.Board.emptyTitle(language: language)
            description = L10n.HighlightList.emptyDescription(language: language)
        }

        return VStack(spacing: SageSpacing.gutterMD) {
            Circle()
                .fill(SageColors.surfaceContainerLow)
                .overlay(
                    Circle().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
                )
                .frame(width: 48, height: 48)
                .overlay {
                    Image(systemName: iconName)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(iconColor)
                }

            VStack(spacing: SageSpacing.gutterXS) {
                Text(title)
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(description)
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            HStack(spacing: SageSpacing.gutterSM) {
                switch emptyState {
                case .emptySearch(let hasActiveFilters):
                    Button(L10n.HighlightList.clearSearchButton(language: language)) {
                        vm.searchQuery = ""
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))

                    if hasActiveFilters {
                        Button(L10n.HighlightList.clearFiltersButton(language: language)) {
                            vm.filter = .all
                        }
                        .buttonStyle(SageSecondaryButtonStyle(compact: true))
                    }
                case .emptyFiltered:
                    Button(L10n.HighlightList.clearFiltersButton(language: language)) {
                        vm.filter = .all
                    }
                    .buttonStyle(SageSecondaryButtonStyle(compact: true))
                case .emptyLibrary:
                    EmptyView()
                }

                Button(L10n.Board.returnToListButton(language: language)) {
                    vm.toggleBoardMode()
                }
                .buttonStyle(SagePrimaryButtonStyle(compact: true))
            }
            .padding(.top, SageSpacing.gutterXS)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(SageSpacing.section)
    }
}

internal struct BoardCardView: View {
    let detail: HighlightDetail
    let isDropTargeted: Bool

    @Environment(\.appLanguage) private var language
    @State private var isHovered: Bool = false

    private var trimmedNote: String {
        detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var borderColor: Color {
        if isDropTargeted || isHovered {
            return SageColors.primary
        }
        return SageColors.outlineVariant
    }

    private var borderStyle: StrokeStyle {
        StrokeStyle(
            lineWidth: isDropTargeted ? SageBorder.dropTarget : SageBorder.hairline,
            dash: isDropTargeted ? [6, 4] : []
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        VStack(alignment: .leading, spacing: SageSpacing.gutterMD) {
            HStack(spacing: SageSpacing.gutterSM) {
                HStack(spacing: SageSpacing.gutterXS) {
                    Image(systemName: detail.source.kind.sidebarSymbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isDropTargeted ? SageColors.primary : SageColors.onSurfaceVariant)
                        .fixedSize()

                    Text(detail.source.title)
                        .sageText(
                            .labelMd,
                            color: isDropTargeted ? SageColors.primary : SageColors.onSurfaceVariant
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isDropTargeted {
                    HStack(spacing: SageSpacing.gutterXS) {
                        Image(systemName: "arrow.triangle.merge")
                            .font(.system(size: 10, weight: .semibold))

                        Text(L10n.Board.dropToMergeBadge(language: language))
                            .sageText(.labelSm, color: SageColors.onPrimary)
                            .lineLimit(1)
                    }
                    .foregroundStyle(SageColors.onPrimary)
                    .padding(.horizontal, SageSpacing.gutterSM)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(SageColors.primary))
                    .fixedSize()
                } else {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SageColors.onSurfaceVariant.opacity(0.7))
                        .fixedSize()
                }
            }
            .frame(height: 24)

            Text(detail.highlight.quote)
                .sageText(.quoteMd, color: SageColors.onSurface)
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if !trimmedNote.isEmpty {
                Text(trimmedNote)
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant, italic: true)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(alignment: .center, spacing: SageSpacing.gutterSM) {
                    if !detail.tags.isEmpty {
                        SageFlowLayout(
                            horizontalSpacing: SageSpacing.gutterXS,
                            verticalSpacing: SageSpacing.gutterXS
                        ) {
                            ForEach(detail.tags) { tag in
                                SageTagChip(name: tag.name)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }

                    Text(Self.formatTimestamp(detail.highlight.createdAt))
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(SageSpacing.gutterLG)
        .frame(maxWidth: .infinity, minHeight: 168, maxHeight: .infinity, alignment: .topLeading)
        .background(shape.fill(SageColors.surfaceContainerLowest))
        .overlay(shape.strokeBorder(borderColor, style: borderStyle))
        .contentShape(shape)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
        .animation(SageMotion.stateChange, value: isDropTargeted)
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
