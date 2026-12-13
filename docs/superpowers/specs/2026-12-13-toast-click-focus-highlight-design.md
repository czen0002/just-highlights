# JustHighlights 静默快存浮窗点击聚焦新高亮设计规格

- **日期**：2026-12-13
- **状态**：待评审
- **目标范围**：在使用静默快存（`⌥⇧H`）并弹出右上角保存成功浮窗后，支持点击浮窗卡片（除「撤销」「添加批注」按钮外的任意区域）关闭浮窗、打开或前置主窗口，并自动切换到该高亮所属来源视图、展开右侧详情栏、滚动定位且选中该条新高亮。

---

## 1. 背景与目标

当前用户通过 `⌥⇧H` 静默快存文本后，屏幕右上角会弹出非激活浮窗（`ToastSavedView`），仅提供「撤销」和「添加批注」两个按钮，点击卡片本身没有响应。若用户希望立即在主应用界面中查看该条刚刚保存的高亮及其同来源上下文，只能手动打开主窗口并自行查找定位。

### 核心目标

- **整卡单击直达**：点击静默快存浮窗中除「撤销」「添加批注」按钮外的任意区域，立即关闭浮窗并打开或唤起主窗口（无需先点击一次激活应用）。
- **按钮行为隔离**：点击「撤销」或「添加批注」仍只执行各自原有动作，绝不误触发打开主窗口；防重复触发（同一浮窗动作至多执行一次）。
- **确定性定位与选中**：
  - 无论主窗口此前处于「全部高亮」「无批注」、其他来源、某个标签或带搜索关键词状态，一律**清空搜索词**并切换到该高亮所属的**来源视图（`.source(detail.source.id)`）**。
  - 若主窗口此前处于**看板模式（`.board`）**，自动切回**列表模式（`.list`）**。
  - 确保**右侧详情栏展开（`isInspectorVisible = true`）**，但不自动将输入焦点放入正文或批注编辑框。
  - 仅选中该条高亮（`selectedHighlightIDs = [detail.id]`），并在中间列表中滚动至该高亮可见。
- **全窗口状态兼容**：无论主窗口当前是已打开在前台/后台、已最小化，还是已被关闭，点击浮窗后都能可靠打开并完成定位与选中，不丢失聚焦请求。

---

## 2. 非目标

- 不改变「普通提示 / 错误提示」浮窗（`ToastNoticeView`，如「未检测到选中文本」「该高亮已保存」）的交互行为。
- 不改变「捕获并添加批注（`⌥⇧N`）」流程，也不在点击静默快存浮窗后自动弹出快速批注窗或聚焦批注文本框。
- 不改变菜单栏弹窗（`MenuBarView`）中点击最近高亮复制正文的行为。
- 不修改数据库 schema 或 `Storage` 层的查询协议。

---

## 3. 架构与数据流

采用状态驱动的挂起聚焦请求模式（与现有 `AppState.libraryRevision` → `MainWindowContentView` 同步方式保持一致）：

```text
用户点击静默快存浮窗卡片（非按钮区域）
  ↓
ToastPanelController.performOpenAction()
  ├─ dismiss()（关闭浮窗并清空当前动作闭包，防重复触发）
  └─ onOpen()
       ↓
AppState.openAndFocusHighlight(id: detail.id)
  ├─ pendingHighlightFocus = HighlightFocusRequest(highlightID: detail.id)
  └─ onOpenMainWindow?()  →  NSApp.activate(ignoringOtherApps: true) + openWindow(id: "main")
       ↓
MainWindowContentView（.onAppear 与 .onChange(of: appState.pendingHighlightFocus) 双入口）
  ├─ appState.consumePendingHighlightFocus(id: request.id)
  └─ vm.focusHighlight(id: request.highlightID)
       ├─ repository.fetchHighlight(id:) 校验存在性并读取最新 source.id
       ├─ 若 viewMode == .board → toggleBoardMode() 切回列表模式
       ├─ isInspectorVisible = true
       ├─ searchQuery = ""；filter = .source(detail.source.id)
       ├─ reload()
       ├─ selectedHighlightIDs = [detail.id]
       ├─ 若为 PDF / 含本地路径，刷新 localFileStatus
       └─ scrollRequest = HighlightScrollRequest(highlightID: detail.id)
            ↓
HighlightListView（ScrollViewReader 包裹 List）
  └─ .onAppear 与 .onChange(of: vm.scrollRequest) 消费 scrollRequest 并异步 scrollTo(highlightID, anchor: .center)
```

