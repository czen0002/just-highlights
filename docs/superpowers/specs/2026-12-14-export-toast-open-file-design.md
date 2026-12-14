# JustHighlights 导出 Markdown 浮窗点击打开文件设计规格

- **日期**：2026-12-14
- **状态**：待评审
- **目标范围**：在主窗口执行 Markdown 导出（单来源导出或导出全部来源）并在屏幕右上角弹出成功提示浮窗后，支持点击该浮窗直接打开导出结果：单文件导出（含批量导出仅 1 个来源）使用 macOS 系统默认关联的 `.md` 应用打开该 Markdown 文件，多文件批量导出则在 Finder 中打开导出目标文件夹。

---

## 1. 背景与目标

当前用户在主窗口（工具栏「Export MD」按钮或侧边栏来源右键菜单）导出 Markdown 后，右上角仅弹出一个纯静态的 `ToastNoticeView`（如 `已导出 Book.md` 或 `已导出 3 个 Markdown 文件`），2.5 秒后自动消失，点击无响应。用户若想立即查看导出的 Markdown 文档，只能手动切到 Finder 找到刚保存的文件再双击打开。

### 核心目标

- **单文件直达系统默认 Markdown 应用**：
  - 单来源导出成功后，点击右上角导出提示浮窗，关闭浮窗并调用系统默认应用打开该 `.md` 文件（通过 `NSWorkspace.shared.open(_:)` 遵循系统对 `.md` 的默认打开方式设置）。
  - 通过「导出全部来源」批量导出时，若实际仅导出了 1 个 `.md` 文件，点击浮窗同样直接用系统默认应用打开该 `.md` 文件。
- **多文件直达目标文件夹**：
  - 通过「导出全部来源」导出了 2 个及以上 `.md` 文件时，点击浮窗关闭浮窗并在 Finder 中打开目标导出文件夹（`NSWorkspace.shared.open(directoryURL)`）。
- **明确而克制的视觉提示**：
  - 可点击的导出成功浮窗在原有主文案下方增加一行 11pt 浅灰色副标题（单文件显示 `点击打开文件`，多文件显示 `点击打开文件夹`），**不在右侧添加箭头图标**。
  - 鼠标悬停时边框由 `0.12` 提亮至 `0.24`、显示按压态反馈与原生 tooltip，并暂停自动消失倒计时。
  - 依赖 `FirstMouseHostingView` 与非激活浮窗机制，单次点击即可直接响应，无需先激活应用窗口。
- **更从容的 3.5 秒停留时长**：
  - 导出成功的可点击浮窗默认自动消失时长为 **3.5 秒**（鼠标移入暂停，移出后按 3.5 秒重新倒计时）；其他普通通知和错误提示维持原有 **2.5 秒**。
- **安全与隔离**：
  - 点击动作具备一次性幂等保护（先关闭浮窗并清空回调闭包，再执行打开动作，防快速双击重复拉起外部应用）。
  - 导出失败、无来源可导出及其他非导出通知保持不可点击，且新浮窗出现时立即清空旧浮窗残留的点击回调。

---

## 2. 非目标

- 不提供在应用内自定义 Markdown 编辑器偏好的设置项（完全遵循 macOS 系统为 `.md` 文件配置的默认应用）。
- 不在导出浮窗上增加右侧箭头图标或「打开 / 在 Finder 中显示」等独立按钮。
- 不改变静默快存浮窗（`ToastSavedView`）、快速批注浮窗或非导出普通提示浮窗（如「未检测到选中文本」「该高亮已保存」「已更新本地文件路径」）的视觉与交互行为。
- 不修改 Markdown 导出格式、`ExportService` 写盘逻辑或数据库 schema。

---

## 3. 架构与数据流

在 `LibraryViewModel` 中引入结构化通知模型 `LibraryBannerNotice`（保持 `bannerNotice: String?` 兼容），并扩展 `ToastPanelController.showNotice(...)` 以支持可选副标题、自定义自动消失时长与整卡点击回调：

