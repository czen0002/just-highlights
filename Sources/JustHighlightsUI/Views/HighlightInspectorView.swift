import AppKit
import AppLocalization
import CoreModel
import Storage
import SwiftUI

internal struct InspectorVerticalSectionLayout: Equatable, Sendable {
    let totalSectionsHeight: CGFloat
    let quoteHeight: CGFloat
    let noteHeight: CGFloat
    let tagsHeight: CGFloat
    let isCompactWholePageScroll: Bool
}

internal enum InspectorVerticalLayoutMetrics {
    static let baseSectionsTotalHeight: CGFloat = 400
    static let quoteWeight: CGFloat = 5
    static let noteWeight: CGFloat = 3
    static let tagsWeight: CGFloat = 2
    static let totalWeight: CGFloat = quoteWeight + noteWeight + tagsWeight // 10

    static let verticalPadding: CGFloat = SageSpacing.section // 32
    static let sectionSpacing: CGFloat = SageSpacing.section // 32
    static let scrollVerticalChrome: CGFloat = verticalPadding * 2 + sectionSpacing * 3 // 160
}

internal enum InspectorLayoutRegionID: Hashable, Sendable {
    case quoteSection
    case noteSection
    case tagsSection
    case sourceMetadataCard
}

internal struct InspectorLayoutRegionFramesKey: PreferenceKey {
    static let defaultValue: [InspectorLayoutRegionID: CGRect] = [:]

    static func reduce(
        value: inout [InspectorLayoutRegionID: CGRect],
        nextValue: () -> [InspectorLayoutRegionID: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct InspectorBodyViewportHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

private struct InspectorSourceCardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

private extension View {
    func reportInspectorLayoutRegionFrame(_ id: InspectorLayoutRegionID) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: InspectorLayoutRegionFramesKey.self,
                    value: [id: proxy.frame(in: .global)]
                )
            }
        )
    }
}

public struct HighlightInspectorView: View {
    private enum FocusField: Hashable {
        case quote
        case note
        case newTag
        case sourceTitle
        case sourceURL
        case sourceFilePath
    }

    @ObservedObject private var vm: LibraryViewModel
    @Environment(\.undoManager) private var undoManager
    @Environment(\.appLanguage) private var language

    @FocusState private var focusedField: FocusField?

    @State private var editingHighlightID: UUID?
    @State private var quoteDraft: String = ""
    @State private var noteDraft: String = ""
    @State private var tagNamesDraft: [String] = []
    @State private var newTagInput: String = ""
    @State private var isAddingTag: Bool = false

    @State private var editingSourceID: UUID?
    @State private var sourceTitleDraft: String = ""
    @State private var sourceURLDraft: String = ""
    @State private var sourceFilePathDraft: String = ""

    @State private var highlightSaveTask: Task<Void, Never>?
    @State private var sourceSaveTask: Task<Void, Never>?
    @State private var copiedFeedbackTask: Task<Void, Never>?
    @State private var copiedFeedback: Bool = false
    @State private var isConfirmingDelete: Bool = false
    @State private var pendingBatchDeleteIDs: Set<UUID>?
    @State private var measuredViewportHeight: CGFloat = 0
    @State private var measuredSourceCardHeight: CGFloat = 0

    public init(vm: LibraryViewModel) {
        self.vm = vm
    }

