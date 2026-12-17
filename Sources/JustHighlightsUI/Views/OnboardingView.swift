import AppKit
import AppLocalization
import CaptureCoordinator
import CaptureEngine
import KeyboardShortcuts
import SwiftUI

public struct OnboardingView: View {
    public enum Step: Int, CaseIterable {
        case accessibility = 1
        case shortcutsAndPractice = 2
    }

    @ObservedObject private var appState: AppState
    @ObservedObject private var settings: AppSettings
    @Environment(\.appLanguage) private var language
    private let onDismiss: (() -> Void)?

    @State private var currentStep: Step = .accessibility
    @State private var baselineLibraryRevision: Int = 0
    @State private var practiceCapturedQuote: String?

    public init(appState: AppState, onDismiss: (() -> Void)? = nil) {
        self.appState = appState
        self.settings = appState.settings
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
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "highlighter")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 44, height: 44)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.Onboarding.windowTitle(language: language))
                    .font(.title2.weight(.semibold))
                Text(L10n.Onboarding.subtitle(language: language))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Menu {
                ForEach(AppLanguagePreference.allCases) { option in
                    Button {
                        settings.languagePreference = option
                    } label: {
                        if settings.languagePreference == option {
                            Label(option.displayName(in: language), systemImage: "checkmark")
                        } else {
                            Text(option.displayName(in: language))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))
                    Text(settings.languagePreference.displayName(in: language))
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.Onboarding.languageMenuTooltip(language: language))
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 12) {
            stepBadge(
                step: .accessibility,
                title: L10n.Onboarding.stepAccessibility(language: language),
                isComplete: appState.isAccessibilityTrusted
            )
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
            stepBadge(
                step: .shortcutsAndPractice,
                title: L10n.Onboarding.stepShortcutsAndPractice(language: language),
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
            Text(L10n.Onboarding.accessibilityTitle(language: language))
                .font(.headline)

            Text(L10n.Onboarding.accessibilityDescription(language: language))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Image(systemName: appState.isAccessibilityTrusted ? "checkmark.seal.fill" : "lock.shield")
                    .font(.system(size: 24))
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)

                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        appState.isAccessibilityTrusted
                            ? L10n.Onboarding.accessibilityGrantedTitle(language: language)
                            : L10n.Onboarding.accessibilityNotGrantedTitle(language: language)
                    )
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .primary)

                    Text(
                        appState.isAccessibilityTrusted
                            ? L10n.Onboarding.accessibilityGrantedDescription(language: language)
                            : L10n.Onboarding.accessibilityNotGrantedDescription(language: language)
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if !appState.isAccessibilityTrusted {
                    Button(L10n.Onboarding.openSystemSettingsButton(language: language)) {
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

            Text(L10n.Onboarding.automationTip(language: language))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Step 2: Shortcuts & Sample Passage

    private var shortcutsPracticeStepView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Onboarding.shortcutsTitle(language: language))
                .font(.headline)

            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Onboarding.quickSaveTitle(language: language))
                            .font(.system(size: 13, weight: .medium))
                        Text(L10n.Onboarding.quickSaveDescription(language: language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .captureSilent)
                        .id("onboarding-captureSilent-\(language.rawValue)")
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Onboarding.captureWithNoteTitle(language: language))
                            .font(.system(size: 13, weight: .medium))
                        Text(L10n.Onboarding.captureWithNoteDescription(language: language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .captureWithNote)
                        .id("onboarding-captureWithNote-\(language.rawValue)")
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.Onboarding.samplePrompt(language: language))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if practiceCapturedQuote != nil {
                        Label(
                            L10n.Onboarding.capturedBadge(language: language),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    }
                }

                SelectableSampleTextView(text: L10n.Onboarding.samplePassage(language: language))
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
                Button(L10n.Onboarding.backButton(language: language)) {
                    currentStep = .accessibility
                }
            }

            Spacer()

            if currentStep == .accessibility {
                Button(L10n.Onboarding.nextButton(language: language)) {
                    baselineLibraryRevision = appState.libraryRevision
                    currentStep = .shortcutsAndPractice
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(L10n.Onboarding.finishButton(language: language)) {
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
