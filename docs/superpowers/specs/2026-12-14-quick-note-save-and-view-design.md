# JustHighlights 快速批注弹窗「保存并查看」设计规格

- **日期**：2026-12-14
- **状态**：已确认设计，待规格复核
- **目标范围**：在快速批注弹窗（`QuickNotePanelController`，包含「捕获并批注 `⌥⇧N`」及「静默快存浮窗 → 添加批注」两个入口）中新增「保存并查看」按钮及快捷键 `⇧⌘↩`，点击或触发后保存当前高亮/批注/标签/来源标题，关闭弹窗，并打开/前置主窗口且聚焦选中该条高亮（与点击静默快存浮窗的行为保持一致）。

---

## 1. 背景与目标

目前用户在其他应用中通过「捕获并批注（`⌥⇧N`）」或从静默快存浮窗点击「添加批注」打开快速批注弹窗时，底部仅提供「取消」和「保存」两个按钮。保存后弹窗直接关闭，若用户希望立即回到主应用界面查看该条高亮及其同来源上下文（如整理笔记、合并高亮或导出），必须手动打开主窗口并重新查找定位。

与此同时，项目在 v1.5+ 已具备完整的「静默快存浮窗点击聚焦新高亮」管线（`AppState.openAndFocusHighlight(id:)` → `MainWindowContentView` → `LibraryViewModel.focusHighlight(id:)` → `HighlightListView` 自动滚动选中）。

### 核心目标

- **全入口统一体验**：无论通过「捕获并批注（`⌥⇧N`）」还是「静默快存浮窗 → 添加批注」打开快速批注弹窗，底部操作栏均提供统一的 **「保存并查看」** 按钮。
- **保存并直达聚焦**：点击「保存并查看」或按下 **`⇧⌘↩`** 时：
  1. 先提交当前正在输入中的文本与待入栈标签（与「保存」一致），关闭弹窗；
  2. 完成高亮的持久化（捕获并批注路径写入新高亮，静默快存后编辑路径更新已有高亮及可选来源重命名）并刷新库状态；
  3. 仅在高亮成功保存/更新后，调用现有 `AppState.openAndFocusHighlight(id:)` 打开或前置主窗口，清空搜索词、切换至所属来源视图、退出看板模式（若处于看板模式）、展开右侧详情栏、滚动并选中该条高亮。
- **既有行为零回归**：
  - 「保存」（主操作按钮，快捷键 `⌘↩`）仍只保存并关闭弹窗，不打断用户当前阅读，不打开主窗口；
  - 「取消」（`Esc` / 点击「取消」/ 关闭窗口按钮）仍直接放弃未保存草稿，不写库、不打开主窗口。
- **防重入与失败保护**：快速双击或连按快捷键最多提交一次；高亮入库/更新本身失败时不打开主窗口、不写入聚焦请求，仅展示错误提示。

---

## 2. 非目标

- 不修改 `MainWindowView`、`LibraryViewModel.focusHighlight(id:)`、`HighlightListView` 的既有聚焦与滚动逻辑（直接复用）。
- 不修改数据库 schema、`Storage` 层接口或 `CaptureCoordinator` 的捕获与提交流程。
- 不调整主窗口内点击编辑弹窗（`QuickEditHighlightSheet`）或菜单栏弹窗（`MenuBarView`）的交互。
- 不改变快速批注弹窗打开时默认聚焦「批注输入框」的行为，也不在打开主窗口后自动将键盘焦点移入右侧详情栏编辑框。

---

## 3. 架构与数据流

采用在 `QuickNotePanelController` 保存回调中传递显式意图枚举 `QuickNoteSaveMode` 的方式，保持浮窗控制器与 `AppState` 单向解耦，并复用现有聚焦请求链路：