    internal static func resolvedVerticalSectionLayout(
        availableViewportHeight: CGFloat,
        sourceCardHeight: CGFloat
    ) -> InspectorVerticalSectionLayout {
        let sanitizedViewportHeight = (availableViewportHeight.isFinite && availableViewportHeight > 0)
            ? availableViewportHeight
            : 0
        let sanitizedSourceCardHeight = (sourceCardHeight.isFinite && sourceCardHeight > 0)
            ? sourceCardHeight
            : 0

        let availableSectionsHeight = max(
            0,
            sanitizedViewportHeight - InspectorVerticalLayoutMetrics.scrollVerticalChrome - sanitizedSourceCardHeight
        )
        let isCompactWholePageScroll = availableSectionsHeight < InspectorVerticalLayoutMetrics.baseSectionsTotalHeight
        let effectiveTotal = max(InspectorVerticalLayoutMetrics.baseSectionsTotalHeight, availableSectionsHeight)
        let quoteHeight = effectiveTotal * (InspectorVerticalLayoutMetrics.quoteWeight / InspectorVerticalLayoutMetrics.totalWeight)
        let noteHeight = effectiveTotal * (InspectorVerticalLayoutMetrics.noteWeight / InspectorVerticalLayoutMetrics.totalWeight)
        let tagsHeight = effectiveTotal - quoteHeight - noteHeight

        return InspectorVerticalSectionLayout(
            totalSectionsHeight: effectiveTotal,
            quoteHeight: quoteHeight,
            noteHeight: noteHeight,
            tagsHeight: tagsHeight,
            isCompactWholePageScroll: isCompactWholePageScroll
        )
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
        .background(SageColors.surface)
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
        .onChange(of: focusedField) { oldFocus, newFocus in
            if oldFocus == .newTag && newFocus != .newTag {
                if let detail = vm.primarySelectedHighlight,
                   Self.canMutateTags(editingHighlightID: editingHighlightID, targetHighlightID: detail.id),
                   !newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    commitTagInput(for: detail)
                } else {
                    newTagInput = ""
                }
                isAddingTag = false
            }
        }
        .onDisappear {
            flushPendingEdits()
            copiedFeedbackTask?.cancel()
            copiedFeedbackTask = nil
            copiedFeedback = false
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
        VStack(spacing: SageSpacing.gutterMD) {
            Circle()
                .fill(SageColors.surfaceContainerLow)
                .overlay(
                    Circle().strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
                )
                .frame(width: 48, height: 48)
                .overlay {
                    Image(systemName: "text.quote")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(SageColors.onSurfaceVariant)
                }

            VStack(spacing: SageSpacing.gutterXS) {
                Text(L10n.Inspector.emptyTitle(language: language))
                    .sageText(.titleMd, color: SageColors.onSurface)

                Text(L10n.Inspector.emptyDescription(language: language))
                    .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(SageSpacing.section)
    }

    private var multiSelectionInspector: some View {
        let cardShape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)

        return VStack {
            VStack(alignment: .leading, spacing: SageSpacing.gutterLG) {
                HStack(spacing: SageSpacing.gutterSM) {
                    Image(systemName: "checklist")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(SageColors.primary)

                    Text(L10n.Inspector.multiSelectedCount(vm.selectedHighlightIDs.count, language: language))
                        .sageText(.titleMd, color: SageColors.onSurface)

                    Spacer(minLength: SageSpacing.gutterSM)

                    Text("\(vm.selectedHighlightIDs.count)")
                        .sageText(.monoSm, color: SageColors.primary, tabularNums: true)
                        .padding(.horizontal, SageSpacing.gutterSM)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(SageColors.surfaceVariant))
                }

                Text(
                    vm.canMergeSelected
                        ? L10n.Inspector.multiMergeDescription(language: language)
                        : L10n.Notice.differentSourcesMergeRejected(language: language)
                )
                .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(spacing: SageSpacing.gutterSM) {
                    if vm.canMergeSelected {
                        Button {
                            vm.mergeSelected(undoManager: undoManager)
                        } label: {
                            Label(
                                L10n.HighlightList.mergeSelected(language: language),
                                systemImage: "arrow.triangle.merge"
                            )
                        }
                        .buttonStyle(SagePrimaryButtonStyle())
                    }

                    Spacer(minLength: SageSpacing.gutterSM)

                    Button(role: .destructive) {
                        let snapshot = vm.selectedHighlightIDs
                        guard snapshot.count > 1 else { return }
                        pendingBatchDeleteIDs = snapshot
                    } label: {
                        Label(
                            L10n.HighlightList.deleteSelectedHighlights(language: language),
                            systemImage: "trash"
                        )
                    }
                    .buttonStyle(SageDestructiveButtonStyle())
                }
            }
            .padding(SageSpacing.gutterXL)
            .frame(maxWidth: 460, alignment: .leading)
            .background(cardShape.fill(SageColors.surfaceContainerLow))
            .overlay(cardShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(SageSpacing.section)
    }

    // MARK: - Detail Inspector

    private func detailInspector(_ detail: HighlightDetail) -> some View {
        let sectionLayout = Self.resolvedVerticalSectionLayout(
            availableViewportHeight: measuredViewportHeight,
            sourceCardHeight: measuredSourceCardHeight
        )

        return VStack(spacing: 0) {
            actionToolbar(for: detail)
                .reportWorkspacePaneHeaderFrame(.inspectorToolbar)

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)
                .reportWorkspacePaneHeaderFrame(.inspectorDivider)

            ScrollView {
                VStack(alignment: .leading, spacing: SageSpacing.section) {
                    quoteSection(for: detail, sectionHeight: sectionLayout.quoteHeight)
                    noteSection(for: detail, sectionHeight: sectionLayout.noteHeight)
                    tagsSection(for: detail, sectionHeight: sectionLayout.tagsHeight)
                    sourceMetadataCard(for: detail)
                }
                .padding(SageSpacing.section)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                GeometryReader { bodyProxy in
                    Color.clear.preference(
                        key: InspectorBodyViewportHeightKey.self,
                        value: bodyProxy.size.height
                    )
                }
            )
            .onPreferenceChange(InspectorBodyViewportHeightKey.self) { newHeight in
                guard newHeight.isFinite, newHeight > 0 else { return }
                if abs(measuredViewportHeight - newHeight) > 0.5 {
                    measuredViewportHeight = newHeight
                }
            }
            .onPreferenceChange(InspectorSourceCardHeightKey.self) { newHeight in
                guard newHeight.isFinite, newHeight > 0 else { return }
                if abs(measuredSourceCardHeight - newHeight) > 0.5 {
                    measuredSourceCardHeight = newHeight
                }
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
        let deleteButtonShape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

        return HStack(spacing: SageSpacing.gutterSM) {
            Button {
                flushPendingEdits()
                _ = vm.copyHighlightText(id: detail.id)
                copiedFeedbackTask?.cancel()
                copiedFeedback = true
                copiedFeedbackTask = Task { @MainActor in
                    do {
                        try await Task.sleep(for: .seconds(1.5))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    copiedFeedback = false
                    copiedFeedbackTask = nil
                }
            } label: {
                Label(
                    copiedFeedback
                        ? L10n.Inspector.copied(language: language)
                        : L10n.Inspector.copyText(language: language),
                    systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                )
            }
            .buttonStyle(SageSecondaryButtonStyle(compact: true))
            .fixedSize(horizontal: true, vertical: false)

            Button {
                _ = Self.performGoToSource(
                    highlightID: detail.id,
                    flushPendingEdits: { flushPendingEdits() },
                    focusHighlight: { vm.focusHighlight(id: $0) }
                )
            } label: {
                Label {
                    Text(L10n.Inspector.goToSource(language: language))
                        .foregroundStyle(SageColors.onSurface)
                } icon: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SageColors.primary)
                }
            }
            .buttonStyle(SageSecondaryButtonStyle(compact: true))
            .fixedSize(horizontal: true, vertical: false)
            .help(Text(verbatim: L10n.Inspector.goToSourceHelp(language: language)))
            .disabled(!vm.canGoToSource(sourceID: detail.source.id))

            Spacer(minLength: SageSpacing.gutterSM)

            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(SageIconButtonStyle(size: 32, isDestructive: true))
            .background(deleteButtonShape.fill(SageColors.surfaceContainerLowest))
            .overlay(deleteButtonShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
            .help(Text(verbatim: L10n.Inspector.deleteHelp(language: language)))
            .accessibilityLabel(Text(verbatim: L10n.Inspector.deleteAccessibilityLabel(language: language)))
        }
        .padding(.horizontal, SageSpacing.section)
        .frame(height: MainWindowLayout.paneHeaderHeight)
        .background(SageColors.surface)
    }

    private func quoteSection(for detail: HighlightDetail, sectionHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .quote
        let verticalInset = SageTextStyle.quoteLg.cjkTopOverflowInset

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            HStack(spacing: SageSpacing.gutterSM) {
                SageSectionHeader(L10n.Inspector.quoteTitle(language: language))

                Spacer(minLength: SageSpacing.gutterSM)

                Text(Self.formatDate(detail.highlight.createdAt))
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                    .lineLimit(1)
                    .fixedSize()
            }

            TextEditor(text: $quoteDraft)
                .font(SageTypography.font(for: .quoteLg))
                .foregroundStyle(SageColors.onSurface)
                .lineSpacing(SageTextStyle.quoteLg.lineSpacing)
                .scrollContentBackground(.hidden)
                .focused($focusedField, equals: .quote)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .sageTextEditorVerticalInset(verticalInset)
                .padding(.horizontal, 20)
                .padding(.vertical, max(0, 18 - verticalInset))
                .background(shape.fill(SageColors.surfaceContainerLowest))
                .overlay(
                    shape.strokeBorder(
                        isFocused ? SageColors.primary : SageColors.outlineVariant,
                        lineWidth: SageBorder.hairline
                    )
                )
                .animation(SageMotion.stateChange, value: isFocused)
                .onChange(of: quoteDraft) { _, _ in
                    scheduleHighlightSaveIfNeeded(for: detail)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: sectionHeight, alignment: .top)
        .reportInspectorLayoutRegionFrame(.quoteSection)
    }

    private func noteSection(for detail: HighlightDetail, sectionHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .note

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            HStack(spacing: SageSpacing.gutterSM) {
                SageSectionHeader(L10n.Inspector.noteTitle(language: language))

                Spacer(minLength: SageSpacing.gutterSM)

                Text(L10n.Inspector.noteAutoSaved(language: language))
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                    .lineLimit(1)
                    .fixedSize()
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $noteDraft)
                    .font(SageTypography.font(for: .bodyMd))
                    .foregroundStyle(SageColors.onSurface)
                    .lineSpacing(SageTextStyle.bodyMd.lineSpacing)
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .note)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .onChange(of: noteDraft) { _, _ in
                        scheduleHighlightSaveIfNeeded(for: detail)
                    }

                if noteDraft.isEmpty {
                    Text(L10n.Inspector.notePlaceholder(language: language))
                        .sageText(.bodyMd, color: SageColors.onSurfaceVariant.opacity(0.65))
                        .padding(.horizontal, 17)
                        .padding(.vertical, 13)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                shape.strokeBorder(
                    isFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isFocused)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: sectionHeight, alignment: .top)
        .reportInspectorLayoutRegionFrame(.noteSection)
    }

    private func tagsSection(for detail: HighlightDetail, sectionHeight: CGFloat) -> some View {
        let selectedNormalized = Set(tagNamesDraft.compactMap { Tag.normalize($0)?.normalized })
        let suggestions = vm.tags.filter { !selectedNormalized.contains($0.tag.normalizedName) }

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(L10n.Inspector.tagsTitle(language: language))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
                    SageFlowLayout(
                        horizontalSpacing: SageSpacing.gutterSM,
                        verticalSpacing: SageSpacing.gutterSM
                    ) {
                        ForEach(tagNamesDraft, id: \.self) { tagName in
                            SageTagChip(
                                name: tagName,
                                onRemove: {
                                    removeTag(tagName, for: detail)
                                }
                            )
                        }

                        if isAddingTag {
                            HStack(spacing: SageSpacing.gutterXS) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(SageColors.primary)

                                TextField(
                                    L10n.Inspector.addTagPlaceholder(language: language),
                                    text: $newTagInput
                                )
                                .textFieldStyle(.plain)
                                .sageText(.labelMd, color: SageColors.onSurface)
                                .focused($focusedField, equals: .newTag)
                                .frame(minWidth: 96, maxWidth: 160)
                                .onSubmit {
                                    commitTagInput(for: detail)
                                    isAddingTag = false
                                    focusedField = nil
                                }
                                .onExitCommand {
                                    newTagInput = ""
                                    isAddingTag = false
                                    focusedField = nil
                                }
                                .onChange(of: newTagInput) { _, newValue in
                                    if newValue.contains(",") || newValue.contains("，") {
                                        commitTagInput(for: detail)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(SageColors.surfaceContainerLowest))
                            .overlay(Capsule().strokeBorder(SageColors.primary, lineWidth: SageBorder.hairline))
                        } else {
                            Button {
                                let targetID = detail.id
                                isAddingTag = true
                                DispatchQueue.main.async {
                                    guard isAddingTag, editingHighlightID == targetID else { return }
                                    focusedField = .newTag
                                }
                            } label: {
                                Label(L10n.Inspector.addTagButton(language: language), systemImage: "plus")
                                    .sageText(.labelMd, color: SageColors.onSurfaceVariant)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(SageColors.surfaceContainerLow))
                                    .overlay(
                                        Capsule().strokeBorder(
                                            SageColors.outlineVariant,
                                            lineWidth: SageBorder.hairline
                                        )
                                    )
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .focusable(false)
                        }
                    }

                    if !suggestions.isEmpty {
                        SageFlowLayout(
                            horizontalSpacing: SageSpacing.gutterXS,
                            verticalSpacing: SageSpacing.gutterXS
                        ) {
                            ForEach(suggestions.prefix(8)) { summary in
                                SageSuggestionChip(name: summary.tag.name) {
                                    addTag(summary.tag.name, for: detail)
                                }
                            }
                        }
                        .padding(.top, SageSpacing.gutterXS)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: sectionHeight, alignment: .top)
        .reportInspectorLayoutRegionFrame(.tagsSection)
    }

    private func sourceMetadataCard(for detail: HighlightDetail) -> some View {
        let source = detail.source
        let cardShape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let fieldShape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
        let effectiveURL = editingSourceID == source.id ? sourceURLDraft : (source.url ?? "")
        let effectiveFilePath = editingSourceID == source.id ? sourceFilePathDraft : (source.filePath ?? "")
        let showsWebRow = source.kind == .web || !effectiveURL.isEmpty
        let showsPDFRow = source.kind == .pdf || !effectiveFilePath.isEmpty

        return VStack(alignment: .leading, spacing: SageSpacing.gutterMD) {
            HStack(spacing: SageSpacing.gutterSM) {
                Image(systemName: source.kind.sidebarSymbolName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(SageColors.primary)
                    .fixedSize()

                TextField(
                    L10n.Inspector.sourceTitlePlaceholder(language: language),
                    text: $sourceTitleDraft
                )
                .textFieldStyle(.plain)
                .sageText(.titleMd, color: SageColors.onSurface)
                .focused($focusedField, equals: .sourceTitle)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    fieldShape.fill(
                        focusedField == .sourceTitle
                            ? SageColors.surfaceContainerLowest
                            : Color.clear
                    )
                )
                .overlay(
                    fieldShape.strokeBorder(
                        focusedField == .sourceTitle
                            ? SageColors.primary
                            : Color.clear,
                        lineWidth: SageBorder.hairline
                    )
                )
                .onSubmit {
                    flushSourceSave(for: source.id)
                }
                .onChange(of: sourceTitleDraft) { _, _ in
                    scheduleSourceSaveIfNeeded(for: source)
                }

                Spacer(minLength: SageSpacing.gutterSM)

                Text(source.displayAppName)
                    .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                    .lineLimit(1)
                    .fixedSize()
            }

            if showsWebRow {
                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                HStack(spacing: SageSpacing.gutterMD) {
                    TextField(
                        L10n.Inspector.urlPlaceholder(language: language),
                        text: $sourceURLDraft
                    )
                    .textFieldStyle(.plain)
                    .sageText(
                        .monoSm,
                        color: focusedField == .sourceURL
                            ? SageColors.onSurface
                            : SageColors.onSurfaceVariant
                    )
                    .focused($focusedField, equals: .sourceURL)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        fieldShape.fill(
                            focusedField == .sourceURL
                                ? SageColors.surfaceContainerLowest
                                : Color.clear
                        )
                    )
                    .overlay(
                        fieldShape.strokeBorder(
                            focusedField == .sourceURL
                                ? SageColors.primary
                                : Color.clear,
                            lineWidth: SageBorder.hairline
                        )
                    )
                    .onSubmit {
                        flushSourceSave(for: source.id)
                    }
                    .onChange(of: sourceURLDraft) { _, _ in
                        scheduleSourceSaveIfNeeded(for: source)
                    }

                    if let url = resolvedWebURL(from: effectiveURL) {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: SageSpacing.gutterXS) {
                                Text(L10n.Inspector.openLink(language: language))
                                    .sageText(.labelMd, color: SageColors.primary)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(SageColors.primary)
                            }
                        }
                        .buttonStyle(.link)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            if showsPDFRow {
                let fileStatus = vm.localFileStatus(for: source.id)
                let hasPath = !effectiveFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                Rectangle()
                    .fill(SageColors.outlineVariant)
                    .frame(height: SageBorder.hairline)

                VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
                    if case .missing(let lastKnownPath) = fileStatus {
                        HStack(spacing: SageSpacing.gutterSM) {
                            Label(
                                L10n.Inspector.fileMissingBadge(language: language),
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .sageText(.labelSm, color: SageColors.onErrorContainer)
                            .padding(.horizontal, SageSpacing.gutterSM)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(SageColors.errorContainer))
                            .fixedSize()

                            Spacer(minLength: SageSpacing.gutterSM)

                            Button {
                                guard flushPendingEdits() else { return }
                                if let chosenURL = LibraryFilePanels.choosePDFFile(initialPath: lastKnownPath) {
                                    vm.relocateSourceFile(id: source.id, to: chosenURL)
                                }
                            } label: {
                                HStack(spacing: SageSpacing.gutterXS) {
                                    Text(L10n.Inspector.relocateFile(language: language))
                                        .sageText(.labelMd, color: SageColors.primary)
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(SageColors.primary)
                                }
                            }
                            .buttonStyle(.link)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    HStack(spacing: SageSpacing.gutterSM) {
                        TextField(
                            L10n.Inspector.localFilePathPlaceholder(language: language),
                            text: $sourceFilePathDraft
                        )
                        .textFieldStyle(.plain)
                        .sageText(
                            .monoSm,
                            color: focusedField == .sourceFilePath
                                ? SageColors.onSurface
                                : SageColors.onSurfaceVariant
                        )
                        .focused($focusedField, equals: .sourceFilePath)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            fieldShape.fill(
                                focusedField == .sourceFilePath
                                    ? SageColors.surfaceContainerLowest
                                    : Color.clear
                            )
                        )
                        .overlay(
                            fieldShape.strokeBorder(
                                focusedField == .sourceFilePath
                                    ? SageColors.primary
                                    : Color.clear,
                                lineWidth: SageBorder.hairline
                            )
                        )
                        .onSubmit {
                            flushSourceSave(for: source.id)
                        }
                        .onChange(of: sourceFilePathDraft) { _, _ in
                            scheduleSourceSaveIfNeeded(for: source)
                        }

                        if case .missing = fileStatus {
                            EmptyView()
                        } else if !hasPath && source.kind == .pdf {
                            Button {
                                guard flushPendingEdits() else { return }
                                if let chosenURL = LibraryFilePanels.choosePDFFile(initialPath: nil) {
                                    vm.relocateSourceFile(id: source.id, to: chosenURL)
                                }
                            } label: {
                                HStack(spacing: SageSpacing.gutterXS) {
                                    Text(L10n.Inspector.linkFile(language: language))
                                        .sageText(.labelMd, color: SageColors.primary)
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(SageColors.primary)
                                }
                            }
                            .buttonStyle(.link)
                            .fixedSize(horizontal: true, vertical: false)
                        } else if hasPath {
                            Button {
                                guard flushPendingEdits() else { return }
                                let latestSource = vm.primarySelectedHighlight?.source ?? source
                                guard !(latestSource.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                                    return
                                }
                                vm.openLocalFile(for: latestSource.id)
                            } label: {
                                HStack(spacing: SageSpacing.gutterXS) {
                                    Text(L10n.Inspector.openFile(language: language))
                                        .sageText(.labelMd, color: SageColors.primary)
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(SageColors.primary)
                                }
                            }
                            .buttonStyle(.link)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    if case .missing = fileStatus {
                        Text(L10n.Inspector.fileMissingDescription(language: language))
                            .sageText(.bodySm, color: SageColors.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(SageSpacing.gutterLG)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(SageColors.surfaceContainerLow))
        .overlay(cardShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: InspectorSourceCardHeightKey.self,
                    value: proxy.size.height
                )
            }
        )
        .reportInspectorLayoutRegionFrame(.sourceMetadataCard)
    }

    // MARK: - Tag Helpers

    internal static func canMutateTags(
        editingHighlightID: UUID?,
        targetHighlightID: UUID
    ) -> Bool {
        editingHighlightID == targetHighlightID
    }

    internal static func resolveTagCommit(
        editingHighlightID: UUID?,
        targetHighlightID: UUID,
        rawInput: String,
        existingTags: [String]
    ) -> [String]? {
        guard canMutateTags(editingHighlightID: editingHighlightID, targetHighlightID: targetHighlightID) else {
            return nil
        }
        let separators = CharacterSet(charactersIn: ",，\n")
        let parts = rawInput.components(separatedBy: separators)
        var updated = existingTags
        var changed = false
        for part in parts {
            guard let normalized = Tag.normalize(part) else { continue }
            let exists = updated.contains {
                Tag.normalize($0)?.normalized == normalized.normalized
            }
            guard !exists else { continue }
            updated.append(normalized.name)
            changed = true
        }
        return changed ? updated : nil
    }

    private func commitTagInput(for detail: HighlightDetail) {
        guard Self.canMutateTags(editingHighlightID: editingHighlightID, targetHighlightID: detail.id) else {
            newTagInput = ""
            return
        }
        let updatedTags = Self.resolveTagCommit(
            editingHighlightID: editingHighlightID,
            targetHighlightID: detail.id,
            rawInput: newTagInput,
            existingTags: tagNamesDraft
        )
        newTagInput = ""
        if let updatedTags {
            tagNamesDraft = updatedTags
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
        guard Self.canMutateTags(editingHighlightID: editingHighlightID, targetHighlightID: detail.id) else {
            return
        }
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
        guard Self.canMutateTags(editingHighlightID: editingHighlightID, targetHighlightID: detail.id) else {
            return
        }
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
            copiedFeedbackTask?.cancel()
            copiedFeedbackTask = nil
            copiedFeedback = false
            loadDrafts(from: vm.primarySelectedHighlight ?? newValue)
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
        isAddingTag = false
        if focusedField == .newTag {
            focusedField = nil
        }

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
        copiedFeedbackTask?.cancel()
        copiedFeedbackTask = nil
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
