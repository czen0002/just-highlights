import AppKit
import AppLocalization
import CoreModel
import Storage
import SwiftUI

public struct HighlightInspectorView: View {
    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.undoManager) private var undoManager
    @Environment(\.appLanguage) private var language

    @State private var editingHighlightID: UUID?
    @State private var quoteDraft: String = ""
    @State private var noteDraft: String = ""
    @State private var tagNamesDraft: [String] = []
    @State private var newTagInput: String = ""

    @State private var editingSourceID: UUID?
    @State private var sourceTitleDraft: String = ""
    @State private var sourceURLDraft: String = ""
    @State private var sourceFilePathDraft: String = ""

    @State private var highlightSaveTask: Task<Void, Never>?
    @State private var sourceSaveTask: Task<Void, Never>?
    @State private var copiedFeedback: Bool = false
    @State private var isConfirmingDelete: Bool = false
    @State private var pendingBatchDeleteIDs: Set<UUID>?

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    public var body: some View {
        Group {
            if let detail = vm.primarySelectedHighlight {
                detailInspector(detail)
            } else if vm.selectedHighlightIDs.count > 1 {
                multiSelectionInspector
            } else {
                emptySelectionInspector
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refreshLocalFileStatusIfApplicable(for: vm.primarySelectedHighlight?.source)
            loadDrafts(from: vm.primarySelectedHighlight)
        }
        .onChange(of: vm.primarySelectedHighlight) { oldValue, newValue in
            handleSelectionChange(from: oldValue, to: newValue)
        }
        .onChange(of: vm.primarySelectedHighlight?.source.id) { _, _ in
            refreshLocalFileStatusIfApplicable(for: vm.primarySelectedHighlight?.source)
        }
        .onChange(of: vm.primarySelectedHighlight?.source.filePath) { _, _ in
            guard sourceSaveTask == nil else { return }
            refreshLocalFileStatusIfApplicable(for: vm.primarySelectedHighlight?.source)
        }
        .onDisappear {
            flushPendingEdits()
        }
        .onReceive(NotificationCenter.default.publisher(for: .justHighlightsFlushPendingEdits)) { _ in
            _ = flushPendingEdits()
        }
        .alert(
            L10n.HighlightList.deleteSelectedHighlights(language: language),
            isPresented: Binding(
                get: { pendingBatchDeleteIDs != nil },
                set: { presented in
                    if !presented {
                        pendingBatchDeleteIDs = nil
                    }
                }
            ),
            presenting: pendingBatchDeleteIDs
        ) { ids in
            Button(L10n.App.cancel(language: language), role: .cancel) {
                pendingBatchDeleteIDs = nil
            }
            Button(L10n.App.delete(language: language), role: .destructive) {
                pendingBatchDeleteIDs = nil
                vm.deleteHighlights(ids: ids)
            }
        } message: { ids in
            Text(L10n.HighlightList.deleteMultipleMessage(ids.count, language: language))
        }
    }

    // MARK: - Empty & Multi-Selection States

    private var emptySelectionInspector: some View {
        VStack(spacing: 10) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(L10n.Inspector.emptyTitle(language: language))
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(L10n.Inspector.emptyDescription(language: language))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 220)
        }
        .padding(24)
    }

    private var multiSelectionInspector: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 28))
                .foregroundStyle(Color.justHighlightsAmber)

            Text(L10n.Inspector.multiSelectedCount(vm.selectedHighlightIDs.count, language: language))
                .font(.headline)

            if vm.canMergeSelected {
                Text(L10n.Inspector.multiMergeDescription(language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 230)

                Button(L10n.HighlightList.mergeSelected(language: language)) {
                    vm.mergeSelected(undoManager: undoManager)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text(L10n.Notice.differentSourcesMergeRejected(language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 230)
            }

            Button(L10n.HighlightList.deleteSelectedHighlights(language: language), role: .destructive) {
                let snapshot = vm.selectedHighlightIDs
                guard snapshot.count > 1 else { return }
                pendingBatchDeleteIDs = snapshot
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
    }

    // MARK: - Detail Inspector

    private func detailInspector(_ detail: HighlightDetail) -> some View {
        VStack(spacing: 0) {
            actionToolbar(for: detail)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    quoteSection(for: detail)
                    noteSection(for: detail)
                    tagsSection(for: detail)
                    sourceMetadataCard(for: detail)
                }
                .padding(16)
            }
        }
        .alert(L10n.HighlightList.deleteHighlight(language: language), isPresented: $isConfirmingDelete) {
            Button(L10n.App.cancel(language: language), role: .cancel) {}
            Button(L10n.App.delete(language: language), role: .destructive) {
                cancelPendingTasks()
                editingHighlightID = nil
                editingSourceID = nil
                vm.deleteHighlight(id: detail.id)
            }
        } message: {
            Text(L10n.HighlightList.deleteSingleMessage(language: language))
        }
    }

    private func actionToolbar(for detail: HighlightDetail) -> some View {
        HStack(spacing: 8) {
            Button {
                flushPendingEdits()
                _ = vm.copyHighlightText(id: detail.id)
                copiedFeedback = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    copiedFeedback = false
                }
            } label: {
                Label(
                    copiedFeedback
                        ? L10n.Inspector.copied(language: language)
                        : L10n.Inspector.copyText(language: language),
                    systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                )
                .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                _ = Self.performGoToSource(
                    highlightID: detail.id,
                    flushPendingEdits: { flushPendingEdits() },
                    focusHighlight: { vm.focusHighlight(id: $0) }
                )
            } label: {
                Label(L10n.Inspector.goToSource(language: language), systemImage: "arrow.right.circle")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(L10n.Inspector.goToSourceHelp(language: language))
            .disabled(!vm.canGoToSource(sourceID: detail.source.id))

            Spacer()

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(L10n.Inspector.deleteHelp(language: language))
            .accessibilityLabel(L10n.Inspector.deleteAccessibilityLabel(language: language))
        }
        .padding(.horizontal, 14)
        .frame(height: MainWindowLayout.paneHeaderHeight)
    }

    private func quoteSection(for detail: HighlightDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Inspector.quoteTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.justHighlightsAmber)
                    .frame(width: 3)
                    .padding(.vertical, 6)
                    .padding(.leading, 6)

                TextEditor(text: $quoteDraft)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 88, maxHeight: 190)
                    .padding(6)
                    .onChange(of: quoteDraft) { _, _ in
                        scheduleHighlightSaveIfNeeded(for: detail)
                    }
            }
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    private func noteSection(for detail: HighlightDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Inspector.noteTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $noteDraft)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 74, maxHeight: 160)
                    .padding(6)
                    .onChange(of: noteDraft) { _, _ in
                        scheduleHighlightSaveIfNeeded(for: detail)
                    }

                if noteDraft.isEmpty {
                    Text(L10n.Inspector.notePlaceholder(language: language))
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .allowsHitTesting(false)
                }
            }
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    private func tagsSection(for detail: HighlightDetail) -> some View {
        let selectedNormalized = Set(tagNamesDraft.compactMap { Tag.normalize($0)?.normalized })
        let suggestions = vm.tags.filter { !selectedNormalized.contains($0.tag.normalizedName) }

        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Inspector.tagsTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            if !tagNamesDraft.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tagNamesDraft, id: \.self) { tagName in
                            HStack(spacing: 4) {
                                Text("#\(tagName)")
                                    .font(.system(size: 11, weight: .medium))
                                Button {
                                    removeTag(tagName, for: detail)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundStyle(Color.justHighlightsAmber)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Color.justHighlightsAmber.opacity(0.14),
                                in: Capsule()
                            )
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                TextField(L10n.Inspector.addTagPlaceholder(language: language), text: $newTagInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit {
                        commitTagInput(for: detail)
                    }
                    .onChange(of: newTagInput) { _, newValue in
                        if newValue.contains(",") || newValue.contains("，") {
                            commitTagInput(for: detail)
                        }
                    }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(suggestions.prefix(8)) { summary in
                            Button {
                                addTag(summary.tag.name, for: detail)
                            } label: {
                                Text("+#\(summary.tag.name)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func sourceMetadataCard(for detail: HighlightDetail) -> some View {
        let source = detail.source
        return VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Inspector.sourceInfoTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: source.kind.sidebarSymbolName)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(source.displayAppName)
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(Self.formatDate(detail.highlight.createdAt))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Inspector.sourceTitleFieldLabel(language: language))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    TextField(L10n.Inspector.sourceTitlePlaceholder(language: language), text: $sourceTitleDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit {
                            flushSourceSave(for: source.id)
                        }
                        .onChange(of: sourceTitleDraft) { _, _ in
                            scheduleSourceSaveIfNeeded(for: source)
                        }
                }

                let effectiveURL = editingSourceID == source.id ? sourceURLDraft : (source.url ?? "")
                let effectiveFilePath = editingSourceID == source.id ? sourceFilePathDraft : (source.filePath ?? "")

                if source.kind == .web || !effectiveURL.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Inspector.urlLabel(language: language))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let url = resolvedWebURL(from: effectiveURL) {
                                Button(L10n.Inspector.openLink(language: language)) {
                                    NSWorkspace.shared.open(url)
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                            }
                        }

                        TextField(L10n.Inspector.urlPlaceholder(language: language), text: $sourceURLDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .onSubmit {
                                flushSourceSave(for: source.id)
                            }
                            .onChange(of: sourceURLDraft) { _, _ in
                                scheduleSourceSaveIfNeeded(for: source)
                            }
                    }
                }

                if source.kind == .pdf || !effectiveFilePath.isEmpty {
                    let fileStatus = vm.localFileStatus(for: source.id)
                    let hasPath = !effectiveFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(L10n.Inspector.localFileLabel(language: language))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)

                            if case .missing = fileStatus {
                                Label(
                                    L10n.Inspector.fileMissingBadge(language: language),
                                    systemImage: "exclamationmark.triangle.fill"
                                )
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.justHighlightsAmber)
                            }

                            Spacer()

                            if case .missing(let lastKnownPath) = fileStatus {
                                Button(L10n.Inspector.relocateFile(language: language)) {
                                    guard flushPendingEdits() else { return }
                                    if let chosenURL = LibraryFilePanels.choosePDFFile(initialPath: lastKnownPath) {
                                        vm.relocateSourceFile(id: source.id, to: chosenURL)
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                            } else if !hasPath && source.kind == .pdf {
                                Button(L10n.Inspector.linkFile(language: language)) {
                                    guard flushPendingEdits() else { return }
                                    if let chosenURL = LibraryFilePanels.choosePDFFile(initialPath: nil) {
                                        vm.relocateSourceFile(id: source.id, to: chosenURL)
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                            } else if hasPath {
                                Button(L10n.Inspector.openFile(language: language)) {
                                    guard flushPendingEdits() else { return }
                                    let latestSource = vm.primarySelectedHighlight?.source ?? source
                                    guard !(latestSource.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                                        return
                                    }
                                    vm.openLocalFile(for: latestSource.id)
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                            }
                        }

                        TextField(L10n.Inspector.localFilePathPlaceholder(language: language), text: $sourceFilePathDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .onSubmit {
                                flushSourceSave(for: source.id)
                            }
                            .onChange(of: sourceFilePathDraft) { _, _ in
                                scheduleSourceSaveIfNeeded(for: source)
                            }

                        if case .missing = fileStatus {
                            Text(L10n.Inspector.fileMissingDescription(language: language))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(12)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    // MARK: - Tag Helpers

    private func commitTagInput(for detail: HighlightDetail) {
        let separators = CharacterSet(charactersIn: ",，\n")
        let parts = newTagInput.components(separatedBy: separators)
        var changed = false
        for part in parts {
            if appendNormalizedTag(part) {
                changed = true
            }
        }
        newTagInput = ""
        if changed {
            highlightSaveTask?.cancel()
            highlightSaveTask = nil
            let effectiveQuote = quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? detail.highlight.quote
                : quoteDraft
            vm.updateHighlight(
                id: detail.id,
                quote: effectiveQuote,
                note: noteDraft,
                tagNames: tagNamesDraft
            )
        }
    }

    private func addTag(_ raw: String, for detail: HighlightDetail) {
        guard appendNormalizedTag(raw) else { return }
        highlightSaveTask?.cancel()
        highlightSaveTask = nil
        let effectiveQuote = quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? detail.highlight.quote
            : quoteDraft
        vm.updateHighlight(
            id: detail.id,
            quote: effectiveQuote,
            note: noteDraft,
            tagNames: tagNamesDraft
        )
    }

    private func removeTag(_ name: String, for detail: HighlightDetail) {
        guard let target = Tag.normalize(name)?.normalized else { return }
        tagNamesDraft.removeAll { Tag.normalize($0)?.normalized == target }
        highlightSaveTask?.cancel()
        highlightSaveTask = nil
        let effectiveQuote = quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? detail.highlight.quote
            : quoteDraft
        vm.updateHighlight(
            id: detail.id,
            quote: effectiveQuote,
            note: noteDraft,
            tagNames: tagNamesDraft
        )
    }

    private func appendNormalizedTag(_ raw: String) -> Bool {
        guard let normalized = Tag.normalize(raw) else { return false }
        let exists = tagNamesDraft.contains {
            Tag.normalize($0)?.normalized == normalized.normalized
        }
        guard !exists else { return false }
        tagNamesDraft.append(normalized.name)
        return true
    }

    // MARK: - Draft Synchronization & Persistence

    private func handleSelectionChange(from oldValue: HighlightDetail?, to newValue: HighlightDetail?) {
        if oldValue?.id != newValue?.id {
            flushPendingEdits()
            loadDrafts(from: vm.primarySelectedHighlight ?? newValue)
            copiedFeedback = false
            return
        }

        // Same highlight remained selected; sync external changes when no local edit is pending.
        if let newValue {
            if highlightSaveTask == nil {
                if quoteDraft != newValue.highlight.quote {
                    quoteDraft = newValue.highlight.quote
                }
                if noteDraft != newValue.highlight.note {
                    noteDraft = newValue.highlight.note
                }
                let updatedTags = newValue.tags.map(\.name)
                if tagNamesDraft != updatedTags {
                    tagNamesDraft = updatedTags
                }
            }
            if sourceSaveTask == nil {
                if sourceTitleDraft != newValue.source.title {
                    sourceTitleDraft = newValue.source.title
                }
                let modelURL = newValue.source.url ?? ""
                if sourceURLDraft != modelURL {
                    sourceURLDraft = modelURL
                }
                let modelPath = newValue.source.filePath ?? ""
                if sourceFilePathDraft != modelPath {
                    sourceFilePathDraft = modelPath
                }
            }
        }
    }

    private func loadDrafts(from detail: HighlightDetail?) {
        cancelPendingTasks()
        editingHighlightID = detail?.id
        quoteDraft = detail?.highlight.quote ?? ""
        noteDraft = detail?.highlight.note ?? ""
        tagNamesDraft = detail?.tags.map(\.name) ?? []
        newTagInput = ""

        editingSourceID = detail?.source.id
        sourceTitleDraft = detail?.source.title ?? ""
        sourceURLDraft = detail?.source.url ?? ""
        sourceFilePathDraft = detail?.source.filePath ?? ""
    }

    private func scheduleHighlightSaveIfNeeded(for detail: HighlightDetail) {
        guard editingHighlightID == detail.id else { return }
        let isUnchanged = quoteDraft == detail.highlight.quote
            && noteDraft == detail.highlight.note
            && tagNamesDraft == detail.tags.map(\.name)
        if isUnchanged {
            highlightSaveTask?.cancel()
            highlightSaveTask = nil
            return
        }
        guard !quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            highlightSaveTask?.cancel()
            highlightSaveTask = nil
            return
        }

        let targetID = detail.id
        highlightSaveTask?.cancel()
        highlightSaveTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            guard !Task.isCancelled, editingHighlightID == targetID else { return }
            highlightSaveTask = nil
            guard !quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            vm.updateHighlight(
                id: targetID,
                quote: quoteDraft,
                note: noteDraft,
                tagNames: tagNamesDraft,
                ignoreNotFound: true
            )
        }
    }

    private func scheduleSourceSaveIfNeeded(for source: Source) {
        guard editingSourceID == source.id else { return }
        let modelURL = source.url ?? ""
        let modelPath = source.filePath ?? ""
        let isUnchanged = sourceTitleDraft == source.title
            && sourceURLDraft == modelURL
            && sourceFilePathDraft == modelPath
        if isUnchanged {
            sourceSaveTask?.cancel()
            sourceSaveTask = nil
            return
        }
        guard !sourceTitleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            sourceSaveTask?.cancel()
            sourceSaveTask = nil
            return
        }

        let targetSourceID = source.id
        sourceSaveTask?.cancel()
        sourceSaveTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(400))
            } catch {
                return
            }
            guard !Task.isCancelled, editingSourceID == targetSourceID else { return }
            sourceSaveTask = nil
            flushSourceSave(for: targetSourceID)
        }
    }

    @discardableResult
    private func flushSourceSave(for sourceID: UUID) -> Bool {
        sourceSaveTask?.cancel()
        sourceSaveTask = nil
        let trimmedTitle = sourceTitleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return false }
        let succeeded = vm.updateSourceMetadata(
            id: sourceID,
            title: trimmedTitle,
            url: sourceURLDraft,
            filePath: sourceFilePathDraft,
            ignoreNotFound: true
        )
        if !succeeded {
            revertSourceDrafts(for: sourceID)
        }
        return succeeded
    }

    @discardableResult
    private func flushPendingEdits() -> Bool {
        if let task = highlightSaveTask, let highlightID = editingHighlightID {
            task.cancel()
            highlightSaveTask = nil
            if !quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                vm.updateHighlight(
                    id: highlightID,
                    quote: quoteDraft,
                    note: noteDraft,
                    tagNames: tagNamesDraft,
                    ignoreNotFound: true
                )
            }
        }
        guard let sourceID = editingSourceID else {
            return true
        }

        let hasPendingTask = sourceSaveTask != nil
        let hasDirtySourceDrafts: Bool
        if let persistedSource = vm.primarySelectedHighlight?.source, persistedSource.id == sourceID {
            hasDirtySourceDrafts = sourceTitleDraft != persistedSource.title
                || sourceURLDraft != (persistedSource.url ?? "")
                || sourceFilePathDraft != (persistedSource.filePath ?? "")
        } else {
            hasDirtySourceDrafts = false
        }

        guard hasPendingTask || hasDirtySourceDrafts else {
            return true
        }

        sourceSaveTask?.cancel()
        sourceSaveTask = nil
        let trimmedTitle = sourceTitleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return true
        }

        let succeeded = vm.updateSourceMetadata(
            id: sourceID,
            title: trimmedTitle,
            url: sourceURLDraft,
            filePath: sourceFilePathDraft,
            ignoreNotFound: true
        )
        if !succeeded {
            revertSourceDrafts(for: sourceID)
        }
        return succeeded
    }

    private func revertSourceDrafts(for sourceID: UUID) {
        guard editingSourceID == sourceID,
              let persistedSource = vm.primarySelectedHighlight?.source,
              persistedSource.id == sourceID else {
            return
        }
        sourceTitleDraft = persistedSource.title
        sourceURLDraft = persistedSource.url ?? ""
        sourceFilePathDraft = persistedSource.filePath ?? ""
    }

    private func cancelPendingTasks() {
        highlightSaveTask?.cancel()
        highlightSaveTask = nil
        sourceSaveTask?.cancel()
        sourceSaveTask = nil
    }

    // MARK: - Local File & URL Helpers

    internal static func performGoToSource(
        highlightID: UUID,
        flushPendingEdits: () -> Bool,
        focusHighlight: (UUID) -> Bool
    ) -> Bool {
        guard flushPendingEdits() else { return false }
        return focusHighlight(highlightID)
    }

    private func refreshLocalFileStatusIfApplicable(for source: Source?) {
        guard let source else { return }
        let hasFilePath = !(source.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard source.kind == .pdf || hasFilePath else { return }
        vm.refreshLocalFileStatus(for: source.id)
    }

    private func resolvedWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return nil
        }
        return url
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static func formatDate(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }
}