```text
用户点击「保存并查看」或按下 ⇧⌘↩
  ↓
QuickNotePanelController.commitSave(mode: .saveAndOpen)
  ├─ guard !didFinish, let draft else { return }
  ├─ panel?.makeFirstResponder(nil)（确保提交 IME / TextField 正在编辑的内容）
  ├─ didFinish = true；draft.finalizedPayload()（提交待入栈 tagInput，整理来源标题）
  ├─ 清空 onSaveHandler / draft，orderOut 并释放弹窗 contentView
  └─ handler?(title, note, tags, .saveAndOpen)
       ├─ 入口 1（捕获并批注 .pendingNote）：AppState.commitPendingQuickNote(..., openAfterSave: true)
       │    ├─ coordinator.commitPendingCapture(...) → 返回保存后的 detail
       │    ├─ refreshLibraryState()
       │    └─ openAndFocusHighlight(id: detail.id)
       │         （若抛出 .sourceRenameFailed(detail:, underlying:)：高亮已入库，
       │           仍 refreshLibraryState() + openAndFocusHighlight(id: detail.id) + showNotice 错误）
       │         （若 saveCaptured 抛出其他错误：不刷新库、不打开主窗口，仅 showNotice 错误）
       │
       └─ 入口 2（静默快存浮窗 → 添加批注）：AppState.saveQuickNote(..., openAfterSave: true)
            ├─ repository.updateHighlight(...)
            ├─ 若来源标题变更，尝试 repository.renameSource(...)（独立 catch）
            ├─ refreshLibraryState()
            └─ openAndFocusHighlight(id: latest.id)
                 （若 renameSource 失败：高亮已更新，仍 refreshLibraryState() + openAndFocusHighlight + showNotice 错误）
                 （若 fetchHighlight / updateHighlight 失败：不刷新库、不打开主窗口，仅 showNotice 错误）
                      ↓
AppState.openAndFocusHighlight(id:)（既有管线，无需改动）
  ├─ pendingHighlightFocus = HighlightFocusRequest(highlightID: id)
  └─ onOpenMainWindow?() → NSApp.activate(ignoringOtherApps: true) + openWindow(id: "main")
       ↓
MainWindowContentView → LibraryViewModel.focusHighlight(id:) → HighlightListView
  └─ 切回列表模式（如有）→ 展开详情栏 → 清空搜索词 → 切至该来源 → 刷新并单选该高亮 → 居中滚动定位
```

---

## 4. 详细设计与改动边界

### 4.1 浮窗层：`Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`

- **新增保存意图枚举**：
  ```swift
  public enum QuickNoteSaveMode: Equatable, Sendable {
      case saveOnly
      case saveAndOpen
  }
  ```
- **更新保存回调签名**：
  - `onSaveHandler` 类型更新为 `((_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void)?`。
  - `present(for:availableTags:onSave:)` 与 `presentPendingCapture(_:initialSourceTitle:availableTags:onSave:)` 的 `onSave` 闭包同步带上 `_ mode: QuickNoteSaveMode`。
- **快捷键支持（`QuickNotePanel`）**：
  - 新增 `var onSaveAndOpenShortcut: (() -> Void)?`。
  - 在 `performKeyEquivalent(with event: NSEvent)` 中，保留 `Esc` 取消与 `⌘↩` 纯保存（`flags == .command`），新增 `⇧⌘↩` 触发保存并查看：
    ```swift
    if (event.keyCode == 36 || event.keyCode == 76) && flags == [.command, .shift] {
        makeFirstResponder(nil)
        onSaveAndOpenShortcut?()
        return true
    }
    ```
  - 并在 `presentDraft` 中将其绑定至 `self?.commitSave(mode: .saveAndOpen)`。
- **统一提交入口与可测试钩子**：
  - 将 `commitSave()` 泛化为 `commitSave(mode: QuickNoteSaveMode)`，逻辑保持原子：先检查 `!didFinish` 与 `draft`，调用 `panel?.makeFirstResponder(nil)`，置 `didFinish = true`，提取 `finalizedPayload()`，清理状态与关闭弹窗后执行 `handler?(payload.title, payload.note, payload.tags, mode)`。
  - 保留 `internal func performSaveAction()`（调用 `commitSave(mode: .saveOnly)`），新增 `internal func performSaveAndOpenAction()`（调用 `commitSave(mode: .saveAndOpen)`）。
