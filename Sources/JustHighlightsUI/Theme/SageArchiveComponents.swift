import AppKit
import SwiftUI

// MARK: - Button Styles

public struct SagePrimaryButtonStyle: ButtonStyle {
    public let compact: Bool

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, compact: compact)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .sageText(compact ? .labelMd : .labelLg, color: SageColors.onPrimary)
                .padding(.horizontal, compact ? 10 : 14)
                .padding(.vertical, compact ? 5 : 7)
                .background(
                    RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                        .fill(backgroundFill)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.45)
                .contentShape(RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous))
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isHovered = hovering
                    }
                }
                .animation(SageMotion.stateChange, value: configuration.isPressed)
        }

        private var backgroundFill: Color {
            if isHovered && isEnabled {
                return SageColors.primary.opacity(0.9)
            }
            return SageColors.primary
        }
    }
}

public struct SageSecondaryButtonStyle: ButtonStyle {
    public let compact: Bool
    public let isActive: Bool

    public init(compact: Bool = false, isActive: Bool = false) {
        self.compact = compact
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, compact: compact, isActive: isActive)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let compact: Bool
        let isActive: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
            configuration.label
                .sageText(
                    compact ? .labelMd : .labelLg,
                    color: isActive ? SageColors.primary : SageColors.onSurface
                )
                .padding(.horizontal, compact ? 10 : 12)
                .padding(.vertical, compact ? 5 : 7)
                .background(shape.fill(backgroundFill))
                .overlay(
                    shape.strokeBorder(
                        isActive ? SageColors.primary : SageColors.outlineVariant,
                        lineWidth: SageBorder.hairline
                    )
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.45)
                .contentShape(shape)
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isHovered = hovering
                    }
                }
                .animation(SageMotion.stateChange, value: configuration.isPressed)
        }

        private var backgroundFill: Color {
            if isActive {
                return SageColors.surfaceVariant
            }
            if isHovered && isEnabled {
                return SageColors.surfaceContainer
            }
            return SageColors.surfaceContainerLowest
        }
    }
}

public struct SageDestructiveButtonStyle: ButtonStyle {
    public let compact: Bool

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, compact: compact)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
            configuration.label
                .sageText(compact ? .labelMd : .labelLg, color: SageColors.onError)
                .padding(.horizontal, compact ? 10 : 14)
                .padding(.vertical, compact ? 5 : 7)
                .background(
                    shape.fill(isHovered && isEnabled ? SageColors.error.opacity(0.9) : SageColors.error)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.45)
                .contentShape(shape)
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isHovered = hovering
                    }
                }
                .animation(SageMotion.stateChange, value: configuration.isPressed)
        }
    }
}

public struct SageIconButtonStyle: ButtonStyle {
    public let size: CGFloat
    public let isCircular: Bool
    public let isDestructive: Bool

    public init(size: CGFloat = 32, isCircular: Bool = false, isDestructive: Bool = false) {
        self.size = size
        self.isCircular = isCircular
        self.isDestructive = isDestructive
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(
            configuration: configuration,
            size: size,
            isCircular: isCircular,
            isDestructive: isDestructive
        )
    }

    private struct BodyView: View {
        let configuration: Configuration
        let size: CGFloat
        let isCircular: Bool
        let isDestructive: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(backgroundView)
                .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1.0) : 0.4)
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(SageMotion.stateChange) {
                        isHovered = hovering
                    }
                }
                .animation(SageMotion.stateChange, value: configuration.isPressed)
        }

        private var foregroundColor: Color {
            if isDestructive {
                return isHovered && isEnabled ? SageColors.onErrorContainer : SageColors.error
            }
            return isHovered && isEnabled ? SageColors.onSurface : SageColors.onSurfaceVariant
        }

        @ViewBuilder
        private var backgroundView: some View {
            let fill: Color = {
                guard isHovered && isEnabled else { return .clear }
                return isDestructive ? SageColors.errorContainer : SageColors.surfaceContainerHigh
            }()

            if isCircular {
                Circle().fill(fill)
            } else {
                RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)
                    .fill(fill)
            }
        }
    }
}

// MARK: - Chips

public struct SageFilterChip: View {
    public let title: String
    public let count: Int?
    public let systemImage: String?
    public let showChevron: Bool
    public let isSelected: Bool
    public let action: () -> Void

    @State private var isHovered = false

