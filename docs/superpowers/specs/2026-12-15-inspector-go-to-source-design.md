# JustHighlights 右侧详情栏「Go to Source」与本地文件「打开文件」设计规格

- **日期**：2026-12-15
- **状态**：已确认设计，待规格复核
- **目标范围**：将右侧详情栏（`HighlightInspectorView`）顶部工具栏原 `Open Source` 按钮改造为站内定位按钮 `Go to Source`，点击后跳转至当前高亮所属的唯一来源分组；同时将下方「来源信息」卡片中本地文件行的 `Reveal in Finder` 替换为 `打开文件`，保留直接打开本地 PDF/文件的能力；并为左侧栏（`SidebarView`）增加同步滚动支持。

---

## 1. 背景与目标

目前在右侧详情栏顶部工具栏中，`Open Source` 按钮用于调用外部应用打开原始网页或本地 PDF 文件。然而在实际整理高亮时，用户经常在「全部高亮」「无批注」「标签分组」或「多选来源分组」中浏览某条高亮，希望能一键回到该高亮所属的**唯一来源分组**，查看同来源的上下文高亮、执行合并或导出。

与此同时，在右侧详情栏下方的「来源信息」卡片中，网页来源已具备 `打开链接` 按钮，而本地文件（PDF）行目前仅提供 `Reveal in Finder`。将顶部按钮改为站内定位后，把本地文件行的 `Reveal in Finder` 替换为 `打开文件`，既能与 `打开链接` 保持对称，又能继续保留直接打开本地 PDF 的核心入口。

### 核心目标

- **顶部按钮改为 `Go to Source`**：
  - 文案改为 `Go to Source`，图标改为 `arrow.right.circle`，悬浮提示为「跳转到所属来源分组」。
  - 当处于「全部高亮」「无批注」「标签分组」「多选来源分组」「其他来源」或「当前唯一来源但存在有效搜索词」时均可点击；**仅当左侧已单选该来源且搜索框无有效关键词时置灰禁用**。
  - 点击后先落盘当前未保存草稿，再切换到该高亮所属的唯一来源分组、清空搜索框、保持当前高亮选中并自动滚动定位（中间列表与左侧栏同步滚入可视区域）。
- **本地文件行替换为 `打开文件`**：
  - 将「来源信息」卡片本地文件行中的 `Reveal in Finder` 按钮替换为 `打开文件`，点击后先落盘未保存草稿，再调用 `vm.openLocalFile(for:)` 直接打开该本地文件（支持自动追踪移动后的文件并在缺失时提示重新定位）。
  - 保留网页来源的 `打开链接`、文件缺失时的 `重新定位…` 以及未关联 PDF 时的 `关联文件…`。
- **复用既有单源聚焦管线**：
  - 复用 `LibraryViewModel.focusHighlight(id:)`，与 Toast 点击聚焦、QuickNote「保存并查看」保持完全一致的单源定位体验；并为其补齐左侧栏滚动请求 `sidebarScrollRequest`，使所有聚焦入口在长来源列表下均能同步滚动左侧栏。

---

## 2. 非目标

- 不删除或修改 `LibraryViewModel.revealLocalFileInFinder(for:)` 与 `LibraryViewModel.openLocalFile(for:)` 的公开方法签名与既有行为（保留 API 与已有单元测试兼容）。
- 不修改数据库 schema、`Storage` 层接口或 `CaptureCoordinator`。
- 不强制修改用户手动折叠的侧边栏展开状态（不强行覆写 `columnVisibility`）。
- 不调整多选高亮状态与未选高亮状态的右侧详情栏视图，也不调整中间列表右键菜单。

---

## 3. 架构与数据流

复用既有 `LibraryViewModel.focusHighlight(id:)` 聚焦路径，并对称扩展左侧栏滚动请求：

```text
用户在右侧详情栏点击「Go to Source」
  ↓
HighlightInspectorView.goToSource(for: detail)
  ├─ guard flushPendingEdits() else { return }
  │    （若来源元数据保存失败，保留当前错误提示并中止跳转；
  │      若在「无批注」下保存了新批注导致当前列表移除该高亮，仍继续按 detail.id 查库跳转）
  └─ _ = vm.focusHighlight(id: detail.id)
       ├─ repository.fetchHighlight(id: detail.id)
       ├─ 若在看板模式则切回列表模式；isInspectorVisible = true
       ├─ searchQuery = ""
       ├─ filter = .source(detail.source.id)
       ├─ reload()
       ├─ selectedHighlightIDs = [detail.id]
       ├─ 若为 PDF 或含文件路径，刷新本地文件状态
       ├─ scrollRequest = HighlightScrollRequest(highlightID: detail.id)
       │    └─ HighlightListView 消费请求并居中滚动到该高亮
       └─ sidebarScrollRequest = SidebarScrollRequest(sourceID: detail.source.id)
            └─ SidebarView 消费请求并居中滚动到该来源行

用户在「来源信息」卡片本地文件行点击「打开文件」
  ↓
HighlightInspectorView
  ├─ guard flushPendingEdits() else { return }
  ├─ 校验最新 source.filePath 非空
  └─ vm.openLocalFile(for: latestSource.id)
       └─ 走既有本地文件解析 / 自动追踪 / 缺失提示管线
```

