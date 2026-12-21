import AppKit
import AppLocalization
import CoreModel
import SwiftUI

public struct QuickEditHighlightSheet: View {
    public let detail: HighlightDetail
    public let availableTags: [Tag]
    public let onSave: (_ quote: String, _ note: String, _ tagNames: [String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var language

    @State private var quoteDraft: String
    @State private var noteDraft: String
    @State private var tagNamesDraft: [String]
    @State private var newTagInput: String = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case quote
        case note
        case tagInput
    }

    public init(
        detail: HighlightDetail,
        availableTags: [Tag] = [],
        onSave: @escaping (_ quote: String, _ note: String, _ tagNames: [String]) -> Void
    ) {
        self.detail = detail
        self.availableTags = availableTags
        self.onSave = onSave
        _quoteDraft = State(initialValue: detail.highlight.quote)
        _noteDraft = State(initialValue: detail.highlight.note)
        _tagNamesDraft = State(initialValue: detail.tags.map(\.name))
    }

    private var canSave: Bool {
        !quoteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var unselectedSuggestions: [Tag] {
        let selectedNormalized = Set(tagNamesDraft.compactMap { Tag.normalize($0)?.normalized })
        return availableTags.filter { !selectedNormalized.contains($0.normalizedName) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            VStack(alignment: .leading, spacing: SageSpacing.gutterXL) {
                quoteSection
                noteSection
                tagsSection
            }
            .padding(SageSpacing.gutterXL)
            .background(SageColors.surface)

            Rectangle()
                .fill(SageColors.outlineVariant)
                .frame(height: SageBorder.hairline)

            footerSection
        }
        .frame(width: 560)
        .background(SageColors.surface)
        .onAppear {
            DispatchQueue.main.async {
                focusedField = .note
            }
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        let closeShape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

        return HStack(spacing: SageSpacing.gutterMD) {
            RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                .fill(SageColors.primary)
                .frame(width: 32, height: 32)
                .overlay {
                    Image(systemName: detail.source.kind.sidebarSymbolName)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(SageColors.onPrimary)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.QuickEdit.title(language: language))
                    .sageText(.titleMd, color: SageColors.onSurface)
                    .lineLimit(1)

                HStack(spacing: SageSpacing.gutterXS) {
                    Text(detail.source.title)
                        .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text("· \(Self.formatTimestamp(detail.highlight.createdAt))")
                        .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
                        .lineLimit(1)
                        .fixedSize()
                }
            }

            Spacer(minLength: SageSpacing.gutterSM)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(SageIconButtonStyle(size: 32))
            .background(closeShape.fill(SageColors.surfaceContainerLowest))
            .overlay(closeShape.strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline))
            .help(Text(verbatim: L10n.App.close(language: language)))
            .accessibilityLabel(Text(verbatim: L10n.App.close(language: language)))
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .padding(.vertical, SageSpacing.gutterLG)
        .background(SageColors.surfaceContainerLow)
    }

    private var quoteSection: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .quote
        let verticalInset = SageTextStyle.quoteMd.cjkTopOverflowInset

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(L10n.Inspector.quoteTitle(language: language))

            TextEditor(text: $quoteDraft)
                .font(SageTypography.font(for: .quoteMd))
                .foregroundStyle(SageColors.onSurface)
                .lineSpacing(SageTextStyle.quoteMd.lineSpacing)
                .scrollContentBackground(.hidden)
                .focused($focusedField, equals: .quote)
                .frame(minHeight: 108 + verticalInset * 2, maxHeight: 164 + verticalInset * 2)
                .sageTextEditorVerticalInset(verticalInset)
                .padding(.horizontal, SageSpacing.gutterLG)
                .padding(.vertical, max(0, SageSpacing.gutterLG - verticalInset))
                .background(shape.fill(SageColors.surfaceContainerLowest))
                .overlay(
                    shape.strokeBorder(
                        isFocused ? SageColors.primary : SageColors.outlineVariant,
                        lineWidth: SageBorder.hairline
                    )
                )
                .animation(SageMotion.stateChange, value: isFocused)
        }
    }

    private var noteSection: some View {
        let shape = RoundedRectangle(cornerRadius: SageRadius.md, style: .continuous)
        let isFocused = focusedField == .note

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            HStack(spacing: SageSpacing.gutterSM) {
                SageSectionHeader(L10n.Inspector.noteTitle(language: language))

                Spacer(minLength: SageSpacing.gutterSM)

                Text(L10n.QuickEdit.noteOptional(language: language))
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
                    .frame(minHeight: 80, maxHeight: 132)
                    .padding(SageSpacing.gutterLG)

                if noteDraft.isEmpty {
                    Text(L10n.Inspector.notePlaceholder(language: language))
                        .sageText(.bodyMd, color: SageColors.onSurfaceVariant.opacity(0.65))
                        .padding(.horizontal, SageSpacing.gutterLG + 5)
                        .padding(.vertical, SageSpacing.gutterLG + 1)
                        .allowsHitTesting(false)
                }
            }
            .background(shape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                shape.strokeBorder(
                    isFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isFocused)
        }
    }