```text
用户触发 Markdown 导出（主窗口工具栏 Export MD / 侧边栏右键导出）
  ↓
LibraryViewModel.exportSource(_:to:) / exportAllSources(to:)
  ├─ 单来源导出成功
  │    → pendingNotice(message: "已导出 <file>.md", subtitle: "点击打开文件", isError: false, duration: 3.5s, openTarget: .file(fileURL))
  ├─ 批量导出 1 个文件
  │    → pendingNotice(message: "已导出 1 个 Markdown 文件", subtitle: "点击打开文件", isError: false, duration: 3.5s, openTarget: .file(exportedURLs[0]))
  ├─ 批量导出 >= 2 个文件
  │    → pendingNotice(message: "已导出 N 个 Markdown 文件", subtitle: "点击打开文件夹", isError: false, duration: 3.5s, openTarget: .directory(directoryURL))
  ├─ 批量导出 0 个来源 → 普通不可点击提示（"当前没有可导出的来源", isError: true, 2.5s）
  └─ 导出异常 → 普通不可点击错误提示（"导出失败：...", isError: true, 2.5s）
       ↓
MainWindowContentView（.onAppear 与 .onChange(of: vm.pendingNotice) 双入口）
  ├─ 消费 vm.consumePendingNotice(id: notice.id)
  └─ 调用 appState.toastController.showNotice(
         notice.message,
         isError: notice.isError,
         subtitle: notice.subtitle,
         autoDismissDuration: notice.autoDismissDuration,
         onTap: notice.openTarget.map { target in { vm.openExportedTarget(target) } }
     )
       ↓
用户点击右上角导出提示浮窗
  ↓
ToastPanelController.performOpenAction()
  ├─ dismiss()（关闭浮窗并清空 activeOpenAction，防重复触发）
  └─ onTap() → vm.openExportedTarget(target)
       ├─ FileManager 校验文件/文件夹仍存在且类型匹配
       │    ├─ 不存在 → 弹出错误提示（"无法打开导出文件：文件不存在" / "无法打开导出文件夹：文件夹不存在"）
       │    └─ 存在 → onOpenURL(target.url)（生产环境为 NSWorkspace.shared.open(url)）
       └─ 交由 macOS 默认 .md 应用或 Finder 打开目标
```

---

## 4. 详细设计与改动边界

### 4.1 浮窗层：`Sources/JustHighlightsUI/Panels/ToastPanelController.swift`

- **新增导出浮窗停留时长常量**：
  ```swift
  public static let autoDismissDuration: TimeInterval = 2.5
  public static let exportNoticeAutoDismissDuration: TimeInterval = 3.5
  ```
- **跟踪当前浮窗生效的停留时长**：
  - 新增 `internal private(set) var activeAutoDismissDuration: TimeInterval = ToastPanelController.autoDismissDuration`。
  - 在 `present(rootView:token:autoDismissDuration:)` 入口处（`guard NSApp != nil` 之前）更新 `activeAutoDismissDuration = autoDismissDuration`，确保无 AppKit 窗口服务的单元测试也能直接校验生效时长。
  - `scheduleAutoDismiss(for:)` 统一读取 `activeAutoDismissDuration`，从而保证鼠标移入悬停暂停、移出后继续按 3.5 秒（或普通浮窗 2.5 秒）重新计时。
  - `showSaved(...)` 显式使用 `Self.autoDismissDuration`（2.5 秒）。
- **扩展 `showNotice` 签名（向后兼容）**：
  ```swift
  public func showNotice(
      _ message: String,
      isError: Bool,
      subtitle: String? = nil,
      autoDismissDuration: TimeInterval? = nil,
      onTap: (() -> Void)? = nil
  )
  ```
  - 调用 `clearActiveActions()` 清除此前浮窗的动作闭包；当 `let onTap` 存在时设置 `activeOpenAction = onTap`，点击卡片统一经 `performOpenAction()` 执行（先 `dismiss()` 清空状态再调用闭包，防双击重复打开）。
  - 保留原有调用方式 `showNotice(message, isError: isError)` 无需任何修改。