---

## 4. 详细设计与改动边界

### 4.1 视图模型层：`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`

- **新增左侧栏滚动请求结构**（紧邻 `HighlightScrollRequest`）：
  ```swift
  public struct SidebarScrollRequest: Equatable, Sendable {
      public let id: UUID
      public let sourceID: UUID

      public init(id: UUID = UUID(), sourceID: UUID) {
          self.id = id
          self.sourceID = sourceID
      }
  }
  ```
- **新增已发布状态与消费方法**：
  - `@Published public private(set) var sidebarScrollRequest: SidebarScrollRequest?`
  - `public func consumeSidebarScrollRequest(id requestID: UUID)`：仅当 `sidebarScrollRequest?.id == requestID` 时置 `nil`，避免误消费更新后的请求。
- **新增按钮可用性判定方法**：
  ```swift
  public func canGoToSource(sourceID: UUID) -> Bool {
      let hasActiveSearchQuery = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      let isAlreadySingleTargetSource = filter.selectedSourceIDs == [sourceID]
      return !(isAlreadySingleTargetSource && !hasActiveSearchQuery)
  }
  ```
  - 使用 `filter.selectedSourceIDs == [sourceID]` 同时覆盖 `.source(sourceID)` 与单元素 `.sources([sourceID])`。
  - 使用 `trimmingCharacters(in: .whitespacesAndNewlines).isEmpty` 与 `SearchQueryBuilder.strategy(for:)` 的有效搜索判定保持一致。
- **更新 `focusHighlight(id: UUID) -> Bool`**：
  - 在设置 `scrollRequest = HighlightScrollRequest(highlightID: detail.id)` 的同时设置 `sidebarScrollRequest = SidebarScrollRequest(sourceID: detail.source.id)`。
  - 当目标高亮不存在、重载后不可见或查库抛错返回 `false` 时，不修改 `sidebarScrollRequest`。

### 4.2 右侧详情栏：`Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`

- **顶部工具栏 `actionToolbar(for detail:)`**：
  - 将原 `Open Source` 按钮替换为：
    ```swift
    Button {
        goToSource(for: detail)
    } label: {
        Label("Go to Source", systemImage: "arrow.right.circle")
            .font(.system(size: 12))
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
    .help("跳转到所属来源分组")
    .disabled(!vm.canGoToSource(sourceID: detail.source.id))
    ```
  - 新增私有辅助方法 `goToSource(for detail: HighlightDetail)`：
    ```swift
    private func goToSource(for detail: HighlightDetail) {
        guard flushPendingEdits() else { return }
        _ = vm.focusHighlight(id: detail.id)
    }
    ```
  - 删除不再使用的私有方法 `canOpenSource(_:)` 与 `openSource(_:)`；保留 `resolvedWebURL(from:)`（仍供 URL 栏的「打开链接」按钮使用）。
- **来源信息卡片 `sourceMetadataCard(for detail:)`**：
  - 将本地文件行 `else if hasPath` 分支中的 `Button("Reveal in Finder")`（调用 `vm.revealLocalFileInFinder(for:)`）替换为：
    ```swift
    Button("打开文件") {
        guard flushPendingEdits() else { return }
        let latestSource = vm.primarySelectedHighlight?.source ?? source
        guard !(latestSource.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        vm.openLocalFile(for: latestSource.id)
    }
    .buttonStyle(.link)
    .font(.system(size: 10.5))
    ```
  - 当文件处于 `.missing` 状态或 PDF 尚无路径时，继续沿用 `重新定位…` 与 `关联文件…` 按钮。

### 4.3 左侧栏：`Sources/JustHighlightsUI/Views/SidebarView.swift`

- 用 `ScrollViewReader { scrollProxy in ... }` 包裹现有 `List(selection: selectionBinding)`。
- 在 `SOURCES` 分区的 `ForEach(vm.sources)` 中，为每行紧邻 `.tag(SidebarSelectionItem.source(summary.id))` 补充 `.id(SidebarSelectionItem.source(summary.id))`。
- 在 `List` 上添加 `.onAppear` 与 `.onChange(of: vm.sidebarScrollRequest)` 监听，调用私有辅助方法 `handlePendingSidebarScrollIfNeeded(using:)`：
  ```swift
  private func handlePendingSidebarScrollIfNeeded(using scrollProxy: ScrollViewProxy) {
      guard let request = vm.sidebarScrollRequest else { return }
      vm.consumeSidebarScrollRequest(id: request.id)
      guard vm.sources.contains(where: { $0.id == request.sourceID }) else { return }
      DispatchQueue.main.async {
          scrollProxy.scrollTo(SidebarSelectionItem.source(request.sourceID), anchor: .center)
      }
  }
  ```

---