---

## 4. 详细设计与改动边界

### 4.1 浮窗层：`Sources/JustHighlightsUI/Panels/ToastPanelController.swift`

- **扩展 `showSaved` 签名**：
  ```swift
  public func showSaved(
      _ detail: HighlightDetail,
      onOpen: @escaping () -> Void,
      onAnnotate: @escaping () -> Void,
      onUndo: @escaping () -> Void
  )
  ```
- **统一动作执行与防重复触发**：
  - 在 `ToastPanelController` 中保存当前活跃的 `activeOpenAction`、`activeAnnotateAction`、`activeUndoAction` 闭包，并在 `dismiss()` 与下一次 `present(...)` 开始时清空。
  - 提供 `internal func performOpenAction()`、`internal func performAnnotateAction()`、`internal func performUndoAction()`：取出对应闭包、先调用 `dismiss()` 再执行闭包。既避免快速双击重复触发，也让单元测试可在无窗口环境下验证回调链路。
  - 在 `present(rootView:token:)` 中，在创建 `FirstMouseHostingView` / `NonActivatingToastPanel` 之前增加 `guard NSApp != nil else { return }`（与 `AppState.presentOnboarding()` 保持一致），确保无 AppKit 窗口服务的单元测试环境安全执行。
- **`ToastSavedView` 点击层级**：
  - 使用 `ZStack` 双层布局：
    - **底层**：铺满整张卡片的原生 `Button(action: onOpen)`，配合私有 `ToastCardButtonStyle` 渲染圆角 `.regularMaterial` 背景与边框，提供轻微 hover 边框提亮（`0.12` → `0.24`）及按压态反馈，并附加 `.help("点击在主窗口中查看该高亮")`。
    - **上层**：原有 `VStack` 内容结构，其中上半部（橙色竖条 + 引用正文 + 来源标题）设置 `.allowsHitTesting(false)` 使点击穿透到底层整卡按钮；下半部 `HStack` 保持 `Spacer()` 与 `Button("撤销")`、`Button("添加批注")`，不给外层 `VStack` 设置 `.contentShape`，因此空白区域穿透到底层卡片按钮，而两个操作按钮独立响应且绝不触发 `onOpen`。
  - 外层保留 `.onHover(perform: onHoverChanged)`，悬停整卡（含按钮）仍暂停 2.5 秒自动关闭。

### 4.2 应用状态层：`Sources/JustHighlightsUI/AppState.swift`

- **新增聚焦请求值类型**：
  ```swift
  public struct HighlightFocusRequest: Equatable, Sendable {
      public let id: UUID
      public let highlightID: UUID

      public init(id: UUID = UUID(), highlightID: UUID) {
          self.id = id
          self.highlightID = highlightID
      }
  }
  ```
- **新增发布属性与方法**：
  - `@Published public private(set) var pendingHighlightFocus: HighlightFocusRequest?`
  - `public func openAndFocusHighlight(id: UUID)`：设置 `pendingHighlightFocus = HighlightFocusRequest(highlightID: id)`，并调用 `onOpenMainWindow?()`。
  - `public func consumePendingHighlightFocus(id requestID: UUID)`：仅当 `pendingHighlightFocus?.id == requestID` 时将其置为 `nil`，避免误清后到达的新请求。
- **静默快存事件接线**：
  - 在 `handleCaptureEvent(.saved(let detail, mode: .silent))` 中为 `toastController.showSaved` 传入：
    ```swift
    onOpen: { [weak self] in
        self?.openAndFocusHighlight(id: detail.id)
    }
    ```