    public init(
        title: String,
        count: Int? = nil,
        systemImage: String? = nil,
        showChevron: Bool = false,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.count = count
        self.systemImage = systemImage
        self.showChevron = showChevron
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .medium))
                        .fixedSize()
                }
                Text(title)
                    .sageText(.labelMd, color: foregroundColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let count {
                    Text("\(count)")
                        .sageText(
                            .monoSm,
                            color: isSelected ? SageColors.onPrimary.opacity(0.85) : SageColors.onSurfaceVariant,
                            tabularNums: true
                        )
                        .lineLimit(1)
                        .fixedSize()
                }
                if showChevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? SageColors.onPrimary : SageColors.onSurfaceVariant)
                        .fixedSize()
                }
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(backgroundColor))
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        isSelected ? SageColors.onPrimary : SageColors.onSurface
    }

    private var backgroundColor: Color {
        if isSelected {
            return SageColors.primary
        }
        return isHovered ? SageColors.surfaceContainerHigh : SageColors.surfaceContainerLowest
    }
}

public struct SageActiveFilterChip: View {
    public enum Style: Equatable, Sendable {
        case standard
        case tag
    }

    public let title: String
    public let systemImage: String?
    public let style: Style
    public let maxTitleWidth: CGFloat?
    public let removeAccessibilityLabel: String
    public let onRemove: () -> Void

    @State private var isRemoveHovered = false

    public init(
        title: String,
        systemImage: String? = nil,
        style: Style = .standard,
        maxTitleWidth: CGFloat? = nil,
        removeAccessibilityLabel: String,
        onRemove: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.maxTitleWidth = maxTitleWidth
        self.removeAccessibilityLabel = removeAccessibilityLabel
        self.onRemove = onRemove
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SageColors.primary)
                    .fixedSize()
            }

            titleLabel

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(removeIconColor)
                    .frame(width: 14, height: 14)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: removeAccessibilityLabel))
            .onHover { hovering in
                withAnimation(SageMotion.stateChange) {
                    isRemoveHovered = hovering
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .padding(.vertical, 5)
        .background(Capsule().fill(backgroundColor))
        .overlay(
            Capsule().strokeBorder(borderColor, lineWidth: SageBorder.hairline)
        )
        .contentShape(Capsule())
    }

    @ViewBuilder
    private var titleLabel: some View {
        let base = Text(title)
            .sageText(.labelMd, color: titleColor)
            .lineLimit(1)
            .truncationMode(.tail)

        if let maxTitleWidth {
            MaxWidthCapLayout(maxWidth: maxTitleWidth) {
                base
            }
        } else {
            base
        }
    }

    private var titleColor: Color {
        switch style {
        case .standard:
            return SageColors.onSurface
        case .tag:
            return SageColors.primary
        }
    }

    private var backgroundColor: Color {
        switch style {
        case .standard:
            return SageColors.surfaceContainerLowest
        case .tag:
            return SageColors.surfaceVariant
        }
    }

    private var borderColor: Color {
        switch style {
        case .standard:
            return SageColors.outlineVariant
        case .tag:
            return SageColors.primary.opacity(0.28)
        }
    }

    private var removeIconColor: Color {
        switch style {
        case .standard:
            return isRemoveHovered ? SageColors.onSurface : SageColors.onSurfaceVariant
        case .tag:
            return isRemoveHovered ? SageColors.primary : SageColors.primary.opacity(0.75)
        }
    }
}

public struct SageTagChip: View {
    public let name: String
    public let count: Int?
    public let isSelected: Bool
    public let onRemove: (() -> Void)?
    public let onTap: (() -> Void)?

    @State private var isHovered = false

    public init(
        name: String,
        count: Int? = nil,
        isSelected: Bool = false,
        onRemove: (() -> Void)? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.name = name
        self.count = count
        self.isSelected = isSelected
        self.onRemove = onRemove
        self.onTap = onTap
    }

