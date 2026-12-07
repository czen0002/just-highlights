import CoreModel
import Storage
import SwiftUI

public struct SidebarView: View {
    @ObservedObject private var vm: LibraryViewModel

    @State private var renamingSource: SourceSummary?
    @State private var renameDraft: String = ""
    @State private var mergingSource: SourceSummary?
    @State private var mergeTargetID: UUID?
    @State private var deletingSource: SourceSummary?

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    private var selectionBinding: Binding<HighlightFilter?> {
        Binding(
            get: { vm.filter },
            set: { newValue in
                if let newValue {
                    vm.filter = newValue
                }
            }
        )
    }

    public var body: some View {
        List(selection: selectionBinding) {
            Section {
                sidebarRow(
                    title: "全部高亮",
                    systemImage: "tray.full",
                    count: vm.counts.all
                )
                .tag(HighlightFilter.all)

                sidebarRow(
                    title: "无批注",
                    systemImage: "note.text",
                    count: vm.counts.unannotated
                )
                .tag(HighlightFilter.unannotated)
            }

            Section("SOURCES") {
                if vm.sources.isEmpty {
                    Text("暂无来源")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(vm.sources) { summary in
                        sidebarRow(
                            title: summary.source.title,
                            systemImage: summary.source.kind.sidebarSymbolName,
                            count: summary.highlightCount
                        )
                        .tag(HighlightFilter.source(summary.id))
                        .contextMenu {
                            sourceContextMenu(for: summary)
                        }
                    }
                }
            }

            Section("TAGS") {
                if vm.tags.isEmpty {
                    Text("暂无标签")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(vm.tags) { summary in
                        HStack(spacing: 6) {
                            Text("#\(summary.tag.name)")
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            countBadge(summary.highlightCount)
                        }
                        .tag(HighlightFilter.tag(summary.id))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .sheet(item: $renamingSource) { summary in
            RenameSourceSheet(
                originalTitle: summary.source.title,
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
        .alert(
            "删除来源",
            isPresented: Binding(
                get: { deletingSource != nil },
                set: { presented in
                    if !presented {
                        deletingSource = nil
                    }
                }
            ),
            presenting: deletingSource
        ) { summary in
            Button("取消", role: .cancel) {
                deletingSource = nil
            }
            Button("删除", role: .destructive) {
                vm.deleteSource(id: summary.id)
                deletingSource = nil
            }
        } message: { summary in
            Text("确定要删除「\(summary.source.title)」及其包含的 \(summary.highlightCount) 条高亮吗？此操作无法撤销。")
        }
    }

    // MARK: - Rows & Menus

    private func sidebarRow(title: String, systemImage: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Label {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            countBadge(count)
        }
    }

    private func countBadge(_ count: Int) -> some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.primary.opacity(0.07), in: Capsule())
    }

    @ViewBuilder
    private func sourceContextMenu(for summary: SourceSummary) -> some View {
        Button("重命名来源") {
            renameDraft = summary.source.title
            renamingSource = summary
        }

        Button("合并到其他来源…") {
            mergeTargetID = vm.sources.first(where: { $0.id != summary.id })?.id
            mergingSource = summary
        }
        .disabled(vm.sources.count < 2)

        Button("导出为 Markdown") {
            LibraryExportPanels.exportSource(summary.source, using: vm)
        }

        Divider()

        Button("删除来源", role: .destructive) {
            deletingSource = summary
        }
    }
}

// MARK: - Source Management Sheets

private struct RenameSourceSheet: View {
    let originalTitle: String
    @Binding var titleDraft: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var canSave: Bool {
        !titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("重命名来源")
                .font(.headline)

            TextField("来源标题", text: $titleDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if canSave {
                        onConfirm()
                    }
                }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存", action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct MergeSourceSheet: View {
    let source: SourceSummary
    let candidates: [SourceSummary]
    @Binding var selectedTargetID: UUID?
    let onCancel: () -> Void
    let onConfirm: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("合并到其他来源")
                    .font(.headline)
                Text("将「\(source.source.title)」中的 \(source.highlightCount) 条高亮迁移到目标来源，并删除原来源。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            List(candidates, selection: $selectedTargetID) { candidate in
                HStack(spacing: 8) {
                    Image(systemName: candidate.source.kind.sidebarSymbolName)
                        .foregroundStyle(.secondary)
                    Text(candidate.source.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text("\(candidate.highlightCount) 条")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(candidate.id)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(height: 200)

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("合并") {
                    if let targetID = selectedTargetID {
                        onConfirm(targetID)
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedTargetID == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
