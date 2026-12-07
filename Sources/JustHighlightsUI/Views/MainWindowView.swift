import CoreModel
import Storage
import SwiftUI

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

private struct MainWindowContentView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var vm: LibraryViewModel
    let revisionBridge: LibraryRevisionBridge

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
        .frame(minWidth: 840, minHeight: 540)
        .onAppear {
            vm.reload()
        }
        .onChange(of: appState.libraryRevision) { _, newRevision in
            if revisionBridge.shouldReload(for: newRevision) {
                vm.reload()
            }
        }
        .onChange(of: vm.filter) { _, _ in
            vm.reload()
        }
        .onChange(of: vm.searchQuery) { _, _ in
            vm.reload()
        }
        .task(id: vm.bannerNotice) {
            guard let activeNotice = vm.bannerNotice else { return }
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
            if vm.bannerNotice == activeNotice {
                vm.dismissBanner()
            }
        }
    }

    // MARK: - Middle Pane

    private var middlePane: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            ZStack(alignment: .top) {
                Group {
                    if vm.viewMode == .list {
                        HighlightListView(vm: vm)
                    } else {
                        BoardPlaceholderView(vm: vm)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let notice = vm.bannerNotice {
                    bannerView(notice)
                        .padding(.top, 10)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vm.bannerNotice)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(vm.currentHeaderTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("\(vm.highlights.count) 条高亮")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            searchField

            Button {
                vm.toggleBoardMode()
            } label: {
                Label(
                    vm.viewMode == .list ? "看板" : "列表",
                    systemImage: vm.viewMode == .list ? "square.grid.2x2" : "list.bullet"
                )
                .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("2", modifiers: .command)
            .help("切换列表 / 聚焦看板模式 (⌘2)")

            Button {
                if let activeSource = vm.activeSourceSummary {
                    LibraryExportPanels.exportSource(activeSource.source, using: vm)
                } else {
                    LibraryExportPanels.exportAllSources(using: vm)
                }
            } label: {
                Label("Export MD", systemImage: "square.and.arrow.up")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(vm.activeSourceSummary != nil ? "导出当前来源为 Markdown" : "导出全部来源为 Markdown")

            if vm.viewMode == .list {
                Button {
                    vm.isInspectorVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(vm.isInspectorVisible ? "隐藏右侧详情栏" : "显示右侧详情栏")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            TextField("搜索高亮、批注或来源…", text: $vm.searchQuery)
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

    private func bannerView(_ notice: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color.justHighlightsAmber)
            Text(notice)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
            Button {
                vm.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.justHighlightsAmber.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
    }
}

private struct BoardPlaceholderView: View {
    @ObservedObject var vm: LibraryViewModel

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 32))
                .foregroundStyle(Color.justHighlightsAmber)

            Text("聚焦看板模式")
                .font(.headline)

            Text("当前共有 \(vm.highlights.count) 条高亮。多列卡片网格与拖拽合并将在下一步接入。")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button("返回列表模式 (⌘2)") {
                vm.toggleBoardMode()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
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