    private var tagsSection: some View {
        let inputShape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
        let isInputFocused = focusedField == .tagInput

        return VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader(L10n.Inspector.tagsTitle(language: language))

            if !tagNamesDraft.isEmpty {
                SageFlowLayout(
                    horizontalSpacing: SageSpacing.gutterSM,
                    verticalSpacing: SageSpacing.gutterSM
                ) {
                    ForEach(tagNamesDraft, id: \.self) { tagName in
                        SageTagChip(
                            name: tagName,
                            onRemove: {
                                removeTag(tagName)
                            }
                        )
                    }
                }
            }

            HStack(spacing: SageSpacing.gutterSM) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isInputFocused ? SageColors.primary : SageColors.onSurfaceVariant)

                TextField(
                    L10n.QuickEdit.tagsPlaceholder(language: language),
                    text: $newTagInput,
                    prompt: Text(L10n.QuickEdit.tagsPlaceholder(language: language))
                        .font(SageTypography.font(for: .bodySm))
                        .foregroundStyle(SageColors.onSurfaceVariant.opacity(0.75))
                )
                .textFieldStyle(.plain)
                .sageText(.bodySm, color: SageColors.onSurface)
                .focused($focusedField, equals: .tagInput)
                .onSubmit {
                    commitPendingTagInput()
                }
                .onChange(of: newTagInput) { _, newValue in
                    if newValue.contains(",") || newValue.contains("，") {
                        commitPendingTagInput()
                    }
                }
            }
            .padding(.horizontal, SageSpacing.gutterMD)
            .padding(.vertical, SageSpacing.gutterSM)
            .background(inputShape.fill(SageColors.surfaceContainerLowest))
            .overlay(
                inputShape.strokeBorder(
                    isInputFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isInputFocused)

            if !unselectedSuggestions.isEmpty {
                SageFlowLayout(
                    horizontalSpacing: SageSpacing.gutterXS,
                    verticalSpacing: SageSpacing.gutterXS
                ) {
                    Text(L10n.QuickEdit.tagsSuggestedLabel(language: language))
                        .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                        .padding(.trailing, SageSpacing.gutterXS)

                    ForEach(unselectedSuggestions.prefix(8)) { tag in
                        SageSuggestionChip(name: tag.name) {
                            addTag(tag.name)
                        }
                    }
                }
            }
        }
    }

    private var footerSection: some View {
        HStack(spacing: SageSpacing.gutterMD) {
            Text(L10n.QuickEdit.footerHint(language: language))
                .sageText(.monoSm, color: SageColors.onSurfaceVariant)
                .lineLimit(1)

            Spacer(minLength: SageSpacing.gutterSM)

            HStack(spacing: SageSpacing.gutterSM) {
                Button(L10n.App.cancel(language: language)) {
                    dismiss()
                }
                .buttonStyle(SageSecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(L10n.QuickEdit.saveChanges(language: language)) {
                    save()
                }
                .buttonStyle(SagePrimaryButtonStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
            }
        }
        .padding(.horizontal, SageSpacing.gutterXL)
        .padding(.vertical, SageSpacing.gutterLG)
        .background(SageColors.surfaceContainerLow)
    }

    // MARK: - Actions

    internal static func mergePendingTagInput(
        _ rawInput: String,
        into existingTags: [String]
    ) -> [String] {
        let separators = CharacterSet(charactersIn: ",，\n")
        let pieces = rawInput.components(separatedBy: separators)
        var updated = existingTags
        for piece in pieces {
            guard let normalized = Tag.normalize(piece) else { continue }
            let exists = updated.contains {
                Tag.normalize($0)?.normalized == normalized.normalized
            }
            guard !exists else { continue }
            updated.append(normalized.name)
        }
        return updated
    }

    private func commitPendingTagInput() {
        tagNamesDraft = Self.mergePendingTagInput(newTagInput, into: tagNamesDraft)
        newTagInput = ""
    }

    private func addTag(_ raw: String) {
        tagNamesDraft = Self.mergePendingTagInput(raw, into: tagNamesDraft)
    }

    private func removeTag(_ name: String) {
        guard let target = Tag.normalize(name)?.normalized else { return }
        tagNamesDraft.removeAll { Tag.normalize($0)?.normalized == target }
    }

    private func save() {
        NSApp?.keyWindow?.makeFirstResponder(nil)
        commitPendingTagInput()
        guard canSave else { return }
        onSave(quoteDraft, noteDraft, tagNamesDraft)
        dismiss()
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