    private var displayName: String {
        name.hasPrefix("#") ? name : "#\(name)"
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let onTap {
                Button(action: onTap) {
                    tagLabel
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                tagLabel
            }

            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(foregroundColor.opacity(0.85))
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(Capsule().fill(backgroundColor))
        .overlay(
            Capsule().strokeBorder(borderColor, lineWidth: SageBorder.hairline)
        )
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }

    private var tagLabel: some View {
        HStack(spacing: 4) {
            Text(displayName)
                .sageText(.labelMd, color: foregroundColor)
                .lineLimit(1)

            if let count {
                Text("\(count)")
                    .sageText(
                        .monoSm,
                        color: isSelected ? SageColors.onPrimary.opacity(0.85) : SageColors.onSecondaryContainer.opacity(0.8),
                        tabularNums: true
                    )
            }
        }
    }

    private var foregroundColor: Color {
        isSelected ? SageColors.onPrimary : SageColors.onSecondaryContainer
    }

    private var backgroundColor: Color {
        if isSelected {
            return SageColors.primary
        }
        return isHovered ? SageColors.secondaryContainer.opacity(0.85) : SageColors.secondaryContainer
    }

    private var borderColor: Color {
        if isSelected {
            return SageColors.primary
        }
        return SageColors.secondary.opacity(0.22)
    }
}

public struct SageSuggestionChip: View {
    public let name: String
    public let action: () -> Void

    @State private var isHovered = false

    public init(name: String, action: @escaping () -> Void) {
        self.name = name
        self.action = action
    }

    private var displayName: String {
        name.hasPrefix("#") ? name : "#\(name)"
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .semibold))
                Text(displayName)
                    .sageText(
                        .labelMd,
                        color: isHovered ? SageColors.onSecondaryContainer : SageColors.onSurfaceVariant
                    )
                    .lineLimit(1)
            }
            .foregroundStyle(isHovered ? SageColors.onSecondaryContainer : SageColors.onSurfaceVariant)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(isHovered ? SageColors.secondaryContainer : SageColors.surfaceContainerLow)
            )
            .overlay(
                Capsule().strokeBorder(
                    isHovered ? SageColors.secondary.opacity(0.35) : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(SageMotion.stateChange) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Badges, Headers & Search

public struct SageShortcutBadge: View {
    public let shortcut: String

    public init(_ shortcut: String) {
        self.shortcut = shortcut
    }

    public var body: some View {
        Text(shortcut)
            .sageText(.monoSm, color: SageColors.onSurfaceVariant, tabularNums: true)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: SageRadius.sm, style: .continuous)
                    .fill(SageColors.surfaceContainer)
            )
            .overlay(
                RoundedRectangle(cornerRadius: SageRadius.sm, style: .continuous)
                    .strokeBorder(SageColors.outlineVariant, lineWidth: SageBorder.hairline)
            )
    }
}

public struct SageSectionHeader: View {
    public let title: String
    public let systemImage: String?

    public init(_ title: String, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SageColors.onSurfaceVariant)
            }
            Text(title)
                .sageText(.labelSm, color: SageColors.onSurfaceVariant)
                .textCase(.uppercase)
        }
    }
}

public struct SageSearchField: View {
    public let placeholder: String
    @Binding public var text: String
    public let shortcutHint: String?
    public let icon: String
    private let externalFocus: FocusState<Bool>.Binding?

    @FocusState private var internalFocus: Bool

    public init(
        placeholder: String,
        text: Binding<String>,
        shortcutHint: String? = nil,
        icon: String = "magnifyingglass",
        isFocused: FocusState<Bool>.Binding? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.shortcutHint = shortcutHint
        self.icon = icon
        self.externalFocus = isFocused
    }

    public var body: some View {
        FieldBody(
            placeholder: placeholder,
            text: $text,
            shortcutHint: shortcutHint,
            icon: icon,
            focusBinding: externalFocus ?? $internalFocus
        )
    }

    private struct FieldBody: View {
        let placeholder: String
        @Binding var text: String
        let shortcutHint: String?
        let icon: String
        var focusBinding: FocusState<Bool>.Binding

        private var isFocused: Bool {
            focusBinding.wrappedValue
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SageRadius.defaultRadius, style: .continuous)

            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isFocused ? SageColors.primary : SageColors.onSurfaceVariant)

                TextField(
                    placeholder,
                    text: $text,
                    prompt: Text(placeholder)
                        .font(SageTypography.font(for: .bodySm))
                        .foregroundStyle(SageColors.onSurfaceVariant.opacity(0.75))
                )
                .textFieldStyle(.plain)
                .sageText(.bodySm, color: SageColors.onSurface)
                .focused(focusBinding)

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(SageColors.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                } else if let shortcutHint, !isFocused {
                    SageShortcutBadge(shortcutHint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                shape.fill(isFocused ? SageColors.surfaceContainerLowest : SageColors.surfaceContainerLow)
            )
            .overlay(
                shape.strokeBorder(
                    isFocused ? SageColors.primary : SageColors.outlineVariant,
                    lineWidth: SageBorder.hairline
                )
            )
            .animation(SageMotion.stateChange, value: isFocused)
        }
    }
}

