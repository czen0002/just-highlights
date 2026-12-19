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
