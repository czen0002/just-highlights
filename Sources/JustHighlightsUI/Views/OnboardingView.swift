import AppKit
import CaptureEngine
import KeyboardShortcuts
import SwiftUI

public struct OnboardingView: View {
    public enum Step: Int, CaseIterable {
        case accessibility = 1
        case shortcutsAndPractice = 2
    }

    private static let samplePassage = """
        阅读的真正价值不在于划下多少句子，而在于把分散在网页、论文与电子书中的灵感沉淀为自己的知识网络。
        试着用鼠标划选这段文字中的任意一句，然后按下静默快存快捷键（默认 ⌥⇧H）或捕获并批注快捷键（默认 ⌥⇧N），立即体验无感高亮捕获！
        """

    @ObservedObject private var appState: AppState
    private let onDismiss: (() -> Void)?

    @State private var currentStep: Step = .accessibility
    @State private var baselineLibraryRevision: Int = 0
    @State private var practiceCapturedQuote: String?

    public init(appState: AppState, onDismiss: (() -> Void)? = nil) {
        self.appState = appState
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerSection
            stepIndicator
            Divider()

            Group {
                switch currentStep {
                case .accessibility:
                    accessibilityStepView
                case .shortcutsAndPractice:
                    shortcutsPracticeStepView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
            footerSection
        }
        .padding(24)
        .frame(width: 540, height: 470)
        .onAppear {
            baselineLibraryRevision = appState.libraryRevision
            appState.refreshAccessibilityTrust()
        }
        .onChange(of: appState.libraryRevision) { _, newRevision in
            if newRevision > baselineLibraryRevision,
               let latest = appState.recentHighlights.first {
                practiceCapturedQuote = latest.highlight.quote
            }
        }
        .task {
            while !Task.isCancelled {
                appState.refreshAccessibilityTrust()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
            }
        }
    }

    // MARK: - Header & Step Indicator

    private var headerSection: some View {
        HStack(spacing: 12) {
            Image(systemName: "highlighter")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 44, height: 44)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("欢迎使用 JustHighlights")
                    .font(.title2.weight(.semibold))
                Text("两步完成配置，在任意应用中无感保存高亮与批注。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 12) {
            stepBadge(
                step: .accessibility,
                title: "1. 辅助功能权限",
                isComplete: appState.isAccessibilityTrusted
            )
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
            stepBadge(
                step: .shortcutsAndPractice,
                title: "2. 快捷键确认与试抓",
                isComplete: practiceCapturedQuote != nil
            )
            Spacer()
        }
    }

    private func stepBadge(step: Step, title: String, isComplete: Bool) -> some View {
        let isActive = currentStep == step
        return Button {
            currentStep = step
        } label: {
            HStack(spacing: 6) {
                if isComplete {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "\(step.rawValue).circle.fill")
                        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                }
                Text(title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .primary : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isActive ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 1: Accessibility Permission

    private var accessibilityStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("授予辅助功能权限（必需）")
                .font(.headline)

            Text("JustHighlights 需要辅助功能权限以读取当前应用的选中文本与文档来源。本应用纯本地运行，绝不上传任何文本数据。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Image(systemName: appState.isAccessibilityTrusted ? "checkmark.seal.fill" : "lock.shield")
                    .font(.system(size: 24))
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)

                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.isAccessibilityTrusted ? "已授权辅助功能权限" : "当前状态：未授权")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(appState.isAccessibilityTrusted ? .green : .primary)

                    Text(
                        appState.isAccessibilityTrusted
                            ? "检测已通过，可以继续下一步测试快捷键捕获。"
                            : "请在系统设置中开启 JustHighlights，授权后此处将在 1 秒内自动更新。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if !appState.isAccessibilityTrusted {
                    Button("前往系统设置") {
                        appState.openAccessibilitySettings()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        appState.isAccessibilityTrusted
                            ? Color.green.opacity(0.35)
                            : Color.orange.opacity(0.3),
                        lineWidth: 1
                    )
            )

            Text("提示：从浏览器抓取网页 URL 时，macOS 会在首次捕获时按需询问自动化权限，无需在此提前配置。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Step 2: Shortcuts & Sample Passage

    private var shortcutsPracticeStepView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("确认全局快捷键并立即试抓")
                .font(.headline)

            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("静默快存")
                            .font(.system(size: 13, weight: .medium))
                        Text("立即保存并在右上角弹出不抢焦点的 Toast")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .captureSilent)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("捕获并批注")
                            .font(.system(size: 13, weight: .medium))
                        Text("弹出快捷批注浮窗，支持添加批注与标签，确认保存后入库")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .captureWithNote)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("示例文本（请用鼠标划选其中任意文字并按快捷键试抓）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if practiceCapturedQuote != nil {
                        Label("试抓成功", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }

                SelectableSampleTextView(text: Self.samplePassage)
                    .frame(height: 82)
                    .padding(8)
                    .background(
                        Color(nsColor: .textBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                practiceCapturedQuote != nil
                                    ? Color.green.opacity(0.45)
                                    : Color.primary.opacity(0.12),
                                lineWidth: 1
                            )
                    )
            }
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            if currentStep == .shortcutsAndPractice {
                Button("上一步") {
                    currentStep = .accessibility
                }
            }

            Spacer()

            if currentStep == .accessibility {
                Button("下一步") {
                    baselineLibraryRevision = appState.libraryRevision
                    currentStep = .shortcutsAndPractice
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("完成并开始使用") {
                    appState.completeOnboarding()
                    onDismiss?()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct SelectableSampleTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.textColor = .labelColor
        textView.string = text
        textView.textContainerInset = NSSize(width: 2, height: 2)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
    }
}