// MARK: - Toggle Style

public struct SageToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration)
    }

    private struct BodyView: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HStack(spacing: SageSpacing.gutterSM) {
                configuration.label
                Button {
                    withAnimation(SageMotion.stateChange) {
                        configuration.isOn.toggle()
                    }
                } label: {
                    ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(
                                configuration.isOn
                                    ? SageColors.primary
                                    : SageColors.surfaceVariant
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        configuration.isOn
                                            ? SageColors.primary
                                            : SageColors.outlineVariant,
                                        lineWidth: SageBorder.hairline
                                    )
                            )
                            .frame(width: 36, height: 20)

                        Circle()
                            .fill(
                                configuration.isOn
                                    ? SageColors.onPrimary
                                    : SageColors.onSurfaceVariant
                            )
                            .frame(width: 16, height: 16)
                            .padding(2)
                    }
                }
                .buttonStyle(.plain)
                .opacity(isEnabled ? 1.0 : 0.45)
            }
        }
    }
}

// MARK: - Flow Layout

public struct SageFlowLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 6, verticalSpacing: CGFloat = 6) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)

        var totalHeight: CGFloat = 0
        var widestRow: CGFloat = 0

        for (index, row) in rows.enumerated() {
            widestRow = max(widestRow, row.width)
            totalHeight += row.height
            if index > 0 {
                totalHeight += verticalSpacing
            }
        }

        let resolvedWidth = proposal.width.map { min($0, widestRow) } ?? widestRow
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    private static let wrapEpsilon: CGFloat = 0.001

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var currentY = bounds.minY

        for row in rows {
            var currentX = bounds.minX
            for item in row.items {
                let centeredY = currentY + (row.height - item.size.height) / 2
                let placedWidth = bounds.width.isFinite
                    ? min(item.size.width, bounds.width)
                    : item.size.width
                item.subview.place(
                    at: CGPoint(x: currentX, y: centeredY),
                    proposal: ProposedViewSize(width: placedWidth, height: item.size.height)
                )
                currentX += placedWidth + horizontalSpacing
            }
            currentY += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let subview: LayoutSubview
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var currentRow = Row()
        let itemProposal = maxWidth.isFinite
            ? ProposedViewSize(width: maxWidth, height: nil)
            : .unspecified

        for subview in subviews {
            let size = subview.sizeThatFits(itemProposal)
            let neededWidth = currentRow.items.isEmpty
                ? size.width
                : currentRow.width + horizontalSpacing + size.width

            if !currentRow.items.isEmpty && maxWidth.isFinite && neededWidth > maxWidth + Self.wrapEpsilon {
                rows.append(currentRow)
                currentRow = Row(
                    items: [RowItem(subview: subview, size: size)],
                    width: size.width,
                    height: size.height
                )
            } else {
                currentRow.items.append(RowItem(subview: subview, size: size))
                currentRow.width = neededWidth
                currentRow.height = max(currentRow.height, size.height)
            }
        }

        if !currentRow.items.isEmpty {
            rows.append(currentRow)
        }
        return rows
    }
}

/// Non-greedy maximum width wrapper: hugs its child tightly when shorter than `maxWidth`,
/// and constrains the child cleanly to `maxWidth` when longer.
internal struct MaxWidthCapLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cappedWidth = proposal.width.map { min($0, maxWidth) } ?? maxWidth
        let childSize = child.sizeThatFits(
            ProposedViewSize(width: cappedWidth, height: proposal.height)
        )
        return CGSize(width: min(childSize.width, maxWidth), height: childSize.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let child = subviews.first else { return }
        child.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

// MARK: - TextEditor Vertical Inset

@MainActor
internal enum SageTextEditorInsetHelper {
    static let frameMatchTolerance: CGFloat = 2.0

    /// Locates the specific `NSTextView` backing the SwiftUI `TextEditor` whose enclosing
    /// `NSScrollView` matches `anchorView`'s window-space frame, avoiding accidental mutation
    /// of sibling `TextEditor`s in the same view hierarchy.
    static func locateMatchingTextView(for anchorView: NSView) -> NSTextView? {
        guard anchorView.window != nil else { return nil }
        let anchorRect = anchorView.convert(anchorView.bounds, to: nil)
        guard anchorRect.width > 1, anchorRect.height > 1 else { return nil }

        var current: NSView? = anchorView.superview
        while let container = current {
            if let matched = firstMatchingTextView(in: container, matching: anchorRect) {
                return matched
            }
            current = container.superview
        }
        return nil
    }

    private static func firstMatchingTextView(
        in root: NSView,
        matching targetWindowRect: NSRect
    ) -> NSTextView? {
        if let scrollView = root as? NSScrollView,
           let textView = scrollView.documentView as? NSTextView {
            let scrollRect = scrollView.convert(scrollView.bounds, to: nil)
            if rectsMatch(scrollRect, targetWindowRect, tolerance: frameMatchTolerance) {
                return textView
            }
        }
        for subview in root.subviews {
            if let matched = firstMatchingTextView(in: subview, matching: targetWindowRect) {
                return matched
            }
        }
        return nil
    }

    private static func rectsMatch(_ lhs: NSRect, _ rhs: NSRect, tolerance: CGFloat) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }
}

