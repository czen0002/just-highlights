import AppLocalization
import CoreModel
import Storage
import SwiftUI

enum MainWindowLayout {
    static let paneHeaderHeight: CGFloat = 52
}

public struct MainWindowView: View {
    @ObservedObject private var appState: AppState
    @StateObject private var session: MainWindowSession

    public init(appState: AppState) {
        self.appState = appState
        _session = StateObject(wrappedValue: MainWindowSession(appState: appState))
    }

    public var body: some View {
        MainWindowContentView(
            appState: appState,
            vm: session.vm,
            revisionBridge: session.revisionBridge
        )
    }
}

struct MainWindowContentView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var vm: LibraryViewModel
    let revisionBridge: LibraryRevisionBridge
    @Environment(\.appLanguage) private var language

    var body: some View {
        NavigationSplitView(columnVisibility: $vm.columnVisibility) {
            SidebarView(vm: vm)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            middlePane
        }
        .inspector(isPresented: $vm.isInspectorVisible) {
            HighlightInspectorView(vm: vm)
                .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .frame(minWidth: 840, minHeight: 540)
        .onAppear {
            vm.reload()
            applyPendingHighlightFocusIfNeeded()
            forwardPendingNoticeIfNeeded(vm.pendingNotice)
        }
        .onChange(of: appState.libraryRevision) { _, newRevision in
            if revisionBridge.shouldReload(for: newRevision) {
                vm.reloadAfterExternalChange()
            }
        }
        .onChange(of: appState.pendingHighlightFocus) { _, _ in
            applyPendingHighlightFocusIfNeeded()
        }
        .onChange(of: vm.filter) { _, _ in
            vm.reload()
        }
        .onChange(of: vm.searchQuery) { _, _ in
            vm.reload()
        }
        .onChange(of: vm.pendingNotice) { _, newNotice in
            forwardPendingNoticeIfNeeded(newNotice)
        }
    }

    internal enum ToolbarExportMode: Equatable {
        case single(SourceSummary)
        case multiple([SourceSummary])
        case all
    }

    internal static func toolbarExportMode(for vm: LibraryViewModel) -> ToolbarExportMode {
        if let activeSource = vm.activeSourceSummary {
            return .single(activeSource)
        }
        let selectedSources = vm.selectedSourceSummaries
        if selectedSources.count > 1 {
            return .multiple(selectedSources)
        }
        return .all
    }

    internal static func toolbarExportHelpText(
        for mode: ToolbarExportMode,
        language: ResolvedLanguage? = nil
    ) -> String {
        switch mode {
        case .single:
            return L10n.MainWindow.exportHelpSingle(language: language)
        case .multiple:
            return L10n.MainWindow.exportHelpMultiple(language: language)
        case .all:
            return L10n.MainWindow.exportHelpAll(language: language)
        }
    }

    internal static func isErrorNotice(_ notice: String) -> Bool {
        LibraryViewModel.isErrorNotice(notice)
    }

    internal static func forwardNotice(
        _ notice: LibraryBannerNotice,
        to toastController: ToastPanelController,
        onOpenTarget: @escaping @MainActor (ExportOpenTarget) -> Void
    ) {
        let onTap: (() -> Void)? = notice.openTarget.map { target in
            {
                onOpenTarget(target)
            }
        }
        toastController.showNotice(
            notice.message,
            isError: notice.isError,
            subtitle: notice.subtitle,
            autoDismissDuration: notice.autoDismissDuration,
            onTap: onTap
        )
    }

    private func applyPendingHighlightFocusIfNeeded() {
        guard let request = appState.pendingHighlightFocus else { return }
        appState.consumePendingHighlightFocus(id: request.id)
        _ = vm.focusHighlight(id: request.highlightID)
    }

    private func forwardPendingNoticeIfNeeded(_ notice: LibraryBannerNotice?) {
        guard let notice else { return }
        vm.consumePendingNotice(id: notice.id)
        Self.forwardNotice(notice, to: appState.toastController) { target in
            _ = vm.openExportedTarget(target)
        }
    }

    // MARK: - Middle Pane

    private var middlePane: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            Group {
                if vm.viewMode == .list {
                    HighlightListView(vm: vm)
                } else {
                    BoardGridView(vm: vm)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(vm.headerTitle(language: language))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(L10n.MainWindow.highlightCount(vm.highlights.count, language: language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            searchField

            Button {
                vm.toggleBoardMode()
            } label: {
                Label(
                    vm.viewMode == .list
                        ? L10n.MainWindow.boardMode(language: language)
                        : L10n.MainWindow.listMode(language: language),
                    systemImage: vm.viewMode == .list ? "square.grid.2x2" : "list.bullet"
                )
                .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("2", modifiers: .command)
            .help(L10n.MainWindow.toggleViewModeHelp(language: language))

            Button {
                switch Self.toolbarExportMode(for: vm) {
                case .single(let activeSource):
                    LibraryExportPanels.exportSource(activeSource.source, using: vm)
                case .multiple(let selectedSources):
                    LibraryExportPanels.exportSources(selectedSources, using: vm)
                case .all:
                    LibraryExportPanels.exportAllSources(using: vm)
                }
            } label: {
                Label(L10n.MainWindow.exportButton(language: language), systemImage: "square.and.arrow.up")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(Self.toolbarExportHelpText(for: Self.toolbarExportMode(for: vm), language: language))

            if vm.viewMode == .list {
                Button {
                    vm.isInspectorVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(
                    vm.isInspectorVisible
                        ? L10n.MainWindow.hideInspectorHelp(language: language)
                        : L10n.MainWindow.showInspectorHelp(language: language)
                )
            }
        }
        .padding(.horizontal, 14)
        .frame(height: MainWindowLayout.paneHeaderHeight)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            TextField(L10n.MainWindow.searchPlaceholder(language: language), text: $vm.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .frame(width: 180)

            if !vm.searchQuery.isEmpty {
                Button {
                    vm.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

@MainActor
final class MainWindowSession: ObservableObject {
    let revisionBridge: LibraryRevisionBridge
    let vm: LibraryViewModel

    init(appState: AppState) {
        let bridge = LibraryRevisionBridge(appState: appState)
        self.revisionBridge = bridge
        self.vm = LibraryViewModel(
            repository: appState.repository,
            onMutation: {
                bridge.notifyLocalMutation()
            },
            onCopyText: { text in
                appState.copyQuoteToPasteboard(text)
            }
        )
    }
}

@MainActor
final class LibraryRevisionBridge {
    private weak var appState: AppState?
    private var expectedLocalRevision: Int?

    init(appState: AppState) {
        self.appState = appState
    }

    func notifyLocalMutation() {
        guard let appState else { return }
        appState.refreshLibraryState()
        expectedLocalRevision = appState.libraryRevision
    }

    func shouldReload(for newRevision: Int) -> Bool {
        if expectedLocalRevision == newRevision {
            expectedLocalRevision = nil
            return false
        }
        expectedLocalRevision = nil
        return true
    }
}