### 4.3 视图模型层：`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`

- **新增滚动请求值类型与属性**：
  ```swift
  public struct HighlightScrollRequest: Equatable, Sendable {
      public let id: UUID
      public let highlightID: UUID

      public init(id: UUID = UUID(), highlightID: UUID) {
          self.id = id
          self.highlightID = highlightID
      }
  }
  ```
  - `@Published public private(set) var scrollRequest: HighlightScrollRequest?`
  - `public func consumeScrollRequest(id requestID: UUID)`：仅当 `scrollRequest?.id == requestID` 时置为 `nil`。
- **新增 `focusHighlight(id:)`**：
  ```swift
  @discardableResult
  public func focusHighlight(id: UUID) -> Bool
  ```
  执行顺序：
  1. 调用 `try repository.fetchHighlight(id: id)` 获取最新 `HighlightDetail`；若返回 `nil`（高亮已不存在），直接返回 `false`，不修改当前筛选、视图模式或选中状态。
  2. 若 `viewMode == .board`，调用 `toggleBoardMode()` 切回 `.list`（恢复侧边栏可见性）。
  3. 强制设置 `isInspectorVisible = true`。
  4. 设置 `searchQuery = ""` 与 `filter = .source(detail.source.id)`。
  5. 调用 `reload()` 刷新来源列表、标签、计数与当前来源的高亮列表。
  6. 确认 `highlights.contains(where: { $0.id == detail.id })`（防御性校验）；若不存在则返回 `false`。
  7. 设置 `selectedHighlightIDs = [detail.id]`。
  8. 若该来源满足本地文件检查条件（`source.kind == .pdf` 或非空 `filePath`），调用 `refreshLocalFileStatus(for: detail.source.id)`。
  9. 设置 `scrollRequest = HighlightScrollRequest(highlightID: detail.id)`，返回 `true`。
  10. 若查询抛错，设置 `bannerNotice = "定位高亮失败：\(error.localizedDescription)"` 并返回 `false`。

### 4.4 主窗口与列表视图层

- **`Sources/JustHighlightsUI/Views/MainWindowView.swift`**：
  - 在 `MainWindowContentView` 新增私有辅助方法 `applyPendingHighlightFocusIfNeeded()`：
    ```swift
    private func applyPendingHighlightFocusIfNeeded() {
        guard let request = appState.pendingHighlightFocus else { return }
        appState.consumePendingHighlightFocus(id: request.id)
        _ = vm.focusHighlight(id: request.highlightID)
    }
    ```
  - 在 `.onAppear` 中 `vm.reload()` 之后调用 `applyPendingHighlightFocusIfNeeded()`（覆盖主窗口已关闭、重新打开的场景）。
  - 新增 `.onChange(of: appState.pendingHighlightFocus)` 调用 `applyPendingHighlightFocusIfNeeded()`（覆盖主窗口已打开的场景）。
  - 说明：随后由 SwiftUI 触发的 `.onChange(of: vm.filter)` / `.onChange(of: vm.searchQuery)` 再次调用 `vm.reload()` 时，因目标高亮位于当前来源结果集中，`selectedHighlightIDs` 会保持 `[detail.id]` 不被裁掉。
- **`Sources/JustHighlightsUI/Views/HighlightListView.swift`**：
  - 使用 `ScrollViewReader` 包裹中间 `List`，列表项保留 `.tag(detail.id)` 并显式标注 `.id(detail.id)`。
  - 在 `List` 上挂载 `.onAppear`（覆盖从看板模式或空状态切换过来时）与 `.onChange(of: vm.scrollRequest)`（覆盖列表已挂载时），统一调用 `handlePendingScrollIfNeeded(using: scrollProxy)`：
    - 校验 `vm.scrollRequest` 非空，消费该请求；
    - 若 `vm.highlights` 包含目标 `highlightID`，通过 `DispatchQueue.main.async` 在下一主队列周期调用 `scrollProxy.scrollTo(request.highlightID, anchor: .center)`，确保 `List` / `NSTableView` 行视图已完成更新后再滚动。