private struct SageTextEditorVerticalInsetAnchor: NSViewRepresentable {
    let verticalInset: CGFloat

    final class AnchorView: NSView {
        var onWindowAttached: ((NSView) -> Void)?
        var onLayoutPass: ((NSView) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            onWindowAttached?(self)
        }

        override func layout() {
            super.layout()
            guard window != nil else { return }
            onLayoutPass?(self)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(verticalInset: max(0, verticalInset))
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        let coordinator = context.coordinator
        view.onWindowAttached = { [weak coordinator] anchorView in
            coordinator?.configure(anchorView: anchorView, scheduleFollowUp: true)
        }
        view.onLayoutPass = { [weak coordinator] anchorView in
            coordinator?.handleLayoutPass(anchorView: anchorView)
        }
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.update(verticalInset: max(0, verticalInset), anchorView: nsView)
    }

    @MainActor
    final class Coordinator {
        private var verticalInset: CGFloat
        private var isFollowUpScheduled = false
        private weak var configuredTextView: NSTextView?

        init(verticalInset: CGFloat) {
            self.verticalInset = verticalInset
        }

        func update(verticalInset: CGFloat, anchorView: NSView) {
            let insetChanged = abs(self.verticalInset - verticalInset) > 0.5
            self.verticalInset = verticalInset
            configure(anchorView: anchorView, scheduleFollowUp: insetChanged)
        }

        func handleLayoutPass(anchorView: NSView) {
            if let textView = configuredTextView,
               textView.window === anchorView.window,
               abs(textView.textContainerInset.height - verticalInset) <= 0.5 {
                return
            }
            configure(anchorView: anchorView, scheduleFollowUp: false)
        }

        func configure(anchorView: NSView, scheduleFollowUp: Bool) {
            let applied = applyInsetIfAvailable(anchorView: anchorView)
            guard scheduleFollowUp || !applied else {
                return
            }
            scheduleFollowUpPass(anchorView: anchorView)
        }

        private func scheduleFollowUpPass(anchorView: NSView) {
            guard !isFollowUpScheduled else { return }
            isFollowUpScheduled = true

            DispatchQueue.main.async { [weak self, weak anchorView] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isFollowUpScheduled = false
                    guard let anchorView else { return }
                    _ = self.applyInsetIfAvailable(anchorView: anchorView)
                }
            }
        }

        @discardableResult
        private func applyInsetIfAvailable(anchorView: NSView) -> Bool {
            guard let textView = SageTextEditorInsetHelper.locateMatchingTextView(for: anchorView) else {
                return false
            }

            configuredTextView = textView
            let current = textView.textContainerInset
            if abs(current.height - verticalInset) > 0.5 {
                textView.textContainerInset = NSSize(width: current.width, height: verticalInset)
                textView.invalidateTextContainerOrigin()
                if let textLayoutManager = textView.textLayoutManager {
                    textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
                } else if let layoutManager = textView.layoutManager,
                          let textContainer = textView.textContainer {
                    layoutManager.ensureLayout(for: textContainer)
                }
                textView.needsLayout = true
                textView.needsDisplay = true
            }
            return true
        }
    }
}

public extension View {
    /// Applies a vertical `textContainerInset.height` directly to this SwiftUI `TextEditor`'s
    /// backing `NSTextView` without affecting sibling `TextEditor`s. Attach before outer padding.
    func sageTextEditorVerticalInset(_ inset: CGFloat) -> some View {
        background(SageTextEditorVerticalInsetAnchor(verticalInset: inset))
    }
}