- **更新 `ToastNoticeView`**：
  - 新增参数：`subtitle: String?`、`onTap: (() -> Void)?`。
  - 内容区布局：
    - 左侧保持原状态图标（`checkmark.circle.fill` / `exclamationmark.triangle.fill`，15pt）。
    - 中间改为 `VStack(alignment: .leading, spacing: 2)`：主文案 `Text(message)`（13pt `.medium`，最多 2 行）；当 `subtitle` 非空时在下方显示 `Text(subtitle)`（11pt，`.secondary`，单行尾截断）。
    - 右侧仅保留 `Spacer(minLength: 0)`，**不添加任何箭头图标**。
  - 交互分层：
    - 当 `let onTap` 非空时，采用与 `ToastSavedView` 一致的 `ZStack` 双层结构：底层为铺满卡片的 `Button(action: onTap) { Color.clear }` + `ToastCardButtonStyle(isHovered: isHovered)`（提供圆角 `.regularMaterial`、按压态与悬停边框提亮）并附加 `.help(subtitle ?? message)`；上层内容设置 `.allowsHitTesting(false)` 以确保整卡点击穿透且 `NSHostingView.fittingSize` 计算高度准确；外层 `.onHover` 同步更新 `isHovered` 与 `onHoverChanged`。
    - 当 `onTap == nil` 时，保持原静态无按钮视图，外观和行为与此前完全一致。

### 4.2 视图模型层：`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`

- **新增导出打开目标与结构化通知类型**：
  ```swift
  public enum ExportOpenTarget: Equatable, Sendable {
      case file(URL)
      case directory(URL)

      public var url: URL {
          switch self {
          case .file(let url), .directory(let url):
              return url
          }
      }
  }

  public struct LibraryBannerNotice: Equatable, Sendable {
      public let id: UUID
      public let message: String
      public let subtitle: String?
      public let isError: Bool
      public let autoDismissDuration: TimeInterval?
      public let openTarget: ExportOpenTarget?

      public init(
          id: UUID = UUID(),
          message: String,
          subtitle: String? = nil,
          isError: Bool,
          autoDismissDuration: TimeInterval? = nil,
          openTarget: ExportOpenTarget? = nil
      ) {
          self.id = id
          self.message = message
          self.subtitle = subtitle
          self.isError = isError
          self.autoDismissDuration = autoDismissDuration
          self.openTarget = openTarget
      }
  }
  ```
- **状态属性与向后兼容**：
  - 新增 `@Published public private(set) var pendingNotice: LibraryBannerNotice?`。
  - 保留 `public var bannerNotice: String?` 作为基于 `pendingNotice` 的读写兼容属性：
    - `get` 返回 `pendingNotice?.message`；
    - `set` 为非空字符串时构造普通 `LibraryBannerNotice(message: newValue, isError: Self.isErrorNotice(newValue))`，为 `nil` 时清空 `pendingNotice`。
  - 提供 `internal static func isErrorNotice(_ notice: String) -> Bool`（规则沿用 `!(notice.hasPrefix("已导出") || notice.hasPrefix("已更新"))`），`MainWindowContentView.isErrorNotice(_:)` 委托给该方法以保持既有测试兼容。
  - 新增 `public func consumePendingNotice(id noticeID: UUID)`：仅当 `pendingNotice?.id == noticeID` 时将其置为 `nil`，避免误清后到达的新通知；`dismissBanner()` 仍直接将 `pendingNotice` 置为 `nil`。
- **更新导出方法**：
  - `exportSource(_ sourceID: UUID, to fileURL: URL)` 成功时设置：
    ```swift
    pendingNotice = LibraryBannerNotice(
        message: "已导出 \(fileURL.lastPathComponent)",
        subtitle: "点击打开文件",
        isError: false,
        autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
        openTarget: .file(fileURL)
    )
    ```
  - `exportAllSources(to directoryURL: URL)`：
    - `exportedURLs.isEmpty`：`bannerNotice = "当前没有可导出的来源"`（非可点击、`isError: true`、默认 2.5 秒）。
    - `exportedURLs.count == 1`：
      ```swift
      pendingNotice = LibraryBannerNotice(
          message: "已导出 1 个 Markdown 文件",
          subtitle: "点击打开文件",
          isError: false,
          autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
          openTarget: .file(exportedURLs[0])
      )
      ```
    - `exportedURLs.count > 1`：
      ```swift
      pendingNotice = LibraryBannerNotice(
          message: "已导出 \(exportedURLs.count) 个 Markdown 文件",
          subtitle: "点击打开文件夹",
          isError: false,
          autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
          openTarget: .directory(directoryURL)
      )
      ```
  - 两个导出方法的 `catch` 分支保持 `bannerNotice = "导出失败：\(error.localizedDescription)"`（不可点击错误提示、默认 2.5 秒）。
