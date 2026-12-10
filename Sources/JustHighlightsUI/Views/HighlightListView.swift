import CoreModel
import Storage
import SwiftUI

public struct HighlightListView: View {
    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.undoManager) private var undoManager

    @State private var pendingDeleteIDs: Set<UUID> = []
    @State private var isConfirmingDelete: Bool = false

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    public var body: some View {
        Group {
            if vm.highlights.isEmpty {
                emptyStateView
            } else {
                List(vm.highlights, selection: $vm.selectedHighlightIDs) { detail in
                    HighlightListCardView(
                        detail: detail,
                        showSourceSubtitle: !vm.isSingleSourceFilter,
                        isSelected: vm.selectedHighlightIDs.contains(detail.id)
                    )
                    .tag(detail.id)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 14))
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .contextMenu(forSelectionType: UUID.self) { selectedIDs in
                    Button("合并所选高亮") {
                        vm.selectedHighlightIDs = selectedIDs
                        vm.mergeSelected(undoManager: undoManager)
                    }
                    .disabled(!vm.canMerge(ids: selectedIDs))

                    if selectedIDs.count == 1, let id = selectedIDs.first {
                        Divider()

                        Button("Copy Text") {
                            _ = vm.copyHighlightText(id: id)
                        }

                        Button("删除高亮", role: .destructive) {
                            pendingDeleteIDs = [id]
                            isConfirmingDelete = true
                        }
                    } else if selectedIDs.count > 1 {
                        Divider()

                        Button("删除所选高亮", role: .destructive) {
                            pendingDeleteIDs = selectedIDs
                            isConfirmingDelete = true
                        }
                    }
                }
            }
        }
        .alert(
            pendingDeleteIDs.count > 1 ? "删除所选高亮" : "删除高亮",
            isPresented: $isConfirmingDelete
        ) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                let ids = pendingDeleteIDs
                vm.deleteHighlights(ids: ids)
            }
        } message: {
            if pendingDeleteIDs.count > 1 {
                Text("确定要删除所选的 \(pendingDeleteIDs.count) 条高亮吗？此操作无法撤销。")
            } else {
                Text("确定要删除这条高亮吗？此操作无法撤销。")
            }
        }
    }

    private var emptyStateView: some View {
        let hasQuery = !vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 12) {
            Image(systemName: hasQuery ? "magnifyingglass" : "highlighter")
                .font(.system(size: 32))
                .foregroundStyle(hasQuery ? Color.secondary : Color.justHighlightsAmber)

            Text(hasQuery ? "未找到匹配的高亮" : "暂无高亮")
                .font(.headline)

            Text(
                hasQuery
                    ? "尝试更换搜索关键词，或切换到其他筛选视图。"
                    : "在其他应用中选中文本后，按 ⌥⇧H 静默保存，或按 ⌥⇧N 捕获并添加批注。"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 320)

            if hasQuery {
                Button("清除搜索") {
                    vm.searchQuery = ""
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

private struct HighlightListCardView: View {
    let detail: HighlightDetail
    let showSourceSubtitle: Bool
    let isSelected: Bool

    private var trimmedNote: String {
        detail.highlight.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.justHighlightsAmber)
                .frame(width: 3.5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 7) {
                Text(detail.highlight.quote)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if !trimmedNote.isEmpty {
                    Text(trimmedNote)
                        .font(.system(size: 12))
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                if !detail.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(detail.tags) { tag in
                                Text("#\(tag.name)")
                                    .font(.system(size: 11, weight: .medium))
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
                    if showSourceSubtitle {
                        Image(systemName: detail.source.kind.sidebarSymbolName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)

                        Text(detail.source.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 8)

                    Text(Self.formatTimestamp(detail.highlight.createdAt))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isSelected
                        ? Color.justHighlightsAmber.opacity(0.11)
                        : Color(nsColor: .controlBackgroundColor)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.justHighlightsAmber.opacity(0.75)
                        : Color.primary.opacity(0.08),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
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