- **界面与布局（`QuickNoteContentView`）**：
  - 面板尺寸 `QuickNotePanelController.panelSize` 与 `QuickNoteContentView` 固定 frame 从 `420 × 280` 调整为 **`460 × 280`**，为底部三按钮与快捷键提示提供充足留白。
  - 新增回调参数 `let onSaveAndOpen: () -> Void`。
  - `footerRow` 调整为：
    - 左侧提示：`Text("Esc 取消 · ⌘↩ 保存 · ⇧⌘↩ 查看")`（`11pt`、`.tertiary`）。
    - 右侧按钮顺序：`取消`（`.bordered`）→ `保存并查看`（`.bordered`，附 `.help("保存并在主窗口查看该高亮 (⇧⌘↩)")`）→ `保存`（`.borderedProminent`），均为 `.controlSize(.small)`。

### 4.2 应用状态层：`Sources/JustHighlightsUI/AppState.swift`

- **接线 `openQuickNote(for:)`**：
  ```swift
  quickNoteController.present(
      for: latestDetail,
      availableTags: availableTags
  ) { [weak self] title, note, tagNames, mode in
      self?.saveQuickNote(
          for: latestDetail,
          newTitle: title,
          note: note,
          tagNames: tagNames,
          openAfterSave: mode == .saveAndOpen
      )
  }
  ```
- **接线 `openQuickNote(forPendingCapture:)`**：
  ```swift
  quickNoteController.presentPendingCapture(
      payload,
      initialSourceTitle: initialSourceTitle,
      availableTags: availableTags
  ) { [weak self] title, note, tagNames, mode in
      self?.commitPendingQuickNote(
          payload: payload,
          initialSourceTitle: initialSourceTitle,
          newTitle: title,
          note: note,
          tagNames: tagNames,
          openAfterSave: mode == .saveAndOpen
      )
  }
  ```
- **更新 `saveQuickNote(...)`**：
  - 新增参数 `openAfterSave: Bool`。
  - 先执行 `fetchHighlight` 与 `updateHighlight`；若这一步抛错，进入外层 `catch` 弹出错误 Toast，不刷新、不打开主窗口。
  - 更新高亮成功后，若需要重命名来源，在独立 `do/catch` 中调用 `renameSource`，记录可能的 `renameError` 而不中断后续刷新与聚焦。
  - 调用 `refreshLibraryState()`；若 `openAfterSave` 为 `true`，调用 `openAndFocusHighlight(id: latest.id)`；若存在 `renameError`，调用 `toastController.showNotice(renameError.localizedDescription, isError: true)`。
- **更新 `commitPendingQuickNote(...)`**：
  - 新增参数 `openAfterSave: Bool`。
  - 成功路径：接收 `let saved = try await self.coordinator.commitPendingCapture(...)`，调用 `self.refreshLibraryState()`；若 `openAfterSave` 为 `true`，调用 `self.openAndFocusHighlight(id: saved.id)`。
  - `.sourceRenameFailed(let detail, _)` 路径：高亮已经入库，调用 `self.refreshLibraryState()`；若 `openAfterSave` 为 `true`，调用 `self.openAndFocusHighlight(id: detail.id)`；同时展示 `error.localizedDescription` 错误提示。
  - 其他错误路径（如 `saveCaptured` 失败）：不刷新库状态、不设置 `pendingHighlightFocus`、不打开主窗口，仅展示错误提示。

---