- **新增打开导出目标方法**：
  ```swift
  @discardableResult
  public func openExportedTarget(_ target: ExportOpenTarget) -> Bool
  ```
  - 使用 `FileManager.default.fileExists(atPath: target.url.path(percentEncoded: false), isDirectory: &isDirectory)` 校验：
    - `.file(let url)`：要求 `exists && !isDirectory.boolValue`；满足则调用 `onOpenURL(url)` 返回 `true`，否则设置错误通知 `"无法打开导出文件：文件不存在"` 并返回 `false`。
    - `.directory(let url)`：要求 `exists && isDirectory.boolValue`；满足则调用 `onOpenURL(url)` 返回 `true`，否则设置错误通知 `"无法打开导出文件夹：文件夹不存在"` 并返回 `false`。

### 4.3 主窗口视图层：`Sources/JustHighlightsUI/Views/MainWindowView.swift`

- 将 `.onAppear` 和 `.onChange(of: vm.bannerNotice)` 切换为转发 `vm.pendingNotice`（`.onChange(of: vm.pendingNotice)`），通过辅助方法 `forwardPendingNoticeIfNeeded(_ notice: LibraryBannerNotice?)`：
  ```swift
  private func forwardPendingNoticeIfNeeded(_ notice: LibraryBannerNotice?) {
      guard let notice else { return }
      vm.consumePendingNotice(id: notice.id)
      let onTap: (() -> Void)? = notice.openTarget.map { target in
          {
              _ = vm.openExportedTarget(target)
          }
      }
      appState.toastController.showNotice(
          notice.message,
          isError: notice.isError,
          subtitle: notice.subtitle,
          autoDismissDuration: notice.autoDismissDuration,
          onTap: onTap
      )
  }
  ```
- 保留 `internal static func isErrorNotice(_ notice: String) -> Bool` 委托至 `LibraryViewModel.isErrorNotice(_:)`，确保既有测试稳定通过。

---

## 5. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 在某来源视图点击「Export MD」或侧边栏右键导出单个来源 | 弹出 `已导出 <文件名>.md` + 副标题 `点击打开文件`（无箭头），停留 3.5 秒；点击后关闭浮窗并用系统默认 `.md` 应用打开该文件 |
| 处于「全部高亮 / 无批注 / 标签」视图点击「Export MD」，库内仅有 1 个来源 | 弹出 `已导出 1 个 Markdown 文件` + 副标题 `点击打开文件`（无箭头），停留 3.5 秒；点击后关闭浮窗并用系统默认 `.md` 应用打开该唯一 `.md` 文件 |
| 处于「全部高亮 / 无批注 / 标签」视图点击「Export MD」，库内有 2 个及以上来源 | 弹出 `已导出 N 个 Markdown 文件` + 副标题 `点击打开文件夹`（无箭头），停留 3.5 秒；点击后关闭浮窗并在 Finder 中打开目标导出文件夹 |
| 连续两次导出同一个文件名（覆盖写入） | `LibraryBannerNotice.id` 为每次新建的 `UUID`，两次均可靠触发 `.onChange(of: vm.pendingNotice)` 并重新弹出 3.5 秒浮窗 |
| 快速双击导出浮窗 | 首次 `performOpenAction()` 立即关闭浮窗并清空 `activeOpenAction`，第二次点击为安全 no-op，不重复打开应用或 Finder |
| 鼠标悬停在导出浮窗上超过 3.5 秒后移开 | 悬停期间不关闭且边框提亮；移开后按 3.5 秒重新倒计时自动关闭 |
| 导出浮窗尚未消失时触发其他普通提示或静默快存浮窗 | 新浮窗覆盖旧浮窗，`clearActiveActions()` 清除旧的打开回调，`activeAutoDismissDuration` 更新为新浮窗对应时长（2.5 秒） |
| 导出完成后在点击浮窗前手动删除/移走了导出的 `.md` 文件或文件夹 | `openExportedTarget` 校验失败，不调用 `onOpenURL`，弹出错误提示「无法打开导出文件：文件不存在」或「无法打开导出文件夹：文件夹不存在」 |
| 库中无来源可导出，或磁盘权限不足导致导出失败 | 弹出普通错误提示（2.5 秒，无副标题，不可点击），点击无副作用 |