## 5. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 当前在「全部高亮」「无批注」「标签分组」「多选来源」或「其他来源」下选中一条高亮 | `Go to Source` 可点击；点击后切换至该高亮所属的唯一来源、清空搜索词、保持当前高亮选中、中间列表与左侧栏同步滚动定位 |
| 当前已单选该高亮所属的唯一来源，且搜索框为空（或仅含空白字符） | `Go to Source` 处于置灰禁用状态 |
| 当前已单选该高亮所属的唯一来源，但搜索框存在非空关键词 | `Go to Source` 可点击；点击后清空搜索词、展示该来源全部高亮、保持当前高亮选中并滚动定位 |
| 在「无批注」视图中刚输入批注（防抖未落盘）立即点击 `Go to Source` | `flushPendingEdits()` 先写库保存批注，随后 `focusHighlight(id: detail.id)` 直接按 `detail.id` 查库，成功跳至所属唯一来源并保持该高亮选中 |
| 编辑来源元数据造成冲突（如重复文件路径）后点击 `Go to Source` 或 `打开文件` | `flushPendingEdits()` 返回 `false` 并回滚草稿、弹出错误提示，中止跳转或打开 |
| 点击 `Go to Source` 前该高亮在外部已被删除 | `focusHighlight(id:)` 返回 `false`，不修改当前筛选、搜索词、选中态，也不生成 `scrollRequest` / `sidebarScrollRequest` |
| 本地 PDF 文件路径有效时点击「打开文件」 | `flushPendingEdits()` 后调用 `vm.openLocalFile(for:)` 打开 PDF 文件 |
| 本地 PDF 文件已移动但可通过追踪自动修复时点击「打开文件」 | `vm.openLocalFile(for:)` 自动更新数据库路径并打开新路径下的 PDF |
| 本地 PDF 文件已被删除无法定位时点击「打开文件」 | 状态更新为 `.missing`，按钮切换为「重新定位…」并弹出文件不存在提示 |
| 网页来源高亮 | 「来源信息」卡片保留「打开链接」按钮；顶部 `Go to Source` 同样可正常跳转到该网页来源分组 |

---

## 6. 测试与验证策略

### 6.1 单元测试

在 `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`（或独立聚焦测试文件）中按 TDD 补齐以下测试：

1. **`canGoToSource(sourceID:)` 全分支覆盖**：
   - `.all`、`.unannotated`、`.tag(tagID)`、`.sources([sourceA, sourceB])`、`.source(sourceB)` 均返回 `true`；
   - `.source(sourceA)` + 非空 `searchQuery` 返回 `true`；
   - `.source(sourceA)` + 空 `searchQuery` 返回 `false`；
   - `.source(sourceA)` + 纯空白 `searchQuery`（如 `"   \n "`）返回 `false`；
   - 单元素 `.sources([sourceA])` + 空 `searchQuery` 返回 `false`。
2. **`focusHighlight(id:)` 扩展场景与 `sidebarScrollRequest`**：
   - 从 `.unannotated`、`.sources([sourceA, sourceB])`、`.source(sourceA)` + 非空搜索词调用 `focusHighlight(id:)`，断言 `filter == .source(sourceA)`、`searchQuery == ""`、`selectedHighlightIDs == [targetID]`、`scrollRequest?.highlightID == targetID` 且 `sidebarScrollRequest?.sourceID == sourceA`；
   - `consumeSidebarScrollRequest(id:)` 仅在 `requestID` 匹配时清空 `sidebarScrollRequest`，不匹配时保留；
   - 目标高亮缺失或 repository 抛错时，`sidebarScrollRequest` 保持不变。
3. **视图挂载交互测试（`NSHostingView` / `NSWindow`）**：
   - 挂载 `HighlightInspectorView(vm: vm)` 选中一条 PDF 高亮：
     - 断言顶部存在标题为 `"Go to Source"` 的 `NSButton`（不再存在 `"Open Source"`），在 `.all`、`.unannotated`、`.sources([a, b])` 以及 `.source(a)` + 非空 `searchQuery` 下 `isEnabled == true`，在 `.source(a)` + 空 `searchQuery` 下 `isEnabled == false`；
     - 触发 `"Go to Source"` 按钮点击，断言切换至 `filter == .source(a)`、`searchQuery == ""`、保持选中该高亮且发出 `scrollRequest` 与 `sidebarScrollRequest`；
     - 断言本地文件区域存在标题为 `"打开文件"` 的按钮且不再存在 `"Reveal in Finder"`；触发 `"打开文件"` 点击，断言触发注入的 `onOpenURL` 回调（指向 PDF 路径）且未触发 `onRevealFile`。

### 6.2 构建与真机验证

- 运行 `swift test` 确认全套单元测试通过。
- 运行 `./scripts/bundle-app.sh` 确认应用打包成功。
- 真机手动验证：
  - 分别从「全部高亮」「无批注」「标签分组」「Cmd/Shift 多选来源」以及「单选当前来源 + 搜索词」点击 `Go to Source`，确认左侧栏高亮并滚至唯一来源、搜索框清空、中间列表保持选中且滚至目标高亮、之后按钮置灰；
  - 验证 PDF 高亮右侧「来源信息」卡片中本地文件行显示 `打开文件`（无 `Reveal in Finder`），点击后能正常打开对应 PDF，且网页来源仍正常显示并可点击 `打开链接`。