---

## 5. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 主窗口已关闭，点击浮窗 | `AppState` 记录 `pendingHighlightFocus` 并打开主窗口；`MainWindowContentView.onAppear` 消费请求，切到该来源、展开详情栏、滚动并选中该高亮 |
| 主窗口已打开但被其他应用遮挡或最小化，点击浮窗 | `NSApp.activate` + `openWindow(id: "main")` 将主窗口唤起到最前；`.onChange(of: appState.pendingHighlightFocus)` 消费请求并定位选中 |
| 主窗口正停留在「全部高亮」「无批注」「PDF B」或某 `#tag` | 一律切换至新 highlight 所属来源视图，清空搜索词并选中新 highlight |
| 主窗口正处于看板模式且此前收起了右侧详情栏 | 自动退出看板切回列表模式，强制展开右侧详情栏，定位并选中新 highlight |
| 详情栏此前有尚未触发防抖保存的编辑内容 | `selectedHighlightIDs` 切换触发 `HighlightInspectorView.handleSelectionChange`，先 flush 旧编辑再加载新高亮详情 |
| 点击浮窗前该高亮已被删除 | `focusHighlight(id:)` 查库返回 `nil`，安全返回 `false`，不破坏当前筛选与选中状态，主窗口正常打开 |
| 连续两次静默快存后点击第二次浮窗 | 浮窗与 `activeOpenAction` 已更新为第二条高亮，`pendingHighlightFocus` 覆盖为最新请求，准确聚焦第二条 |
| 点击浮窗的「撤销」或「添加批注」按钮 | 仅执行撤销或打开快速批注窗口，不写入 `pendingHighlightFocus`，不打开主窗口 |

---

## 6. 测试与验证策略

### 6.1 单元测试

- **`Tests/JustHighlightsUITests/AppStateToastFocusTests.swift`**（新建）：
  - `openAndFocusHighlight` 会设置 `pendingHighlightFocus` 并触发 `onOpenMainWindow`。
  - `consumePendingHighlightFocus(id:)` 仅在 `request.id` 匹配时清空，传入旧 `UUID` 不会误清更新的请求。
  - `handleCaptureEvent(.saved(detail, mode: .silent))` 后调用 `toastController.performOpenAction()` 会关闭浮窗、写入对应 `detail.id` 的 `pendingHighlightFocus` 并调用 `onOpenMainWindow`；再次调用 `performOpenAction()` 不会重复触发。
  - 静默快存后调用 `toastController.performUndoAction()` 或 `toastController.performAnnotateAction()` 不会设置 `pendingHighlightFocus`，也不会调用 `onOpenMainWindow`。
- **`Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**（补充）：
  - 从「全部高亮」、其他来源（PDF B）、标签筛选、带搜索关键词状态调用 `focusHighlight(id:)`，断言 `filter == .source(targetSourceID)`、`searchQuery == ""`、`selectedHighlightIDs == [targetID]`、`primarySelectedHighlight?.id == targetID`、`isInspectorVisible == true`，且产生对应 `scrollRequest`。
  - 从「看板模式」且 `isInspectorVisible == false` 调用 `focusHighlight(id:)`，断言切回 `viewMode == .list`、`isInspectorVisible == true` 并选中目标高亮。
  - 消费 `scrollRequest`：匹配 ID 时清空，不匹配 ID 时保持不变。
  - 目标高亮不存在时 `focusHighlight(id:)` 返回 `false`，原有 `filter`、`searchQuery`、`viewMode`、`selectedHighlightIDs` 与 `scrollRequest` 保持不变。

### 6.2 构建与真机验证

- 运行 `swift test` 确认全部测试套通过。
- 运行 `./scripts/bundle-app.sh` 确认应用打包成功。
- 真机手动验证：主窗口关闭/后台/看板模式/停留在其他来源或搜索词时静默快存并点击浮窗，确认主窗口唤起、切至所属来源、展开右侧详情栏、滚动并选中新高亮；验证点击「撤销」「添加批注」不误触打开主窗口。