## 5. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 捕获并批注（`⌥⇧N`），编辑标题/批注/标签后点击「保存并查看」或按 `⇧⌘↩` | 提交待入栈标签并关闭弹窗，写入高亮与全部修改，刷新库状态，设置 `pendingHighlightFocus` 为新高亮 ID 并激活/打开主窗口聚焦选中 |
| 捕获并批注，点击「保存」或按 `⌘↩` | 正常落库并刷新库状态，不写入 `pendingHighlightFocus`，不打开主窗口 |
| 捕获并批注，点击「取消」/ 按 `Esc` / 关闭窗口 | 放弃草稿不落库，不刷新库状态，不写入 `pendingHighlightFocus`，不打开主窗口；之后再触发保存动作无效 |
| 静默快存浮窗 → 点击「添加批注」→ 编辑后点击「保存并查看」 | 更新批注/标签与可选来源标题，刷新库状态，设置 `pendingHighlightFocus` 为该高亮 ID 并打开主窗口聚焦选中 |
| 连续两次点击「保存并查看」或连按 `⇧⌘↩` | `didFinish` 守卫拦截第二次调用，只落库一次、只打开聚焦一次 |
| 连续触发两次「捕获并批注」后点「保存并查看」 | 仅保存并聚焦第二次捕获的高亮，第一次未保存草稿被丢弃 |
| 捕获并批注 `saveCaptured` 失败时点击「保存并查看」 | 数据库与 `libraryRevision` 不变，不设置 `pendingHighlightFocus`，不调用 `onOpenMainWindow`，仅弹出错误 Toast |
| 捕获并批注入库成功但 `renameSource` 失败时点击「保存并查看」 | 刷新库状态，设置 `pendingHighlightFocus` 指向已入库高亮并调用 `onOpenMainWindow`，同时弹出重命名失败错误 Toast |
| 静默快存后编辑更新成功但 `renameSource` 失败时点击「保存并查看」 | 刷新库状态，设置 `pendingHighlightFocus` 并调用 `onOpenMainWindow`，同时弹出重命名失败错误 Toast |
| 主窗口处于已关闭 / 后台 / 最小化 / 看板模式 / 其他来源 / 带搜索词 / 收起详情栏状态 | 由现有 `openAndFocusHighlight → MainWindowContentView → LibraryViewModel.focusHighlight` 统一拉起窗口、切至来源列表、展开详情栏、选中并滚动定位 |

---

## 6. 测试与验证策略

### 6.1 单元测试

在 `Tests/JustHighlightsUITests/QuickNoteCancelTests.swift`（或拆分为清晰的测试方法）中新增以下测试，遵循 TDD 先红后绿流程：

1. **捕获并批注「保存并查看」主流程**：编辑来源标题、批注、标签及未提交 `tagInput`，调用 `performSaveAndOpenAction()` + `waitForPendingCaptureCommit()`，断言落库内容完整、`libraryRevision` 递增、`pendingHighlightFocus?.highlightID == saved.id`、`onOpenMainWindow` 仅触发 1 次；重复调用 `performSaveAndOpenAction()` 为安全 no-op。
2. **捕获并批注「普通保存」与「取消」隔离性**：断言调用 `performSaveAction()` 与 `dismiss()` 均不设置 `pendingHighlightFocus`，且 `onOpenMainWindow` 调用次数为 `0`。
3. **静默快存浮窗 → 添加批注 → 「保存并查看」**：触发静默快存 → `toastController.performAnnotateAction()` → 修改批注/标签/来源标题 → `performSaveAndOpenAction()`，断言数据库更新完成、`pendingHighlightFocus?.highlightID == detail.id` 且 `onOpenMainWindow` 触发 1 次；普通保存则不打开主窗口。
4. **`saveCaptured` 失败不打开主窗口**：注入保存失败的 repository，调用 `performSaveAndOpenAction()`，断言 `pendingHighlightFocus == nil`、`onOpenMainWindow` 未被调用，且弹出错误 Toast。
5. **`renameSource` 失败但高亮已保存仍打开聚焦**：分别验证捕获并批注路径（`PendingCaptureCommitError.sourceRenameFailed`）和静默快存后批注路径（`saveQuickNote` 中 `renameSource` 失败），断言均刷新库状态、设置 `pendingHighlightFocus` 指向该高亮、调用 `onOpenMainWindow` 且弹出错误 Toast。
6. **端到端聚焦状态联动**：将 `AppState.pendingHighlightFocus` 交由 `LibraryViewModel.focusHighlight(id:)` 消费（预设看板模式 + 其他来源 + 非空搜索词 + 收起详情栏），断言切回列表模式、清空搜索词、切至新来源、展开详情栏、仅选中新保存高亮且生成对应 `scrollRequest`。

### 6.2 构建与真机验证

- 运行 `swift test` 确认全部测试通过。
- 运行 `./scripts/bundle-app.sh` 确认应用打包成功。
- 真机手动验证：
  - 确认弹窗底栏按钮排布、文案与 460pt 宽度视觉协调无截断；
  - 分别测试点击「保存并查看」与按 `⇧⌘↩` 在主窗口关闭、后台、看板模式、搜索过滤状态下的聚焦与选中效果；
  - 验证点击「保存」/`⌘↩` 与「取消」/`Esc` 仍保持原有行为且不弹起主窗口；
  - 验证静默快存浮窗点「添加批注」后点击「保存并查看」同样正常工作。
