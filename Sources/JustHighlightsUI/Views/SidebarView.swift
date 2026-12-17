import AppLocalization
import CoreModel
import Storage
import SwiftUI

public struct SidebarView: View {
    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.appLanguage) private var language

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

    private var selectionBinding: Binding<Set<SidebarSelectionItem>> {
        Binding(
            get: { SidebarSelectionResolver.items(for: vm.filter) },
            set: { newValue in
                let previous = SidebarSelectionResolver.items(for: vm.filter)
                vm.filter = SidebarSelectionResolver.resolve(previous: previous, next: newValue)
            }
        )
    }

    public var body: some View {
        ScrollViewReader { scrollProxy in
            List(selection: selectionBinding) {
                Section {
                    sidebarRow(
                        title: L10n.Sidebar.allHighlights(language: language),
                        systemImage: "tray.full",
                        count: vm.counts.all
                    )
                    .tag(SidebarSelectionItem.all)

                    sidebarRow(
                        title: L10n.Sidebar.unannotated(language: language),
                        systemImage: "note.text",
                        count: vm.counts.unannotated
                    )
                    .tag(SidebarSelectionItem.unannotated)
                }

                Section(L10n.Sidebar.sourcesSection(language: language)) {
                    if vm.sources.isEmpty {
                        Text(L10n.Sidebar.emptySources(language: language))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(vm.sources) { summary in
                            sidebarRow(
                                title: summary.source.title,
                                systemImage: summary.source.kind.sidebarSymbolName,
                                count: summary.highlightCount
                            )
                            .id(SidebarSelectionItem.source(summary.id))
                            .tag(SidebarSelectionItem.source(summary.id))
                        }
                    }
                }

                Section(L10n.Sidebar.tagsSection(language: language)) {
                    if vm.tags.isEmpty {
                        Text(L10n.Sidebar.emptyTags(language: language))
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
                            .tag(SidebarSelectionItem.tag(summary.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .onAppear {
                handlePendingSidebarScrollIfNeeded(using: scrollProxy)
            }
            .onChange(of: vm.sidebarScrollRequest) { _, _ in
                handlePendingSidebarScrollIfNeeded(using: scrollProxy)
            }
            .contextMenu(forSelectionType: SidebarSelectionItem.self) { items in
                let sourceIDs = SidebarSelectionResolver.contextMenuSourceIDs(for: items)
                let summaries = vm.sources.filter { sourceIDs.contains($0.id) }
                if summaries.count == 1, let summary = summaries.first {
                    sourceContextMenu(for: summary)
                } else if summaries.count > 1 {
                    multiSourceContextMenu(for: summaries)
                }
            }
        }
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

    // MARK: - Scroll Sync

    private func handlePendingSidebarScrollIfNeeded(using scrollProxy: ScrollViewProxy) {
        guard let request = vm.sidebarScrollRequest else { return }
        vm.consumeSidebarScrollRequest(id: request.id)
        guard vm.sources.contains(where: { $0.id == request.sourceID }) else { return }
        DispatchQueue.main.async {
            scrollProxy.scrollTo(SidebarSelectionItem.source(request.sourceID), anchor: .center)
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

private struct BatchMergeContext: Identifiable {
    let id = UUID()
    let sources: [SourceSummary]
}

// MARK: - Source Management Sheets

private struct RenameSourceSheet: View {
    let originalTitle: String
    @Binding var titleDraft: String
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @Environment(\.appLanguage) private var language

    private var canSave: Bool {
        !titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.Sidebar.renameSheetTitle(language: language))
                .font(.headline)

            TextField(L10n.Sidebar.sourceTitlePlaceholder(language: language), text: $titleDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if canSave {
                        onConfirm()
                    }
                }

            HStack {
                Spacer()
                Button(L10n.App.cancel(language: language), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.App.save(language: language), action: onConfirm)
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
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Sidebar.mergeSingleSheetTitle(language: language))
                    .font(.headline)
                Text(
                    L10n.Sidebar.mergeSingleSubtitle(
                        sourceTitle: source.source.title,
                        highlightCount: source.highlightCount,
                        language: language
                    )
                )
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
                    Text(L10n.Sidebar.candidateHighlightCount(candidate.highlightCount, language: language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(candidate.id)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(height: 200)

            HStack {
                Spacer()
                Button(L10n.App.cancel(language: language), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.App.merge(language: language)) {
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

private struct MergeMultipleSourcesSheet: View {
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Sidebar.mergeMultipleSheetTitle(language: language))
                    .font(.headline)
                Text(subtitleText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            List(sources, selection: $selectedTargetID) { candidate in
                HStack(spacing: 8) {
                    Image(systemName: candidate.source.kind.sidebarSymbolName)
                        .foregroundStyle(.secondary)
                    Text(candidate.source.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text(L10n.Sidebar.candidateHighlightCount(candidate.highlightCount, language: language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(candidate.id)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(height: 200)

            HStack {
                Spacer()
                Button(L10n.App.cancel(language: language), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.App.merge(language: language)) {
                    if let targetID = validSelectedTargetID {
                        onConfirm(targetID)
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(validSelectedTargetID == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
