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
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            quoteSection
            noteSection
            tagsSection
            Divider()
            footerRow
        }
        .padding(18)
        .frame(width: 480)
        .onAppear {
            DispatchQueue.main.async {
                focusedField = .note
            }
        }
    }

    // MARK: - Sections

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: detail.source.kind.sidebarSymbolName)
                .font(.system(size: 13))
                .foregroundStyle(Color.justHighlightsAmber)

            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.QuickEdit.title(language: language))
                    .font(.system(size: 14, weight: .semibold))

                Text(detail.source.title)
                    .font(.system(size: 11.5))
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

    private var quoteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Inspector.quoteTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.justHighlightsAmber)
                    .frame(width: 3)
                    .padding(.vertical, 6)
                    .padding(.leading, 6)

                TextEditor(text: $quoteDraft)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .quote)
                    .frame(minHeight: 96, maxHeight: 150)
                    .padding(6)
            }
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Inspector.noteTitle(language: language))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $noteDraft)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .note)
                    .frame(minHeight: 72, maxHeight: 120)
                    .padding(6)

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
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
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
                                    removeTag(tagName)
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

                TextField(L10n.QuickEdit.tagsPlaceholder(language: language), text: $newTagInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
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
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )

            if !unselectedSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(unselectedSuggestions.prefix(8)) { tag in
                            Button {
                                addTag(tag.name)
                            } label: {
                                Text("+#\(tag.name)")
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

    private var footerRow: some View {
        HStack {
            Text(L10n.QuickEdit.footerHint(language: language))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Spacer()

            Button(L10n.App.cancel(language: language)) {
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .keyboardShortcut(.cancelAction)

            Button(L10n.App.save(language: language)) {
                save()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSave)
        }
    }

    // MARK: - Actions

    private func commitPendingTagInput() {
        let separators = CharacterSet(charactersIn: ",，\n")
        let pieces = newTagInput.components(separatedBy: separators)
        for piece in pieces {
            addTag(piece)
        }
        newTagInput = ""
    }

    private func addTag(_ raw: String) {
        guard let normalized = Tag.normalize(raw) else { return }
        let exists = tagNamesDraft.contains {
            Tag.normalize($0)?.normalized == normalized.normalized
        }
        guard !exists else { return }
        tagNamesDraft.append(normalized.name)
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
