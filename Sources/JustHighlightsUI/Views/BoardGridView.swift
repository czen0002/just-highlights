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
        GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16)
    ]

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    public var body: some View {
        Group {
            if vm.highlights.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.Board.dragHint(language: language))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)

                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(vm.highlights) { detail in
                                BoardCardView(
                                    detail: detail,
                                    showSourceBadge: !vm.isSingleSourceFilter,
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
                    }
                    .padding(16)
                }
            }
        }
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
        let hasQuery = !vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 12) {
            Image(systemName: hasQuery ? "magnifyingglass" : "square.grid.2x2")
                .font(.system(size: 32))
                .foregroundStyle(hasQuery ? Color.secondary : Color.justHighlightsAmber)

            Text(
                hasQuery
                    ? L10n.HighlightList.emptySearchTitle(language: language)
                    : L10n.Board.emptyTitle(language: language)
            )
            .font(.headline)

            Text(
                hasQuery
                    ? L10n.Board.emptySearchDescription(language: language)
                    : L10n.HighlightList.emptyDescription(language: language)
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 340)

            HStack(spacing: 10) {
                if hasQuery {
                    Button(L10n.HighlightList.clearSearchButton(language: language)) {
                        vm.searchQuery = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button(L10n.Board.returnToListButton(language: language)) {
                    vm.toggleBoardMode()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

private struct BoardCardView: View {
    let detail: HighlightDetail
    let showSourceBadge: Bool
    let isDropTargeted: Bool
    @Environment(\.appLanguage) private var language

    private var trimmedNote: String {
        detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.justHighlightsAmber)
                .frame(width: 3.5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 8) {
                Text(detail.highlight.quote)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)

                if !trimmedNote.isEmpty {
                    Text(trimmedNote)
                        .font(.system(size: 11.5))
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)

                if !detail.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(detail.tags) { tag in
                                Text("#\(tag.name)")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Color.justHighlightsAmber)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        Color.justHighlightsAmber.opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    if showSourceBadge {
                        HStack(spacing: 4) {
                            Image(systemName: detail.source.kind.sidebarSymbolName)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)

                            Text(detail.source.title)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 6)

                    Text(Self.formatTimestamp(detail.highlight.createdAt))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 148, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isDropTargeted
                        ? Color.justHighlightsAmber.opacity(0.10)
                        : Color(nsColor: .controlBackgroundColor)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isDropTargeted
                        ? Color.justHighlightsAmber
                        : Color.primary.opacity(0.08),
                    lineWidth: isDropTargeted ? 2 : 1
                )
        )
        .overlay(alignment: .topTrailing) {
            if isDropTargeted {
                Label(L10n.Board.dropToMergeBadge(language: language), systemImage: "arrow.triangle.merge")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.justHighlightsAmber, in: Capsule())
                    .shadow(color: .black.opacity(0.16), radius: 4, y: 1)
                    .padding(8)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.14), value: isDropTargeted)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