---

## 6. 测试与验证策略

### 6.1 单元测试

- **`Tests/JustHighlightsUITests/ExportToastOpenTests.swift`**（新建）：
  - **浮窗层（`ToastPanelController`）**：
    - `showNotice` 传入 `onTap` 与 `autoDismissDuration: 3.5` 时：`activeAutoDismissDuration == 3.5`；调用 `performOpenAction()` 触发一次 `onTap`，再次调用为 no-op。
    - 后续调用普通 `showNotice("普通提示", isError: false)` 会恢复 `activeAutoDismissDuration == 2.5` 且清除旧 `onTap`。
    - 后续调用 `showSaved(...)` 也会恢复 `activeAutoDismissDuration == 2.5`。
    - 不可点击的普通通知调用 `performOpenAction()` 无副作用。
  - **视图模型层（`LibraryViewModel`）**：
    - 单来源导出：`pendingNotice` 包含 `message == "已导出 single.md"`、`subtitle == "点击打开文件"`、`isError == false`、`autoDismissDuration == 3.5`、`openTarget == .file(singleFile)`；调用 `openExportedTarget` 返回 `true` 且 `onOpenURL` 收到 `singleFile`。
    - 批量导出 1 个来源：`pendingNotice` 包含 `message == "已导出 1 个 Markdown 文件"`、`subtitle == "点击打开文件"`、`autoDismissDuration == 3.5`、`openTarget == .file(exportedFile)`；调用 `openExportedTarget` 将该 `.md` 文件 URL 传给 `onOpenURL`。
    - 批量导出多个来源（如 2 个）：`pendingNotice` 包含 `message == "已导出 2 个 Markdown 文件"`、`subtitle == "点击打开文件夹"`、`autoDismissDuration == 3.5`、`openTarget == .directory(batchDir)`；调用 `openExportedTarget` 将 `batchDir` 传给 `onOpenURL`。
    - 批量导出 0 个来源与导出失败：`openTarget == nil`、`subtitle == nil`、`isError == true`、`autoDismissDuration == nil`。
    - `openExportedTarget` 在文件或目录已被删除时返回 `false`、不触发 `onOpenURL`，并产生对应错误提示。
    - `consumePendingNotice(id:)` 仅消费匹配 ID 的通知，不误清更新的通知。
- **既有测试回归**：
  - `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`、`Tests/JustHighlightsUITests/PDFFileTrackingUITests.swift`、`Tests/JustHighlightsUITests/AppStateToastFocusTests.swift` 全部保持通过，无需破坏性修改。

### 6.2 构建与真机验证

- 运行 `swift test` 确认全部测试通过。
- 运行 `./scripts/bundle-app.sh` 确认应用打包成功。
- 真机手动验证：
  - 单来源导出（工具栏与侧边栏右键）→ 核对右上角浮窗显示「已导出 xxx.md」与下方「点击打开文件」（无右侧箭头）、悬停边框微亮且暂停倒计时、不悬停约 3.5 秒后自动消失、单击后直接由系统默认 `.md` 应用打开该文件；
  - 批量导出 1 个来源 → 单击浮窗直接打开该 `.md` 文件；
  - 批量导出多个来源 → 副标题为「点击打开文件夹」，单击后在 Finder 中打开目标导出目录。
