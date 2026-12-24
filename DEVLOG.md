# JustHighlights 开发日志（DevLog）

---

## v1.0 开发总结（2026-12-07 ～ 2026-12-08）

### 一、项目概览与交付成果

**JustHighlights** 是一款本地优先、轻量级的原生 macOS 阅读高亮与笔记软件（目标平台 macOS 14.0 Sonoma+，非沙盒独立分发，面向先自用、后开源）。

* **架构形态**：5 层单向依赖的纯 SwiftPM 工程 + 薄 `@main` 入口
  * `JustHighlightsApp` → `JustHighlightsUI` → `CaptureCoordinator` →（`CaptureEngine`、`Storage`）→ `CoreModel`（仅依赖 `Foundation`）
* **代码规模**：30 个 Swift 业务源文件、9 个 Swift Testing 测试文件、1 个本地化 MIT 依赖包（`Packages/KeyboardShortcuts`）、应用打包脚本与 `Info.plist`
* **最终验证状态（`main` 分支 `7d482c6`）**：
  * 全套 `swift test`（`-Xswiftc -strict-concurrency=complete`）：**99 / 99 全部通过**（`CoreModelTests` 19、`StorageTests` 23、`CaptureEngineTests` 22、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 17），**零项目 Swift 编译警告**。
  * 应用打包：`./scripts/bundle-app.sh` 产出 `build/JustHighlights.app`，包含全部 SwiftPM 资源包并通过 `codesign --verify --deep --strict`。
  * 真机实测：已在 macOS 本机完成 Chrome / Safari / Firefox 划词捕获、来源归并、主窗口与看板交互验证。

---

### 二、需求探索与设计演进

1. **技术路线确定**：
   * 评估了 macOS 跨应用划词截取的三种机制（Accessibility API、模拟 `⌘+C` + 剪贴板备份还原、`NSServices`）。因采用非 Mac App Store 独立分发路线，无需受 App Sandbox 限制，最终选择 **AX 优先 + `.maskCommand` 隔离模拟 `⌘+C` 兜底 + 无痕剪贴板还原** 的最佳实践。
   * 对比了「原生 Swift 三栏主窗口 + 菜单栏常驻」「Tauri + 原生桥接」「纯 Spotlight 式浮窗」3 套方案，选定 **原生 Swift + SwiftUI + AppKit + SQLite（GRDB + FTS5）**。
2. **核心交互与特色功能**：
   * **双模式快捷捕获**：`⌥⇧H` 静默快存 + 右上角 2.5 秒不抢焦点 Toast（悬停暂停，提供「添加批注」和「撤销」）；`⌥⇧N` 捕获并弹出批注/标签浮窗（`⌘+Enter` 保存、`Esc` 保留正文关闭）。
   * **原生三栏主窗口（`NavigationSplitView`）**：左栏按来源（网页/PDF）聚合 + 全部时间流/无批注/标签；中栏卡片流 + 实时中英文全文搜索 + `Export MD`；右栏可折叠详情编辑区（支持 `Copy Markdown`、`Open Source`、`Reveal in Finder`）。
   * **聚焦看板模式（`⌘2`）**：设计阶段新增的高频阅读整理交互——一键自动折叠左右栏、切换为多列自适应卡片网格，支持**同来源卡片拖拽叠放合并**（以空行 `\n\n` 衔接、合并批注与标签并集）并接入原生 `UndoManager` 实现 `⌘Z` / `⇧⌘Z` 事务级无损撤销，双击卡片就地编辑。
   * **本地优先存储与导出**：`~/Library/Application Support/JustHighlights/library.sqlite`（WAL + 外键 + FTS5 `trigram` + `<3` 字 `LIKE` 回退），支持单条 Markdown 引用复制与带 YAML Frontmatter 的整来源/全量 `.md` 文件导出。
3. **沉淀的设计与计划文档**：
   * 设计规格书：`docs/superpowers/specs/2026-12-07-justhighlights-v1-design.md`
   * 实现计划（11 个可独立测试的 Task）：`docs/superpowers/plans/2026-12-07-justhighlights-v1.md`

---

### 三、开发流程与工程治理

为保证代码质量与上下文清晰，开发前制定了项目级流程规范（`.agents/rules/rules.md`）并全程严格执行：

1. **隔离开发**：创建隔离 worktree `.worktrees/v1-implementation` 与独立分支 `feat/v1-implementation`，不直接在 `main` 上写实现代码。
2. **严格串行（Task 1 → 11）**：禁止并行开发，按依赖层级自底向上逐个 Task 推进，每完成并审查通过一个 Task 即暂停汇报、确认后再进入下一个。
3. **单 Task 双独立 Subagent 闭环**：
   * 每个 Task 由全新 **Implementer**（`inherit`）按 TDD 编写代码与测试并提交；
   * 打包完整 diff 后，由全新 **Task Reviewer**（`inherit`）独立核验「规格符合度」与「代码质量」；
   * 发现问题打回原 Implementer 修复，再由独立 **Re-Reviewer** 复核。
4. **双模型交叉全局审查**：11 个 Task 全部完工后，先后由 **`inherit`（Gemini 4 Neon High）** 与 **`pro`** 两个独立审查者对整条分支做盲审交叉检查，合并全部高优问题进入一次性修复波次并独立复核，最后快进合并回 `main`、主目录全量复测并清理临时 worktree。

---

### 四、实现里程碑与提交时间线

| 阶段 | Commit | 时间 | 内容摘要 | 测试累计 |
| :--- | :--- | :--- | :--- | :---: |
| 仓库与文档 | `94d6929` `378ca30` `a011b45` `47547f2` | 12-07 17:34–21:06 | 初始化仓库、提交 v1 设计规格书、实现计划与 `.gitignore`（含 `.worktrees/`） | — |
| **Task 1** (`CoreModel`) | `795ccb6` | 12-07 21:17 | 搭建 SwiftPM 脚手架、核心领域实体、`PDFTextCleaner`（CRLF/连字符/中英文混排换行清洗）、`URLNormalizer` | 9 |
| **Task 2** (`CoreModel`) | `e99a281` | 12-07 21:55 | 实现 `HighlightMerger`（拖拽定向 & 多选时间序合并）与 `MarkdownExporter`（单条引用、YAML Frontmatter、APFS 安全防重名） | 18 |
| **Task 3** (`Storage`) | `e66fdd4` | 12-07 22:13 | 接入 `GRDB.swift` 6.29.3，实现 WAL/外键 5 表迁移、同 `canonicalKey` 来源自动归并、`HighlightRepository` CRUD 与同事务 FTS 同步 | 24 |
| **Task 4** (`Storage`) | `63118a4` | 12-07 22:26 | 实现 `SearchQueryBuilder`：FTS5 `trigram` 安全引号转义 + `<3` 字符 `LIKE` 回退 | 32 |
| **Task 5** (`Storage`) | `02c36d0` | 12-07 22:40 | 实现单事务合并、FK 安全无损快照 Undo 还原与 `ExportService` 磁盘批量导出 | 39 |
| **Task 6** (`CaptureEngine`) | `c27666e` | 12-07 22:52 | 实现 `AccessibilityClient`、`PasteboardClient`、`KeyEventPoster` 与双通道 `TextExtractor`（AX 优先 + `.maskCommand` 隔离模拟复制 + `defer` 无痕剪贴板还原） | 48 |
| **Task 7** (`CaptureEngine`) | `ff67066` `7a72f2b` | 12-07 23:12–23:16 | 本地化精简引入 `KeyboardShortcuts` 2.4.0；实现 Safari / Chromium 系 / Firefox / PDF 阅读器 / 通用来源适配器、`SourceResolver` 与 `HotkeyService` | 59 |
| **Task 8** (`CaptureCoordinator`) | `5c4deaf` | 12-07 23:28 | 实现 `CaptureCoordinator`（权限拦截、PDF 清洗联动、3 秒防重、撤销清理）与 `AppSettings` | 75 |
| **Task 9** (`JustHighlightsUI`) | `5d082c3` `02cdb1d` | 12-07 23:43–23:51 | 实现 `AppState`、不抢焦点 Toast、快捷批注浮窗、菜单栏、设置页、2 步权限引导与 `JustHighlightsApp`；第 1 轮审查修复 3 个运行时问题 | 75 |
| **Task 10** (`JustHighlightsUI`) | `8e9b499` `0d66490` | 12-08 09:16–09:23 | 实现三栏 `NavigationSplitView` 主窗口、列表模式、右侧详情编辑区与 `LibraryViewModel`；第 1 轮审查修复 `MainWindowSession` `@StateObject` 生命周期分裂 | 87 |
| **Task 11** (`Board & Bundle`) | `8c71353` | 12-08 09:33 | 实现聚焦看板 `BoardGridView`、拖拽合并与 `UndoManager`、双击编辑 Sheet、`Info.plist`、`scripts/bundle-app.sh` 与 `README.md` | 89 |
| **全局审查修复波次** | `2224a1e` | 12-08 10:11 | 一次性修复双模型（`inherit` + `pro`）盲审发现的 1 Critical + 7 Important + 2 项润色，经独立 Re-Reviewer 10/10 复核通过 | 96 |
| **真机实测迭代** | `7d482c6` | 12-08 13:32 | 统一浏览器来源展示为 `"Web Browser"`（兼容旧库记录），强化 Firefox URL 提取（`AXWebArea.AXURL` + 三级优先窗口 BFS + 无协议头 URL 识别） | 99 |

---

### 五、关键技术裁定与环境踩坑记录

本机仅安装 **Apple Command Line Tools（Swift 6.4.2，无 `Xcode.app`）**，开发过程中解决了 3 个极具参考价值的纯 CLT 工具链坑：

1. **Swift Testing 宏插件查找（Task 1）**：CLT 6.4.2 下 `swiftbuild` 编译 `import Testing` 目标时未自动传递 `TestingMacros` 插件目录。在 `Package.swift` 中为测试目标加入带条件守卫的 `testSwiftSettings`（仅在非 Xcode `.app` 的 CLT 环境下启用 `-plugin-path /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`），不影响库产物与 Xcode 打开工程。
2. **CLT 默认 `MacOSX27.2.sdk` 缺少 `SwiftUIMacros`（Task 7）**：`MacOSX27.2.sdk` 将 SwiftUI `@State` 改为依赖未随 CLT 分发的 `SwiftUIMacros.StateMacro`。改用同目录自带的 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` 后 SwiftUI 全量目标编译通过，并已写入 `scripts/bundle-app.sh` 自动检测逻辑。
3. **`KeyboardShortcuts` 2.4.0 的 `#Preview` 宏依赖（Task 7 — Ruling 4）**：上游 `Recorder.swift:172-185` 的 3 处 `#Preview` 依赖 Xcode 专属的 `PreviewsMacros` 插件。采取最小改动方案：将 MIT 协议的 `KeyboardShortcuts` 2.4.0（约 168 KB，保留完整 `license`）精简本地化到 `Packages/KeyboardShortcuts/`，仅移除该 3 处 `#Preview` 并对齐 `swift-tools-version: 5.10`。同时在 `scripts/bundle-app.sh` 中将 `GRDB_GRDB.bundle` 与 `KeyboardShortcuts_KeyboardShortcuts.bundle` 复制到 `JustHighlights.app/Contents/Resources/`，确保打包运行 `Bundle.module` 零崩溃。

---

### 六、审查与真机实测捕获的高价值问题回顾

双独立审查机制与真机实测总共提前拦截了 **13 个真实运行时/体验缺陷**：

* **单 Task 审查阶段（4 项）**：
  * 引导窗 `orderOut` 未解绑 `contentView` 且无 `windowWillClose` 代理，导致 1 秒 `AXIsProcessTrusted()` 轮询任务关闭后仍永久泄漏；
  * `QuickNotePanel` 在 `performKeyEquivalent` 无条件截获 `Esc`，导致中文输入法候选窗按 `Esc` 时直接关窗丢弃笔记；
  * `MenuBarItemButtonStyle` 直接在 `ButtonStyle` 上声明 `@State` 导致悬停高亮失效与运行时警告；
  * `MainWindowView` 的 `LibraryRevisionBridge` 与 `@StateObject` 实例分裂导致冗余刷新。
* **双模型（`inherit` + `pro`）盲审交叉全局审查阶段（8 项）**：
  * **[Critical]** `CaptureCoordinator` Swift Actor 在 `await textExtractor` 轮询剪贴板（最长 250ms）期间可重入，快速连按快捷键可能将临时文本当原剪贴板覆盖备份；已加 `isCapturing` 保护与并发回归单测。
  * **[Important]** `WindowGroup(id: "main")` 每次点「打开主窗口」/ `⌘0` 都新建重复窗口 → 改为单实例 `Window("JustHighlights", id: "main")`。
  * **[Important]** `LibraryViewModel` 注册 `UndoManager` 闭包强捕获 `undoManager` 造成引用循环 → 改为 `[weak undoManager]` 并补充筛选状态下的选区裁剪。
  * **[Important]** `HighlightInspectorView` 外部删除后 flush 弹错误提示、清空正文自动保存空串、`Copy Markdown` 复制到防抖前旧内容、改回原值未取消防抖 → 全部修复。
  * **[Important]** `LiveAppleScriptRunner` 持有 `OSAllocatedUnfairLock` 跨阻塞 IPC + Safari/Chromium `missing value` 触发 `-1700` 错误 → 改用 `NSLock` 并在 AppleScript 内先判空再拼接。
  * **[Important]** 多词混搜含 1–2 字词（如 `"Go concurrency"`、`"系统 设计"`）退化为精确连续短语导致 0 命中 → 拆分为 `>=3` 字 FTS5 + `<3` 字 `LIKE` 联合匹配。
  * **[Important]** Toast 点「撤销」删掉新来源唯一高亮后残留 `(0)` 条幽灵来源 → 新增 `deleteHighlightAndPruneEmptySource(id:)` 仅在 Toast 撤销时清理空来源。
  * **[Important]** `Packages/KeyboardShortcuts/Package.swift` 声明 `6.1` 与 `README.md` 的 `5.10+` 冲突 → 统一对齐为 `Swift 5.10+`。
* **首次真机实测阶段（2 项）**：
  * **网页来源展示去具体浏览器化**：同一网页在 Chrome 与 Safari 捕获归并后显示首次建源的 `"Google Chrome"` 造成困惑；根据用户反馈将所有网页来源统一展示与导出为 `"Web Browser"`（PDF 与桌面应用保留原应用名）。
  * **Firefox URL 提取失败**：因跳过 `AXWebArea`、默认隐藏 `https://` 前缀及标签页过多耗尽 BFS 配额导致降级分源；升级为优先回溯 `AXWebArea.AXURL` + 三级优先窗口 BFS + 无协议头域名补全，并兼容 Firefox 正式版 / Developer Edition / Nightly。

---

### 七、后续演进候选（Backlog）

以下低优先级优化与增强已记录，留待 v1.1 / v2 按需推进：

1. **体验与代码润色**：
   * 抽取 4 处视图共用的 `"yyyy-MM-dd HH:mm"` `DateFormatter` 为单一内部工具；
   * Firefox 嵌套 `<iframe>` 场景下，Path 1 `AXWebArea` 回溯取最外层而非首个 `AXWebArea` URL；Path 2 工具栏中优先 `urlbar-input` 再降级普通工具栏输入框；
   * `MainWindowView` 中 `bannerNotice` 改用结构化 `(message, isError)` 替代字符串前缀判断；
   * 补充自定义应用图标（`.icns`）与看板悬浮反馈区分同源/跨源状态。
2. **分发与长期使用**：
   * 在本机钥匙串配置固定自签名证书（`CODESIGN_IDENTITY="JustHighlights Dev" ./scripts/bundle-app.sh`），避免后续重编反复重新勾选辅助功能权限；
   * 开源发布阶段接入 GitHub Releases、Homebrew Cask 及（可选）Apple Developer ID 公证（Notarization）。
3. **推送远程**：当前本地 `main` 领先 `origin/main` 17 个提交，待确认后即可 `git push origin main`。

---

## v1.0.1 修复记录（2026-12-09）

### 修复：关闭主窗口后点击 Dock 图标无法唤醒主窗口（`8c62a00`）

* **问题现象**：通过主窗口左上角红色关闭按钮关闭窗口后，应用因 `MenuBarExtra` 保持后台运行（Dock 图标仍带运行圆点），但再次点击 Dock 图标无法重新弹出主窗口。
* **根因**：主窗口使用单实例 SwiftUI `Window("JustHighlights", id: "main")`，SwiftUI 内置 `AppDelegate` 在收到 `kAEReopenApplication` 事件时仅自动重开 `WindowGroup` / `DocumentGroup`，不会自动重开已关闭的单实例 `Window`；且 `JustHighlightsAppDelegate` 此前未实现 `applicationShouldHandleReopen(_:hasVisibleWindows:)`。
* **修复方案**：
  * `Sources/JustHighlightsUI/AppState.swift`：新增 `onOpenMainWindow` 回调与 `handleApplicationReopen(hasVisibleWindows:)` 协调方法——当无可见窗口且已注册回调时触发主窗口唤醒并返回 `false`，已有可见窗口或未注册回调时返回 `true` 沿用系统默认行为。
  * `Sources/JustHighlightsApp/JustHighlightsApp.swift`：在 `JustHighlightsAppDelegate` 实现 `applicationShouldHandleReopen(_:hasVisibleWindows:)` 委托给 `AppState`，并在 `Window` / `MenuBarExtra` / `Settings` 场景的 `.onAppear` 注册统一的 `NSApp?.activate(ignoringOtherApps: true)` + `openWindow(id: "main")` 唤醒处理器（同时复用于 `⌘0` 菜单项）。
  * `Tests/JustHighlightsUITests/AppStateReopenTests.swift`：新增 3 条 TDD 回归单测覆盖无可见窗口唤醒、已有可见窗口跳过及未注册回调回退三条分支。
* **验证状态**：
  * 按项目轻量 Bug 修复流程在独立 worktree（`fix/dock-reopen`）经 TDD 实现与独立 Reviewer 审查通过，并完成本机真机实测后快进合入 `main`。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**102 / 102 全部通过**，零项目编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app` 并通过 `codesign --verify --deep --strict`。

---

## v1.0.2 修复记录（2026-12-09）

### 修复：主窗口左中右三栏边界在非全屏与全屏模式下未对齐（`5833eb1`、`809195e`、`ec158cf`）

* **问题现象**：
  * 主窗口顶部标题栏区域，中栏白色标题栏色块向左突出覆盖左–中分割线约 `2–3pt`、右侧提前截断与中–右分割线之间露出约 `3pt` 竖缝，且右栏顶部未显示一致的标题栏背景；进入全屏模式后同样在顶部工具栏出现三栏错位白条。
  * 选中高亮时，中栏 `headerBar` 与右栏 `actionToolbar` 下方的水平 `Divider()` 存在高度差，未能连成一条直线。
* **根因**：
  * SwiftPM（`swiftbuild`）打包 `JustHighlightsApp` 时在 Mach-O `LC_BUILD_VERSION` 中写入了 `minos 14.0, sdk 14.0`（而非实际构建 SDK 版本 `26.5`），导致 macOS 27.2.1 以旧版兼容模式渲染 `NavigationSplitView(...).inspector(...)`：兼容层下 `NSSplitDividerView` 宽 `4pt`（可视 1pt 竖线位于右缘），而 `NSTitlebarView` 仍按旧逻辑将中栏 `NSTitlebarBackgroundView` 整体左偏 `3pt`；在全屏模式下 `NSToolbarFullScreenWindow` 会忽略 `titlebarAppearsTransparent = true` 重新绘制不透明标题栏，使该兼容层偏移再次暴露。
  * 中栏 `headerBar`（双行标题 + 垂直 padding，约 `50pt`）与右栏 `actionToolbar`（单行按钮 + 垂直 padding，约 `39pt`）未统一高度，导致下方分割线错位。
* **修复方案**：
  * `Sources/JustHighlightsUI/Views/MainWindowView.swift`：在 `NavigationSplitView(...).inspector(...)` 容器添加 `.toolbarBackground(.hidden, for: .windowToolbar)`（保持 `.inspector` 挂在 `NavigationSplitView` 上，窗口标题限定在中栏）；新增共享常量 `MainWindowLayout.paneHeaderHeight = 52` 并固定 `headerBar` 高度。
  * `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`：将 `actionToolbar(for:)` 同步固定为 `MainWindowLayout.paneHeaderHeight`，使中/右栏水平 `Divider()` 精确对齐。
  * `scripts/bundle-app.sh`：动态从 `AppSupport/Info.plist` 读取 `LSMinimumSystemVersion` 与当前活跃 SDK 的 `Version`（支持 `SDKSettings.json` / `SDKSettings.plist` / `xcrun --show-sdk-version`），链接时显式传入 `-Xlinker -platform_version -Xlinker macos -Xlinker <minos> -Xlinker <sdk>` 并在 `codesign` 前以 `otool -l` 强校验 `LC_BUILD_VERSION`（同时支持 `--print-platform-version` 供单测校验）。
  * `AppSupport/Info.plist`：版本号升级为 `1.0.2`（`CFBundleVersion` 升至 `3`）。
  * `Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift`：新增 4 条 TDD 回归测试，覆盖窗口工具栏透明背景修饰、中/右栏水平分割线对齐、双行标题防裁切以及 `bundle-app.sh` SDK 版本解析。
* **验证状态**：
  * 按项目轻量 Bug 修复流程在独立 worktree（`fix/splitview-toolbar-alignment`）完成两轮 TDD 实现与全新独立 Reviewer 审查通过，经本机浅色/深色、非全屏与全屏真机实测验收后快进合入 `main`，并已清理临时 worktree 与修复分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**106 / 106 全部通过**，零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.0.2` build `3`，`LC_BUILD_VERSION: minos 14.0, sdk 26.5`），并通过 `codesign --verify --deep --strict`。

---

## v1.0.3 修复记录（2026-12-10）

### 修复：PDF 来源（PDF Expert 等）划词捕获无法提取本地文件路径（`ec5dde4`、`e331f43`）

* **问题现象**：在 PDF Expert 中划词捕获高亮时，来源虽正确识别为 `pdf` 且右侧出现「本地文件」一栏，但文件路径为空、`canonical_key` 退化为 `app:com.readdle.PDFExpert-Mac:<title>`，导致无法使用「Open Source」与「Reveal in Finder」。
* **根因**：
  * `PDFReaderAdapter` 此前仅通过 `LiveAccessibilityClient.focusedWindowDocumentPath(pid:)` 读取 `kAXFocusedWindowAttribute` 上的 `kAXDocumentAttribute`（且仅按 `String` 解析）。
  * 本机实测证实 `PDF Expert 3.13.6` 未使用标准 `NSDocument` / `NSWindow.representedURL` / `accessibilityDocument`，也不提供 AppleScript 字典（同类问题亦见于 Zotero、Adobe Acrobat 等多标签 PDF 阅读器），因此 `AXDocument` 恒为 `nil`。
* **修复方案**：
  * `Sources/CaptureEngine/AccessibilityClient.swift`：加固 `focusedWindowDocumentPath(pid:)`，保持 `AXDocument` 第一优先级，在 `kAXFocusedWindowAttribute` 未命中时回退检查 `kAXMainWindowAttribute`（`CFEqual` 去重），并改用 `urlAttribute` 同时兼容 `CFString` 与 `CFURL`。
  * `Sources/CaptureEngine/ProcessOpenFileInspector.swift`：新增 `ProcessOpenFileInspecting` 协议与基于 Darwin `libproc`（`PROC_PIDLISTFDS` + `PROC_PIDFDVNODEPATHINFO` 以及带安全边界的 `PROC_PIDREGIONPATHINFO` 内存映射遍历）的 `LiveProcessOpenFileInspector`，过滤 `/System/`、`.app/Contents/`、`/Library/Caches/` 等非文档路径，完整保留 `~/Library/Mobile Documents/` 等用户云文档路径。
  * `Sources/CaptureEngine/PDFAndGenericAdapters.swift`、`SourceAdapter.swift`、`SourceResolver.swift`：当 `AXDocument` 返回 `nil` 时回退查询进程打开的 `.pdf` 文件，结合清理后的窗口标题按三层消歧规则（Unicode NFC 规范化 + 大小写不敏感）匹配：精确匹配文件名/去 `.pdf` stem（同名冲突保守返回 `nil`）→ 带页码/状态分隔符后缀的最长唯一前缀匹配 → 唯一打开 PDF 兜底。
  * `Tests/CaptureEngineTests/SourceResolverTests.swift`：新增 10 条 TDD 回归测试，覆盖 iCloud `Mobile Documents` 路径、多标签消歧、后缀匹配、Unicode NFD/NFC、同名冲突保守降级、`AXDocument` 优先跳过检测与 `libproc` 实测。
  * `AppSupport/Info.plist`：版本号升级为 `1.0.3`（`CFBundleVersion` 升至 `4`）。
* **验证状态**：
  * 按项目轻量 Bug 修复流程在独立 worktree（`fix/pdf-file-path`）完成 TDD 实现与全新独立 Reviewer 审查（`APPROVE`，0 Critical / 0 Important），经本机 PDF Expert 真机实测验收通过后快进合入 `main`，并已清理临时 worktree 与修复分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**116 / 116 全部通过**，零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.0.3` build `4`），并通过 `codesign --verify --deep --strict`。

---

## v1.1.0 功能迭代记录（2026-12-10）

### 新增：本地 PDF 移动/重命名同盘自动追踪、删除提示与手动重新定位（`1ad8d84`、`41d08ba`、`d7fe85d`、`ace344a`、`9a578df`、`c1573bd`、`5380527`、`bc5ea19`、`f6cd146`）

* **背景与目标**：当本地 PDF 在 Finder 中被移动、重命名或删除/移入废纸篓时，保障已有高亮与批注永不丢失，同时实现同盘移动/改名自动跟随与再捕获防分裂、删除/废纸篓明确反馈以及一键「重新定位…」，且全程保持原来源标题不变、零后台常驻监控与零新增系统权限。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-10-pdf-file-tracking-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-10-pdf-file-tracking.md`
* **实现摘要**：
  * **Task 1（`CoreModel` & `Storage` 基础层，`d7fe85d`）**：`Source` 新增可空 `fileBookmark: Data?`；GRDB 新增无损迁移 `v2_source_file_bookmark`（`sources.file_bookmark BLOB`）；新增 `Sources/Storage/LocalFileTracker.swift`（`LocalFileTracking` / `LiveLocalFileTracker`），支持 `.minimalBookmark` 创建与 `[.withoutUI, .withoutMounting]` 解析、`FileManager.getRelationship(..., of: .trashDirectory, ...)` + `.Trash`/`.Trashes` 废纸篓判定以及基于 `fileResourceIdentifierKey` 与软链展开的 `isSameFile` 比对。
  * **Task 2（`Storage` 仓库层，`ace344a`、`9a578df`）**：扩展 `HighlightRepository`（`LocalFileResolution`、`StorageError.duplicateSourceCanonicalKey` / `.invalidLocalFilePath`、`resolveLocalFile`、`relocateSourceFile`）；在 `SQLiteHighlightRepository` 实现捕获时惰性补建 Bookmark 与移动/改名自动归并（保留原标题）、按需 `resolveLocalFile` 路径优先（兼容原子保存并刷新失效 Bookmark）+ Bookmark 自愈（冲突不抛错），以及手动重定位/编辑路径时的唯一键冲突保护；经独立 Reviewer 审查将文件与 Bookmark I/O 移出 SQLite 独占写锁并加乐观并发校验。
  * **Task 3（`JustHighlightsUI` 展示与交互层，`c1573bd`、`5380527`、`bc5ea19`）**：`LibraryViewModel` 新增 `SourceLocalFileStatus` 状态缓存、点击即时校验打开/定位、`relocateSourceFile` 与 `reloadAfterExternalChange()` 外部捕获状态刷新；`HighlightInspectorView` 在缺失态展示橙色「文件不存在」标识、「重新定位…」`NSOpenPanel` 与说明（无路径 PDF 提供「关联文件…」），支持保存冲突时自动回滚草稿并保留冲突提示；`MainWindowView` 将「已更新…」识别为非错误轻提示。
  * **版本升级（`f6cd146`）**：`AppSupport/Info.plist` 版本号升级为 `1.1.0`（`CFBundleVersion` 升至 `5`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-pdf-file-tracking`，分支 `feat/pdf-file-tracking`）串行完成 Task 1 → 3 双独立 Subagent（TDD Implementer + 独立 Reviewer）闭环与最终整分支 `inherit` **Global Reviewer** 端到端审查（累计提前拦截 5 个 Important 并发/状态同步边界问题并全部回归补测，最终给出 **`APPROVE`**）。
  * 经本机 PDF Expert + Finder 真机实测（同盘移动改名自动跟随、移动后再捕获不分裂、移入废纸篓提示与重新定位/冲突保护）全部通过后快进合入 `main`，并已清理临时 worktree 与特性分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**138 / 138 全部通过**（`CoreModelTests` 19、`StorageTests` 37、`CaptureEngineTests` 32、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 32），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.1.0` build `5`），并通过 `codesign --verify --deep --strict`。


---

## v1.2.0 功能迭代记录（2026-12-11）

### 变更：单条高亮复制改为原样纯文本 `Copy Text`（`811f63d`、`6be1a60`、`315c0af`、`d54234e`、`2b9ffa2`）

* **背景与目标**：此前点击单条高亮的 `Copy Markdown` 会附加 `>` 引用符号、`批注：...`、标签与来源尾注，实际单条复制场景只需要高亮正文纯文本本身；本次将单条复制改为原样复制 `highlight.quote`，同时完整保留单来源 / 全库「导出为 Markdown」文件导出功能。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-11-copy-highlight-text-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-11-copy-highlight-text.md`
* **实现摘要**：
  * **`JustHighlightsUI`（`315c0af`）**：`LibraryViewModel.copySingleMarkdown(id:)` 替换为 `copyHighlightText(id:)`，原样返回并写入 `detail.highlight.quote`（保留内存查找 → 仓库回退及缺失 ID 返回 `nil` 且不写剪贴板行为）；详情栏工具条（保留 `flushPendingEdits()` 与 1.5 秒 `已复制` 反馈）、中间列表右键菜单与看板卡片右键菜单 3 处文案统一改为 **`Copy Text`**。
  * **`CoreModel`（`315c0af`）**：移除已无调用方的 `MarkdownExporter.formatSingle(_:)` 及 4 个仅服务于它的私有链接格式化辅助方法，完整保留 `formatSource`、`safeFileName` 与 `ExportService`。
  * **测试与文档（`315c0af`、`d54234e`）**：在 `LibraryViewModelAndBoardTests` 新增 `copyHighlightTextReturnsPlainQuote` 覆盖多段落原文复制、筛选回退查找与缺失 ID；在 `HighlightMergerAndMarkdownTests` 移除旧 `formatSingle` 用例并在 `sourceExportEdgeCases` 保留 `blockquote(_:)` 的 `\r\n` / `\r` / 空行覆盖；根据全分支全局审查意见同步更新 `README.md` 中的两处旧 `Copy Markdown` 说明。
  * **版本升级（`2b9ffa2`）**：`AppSupport/Info.plist` 版本号升级为 `1.2.0`（`CFBundleVersion` 升至 `6`）。
* **审查与验证状态**：
  * 按项目规范在独立 worktree（`.worktrees/feat-copy-highlight-text`，分支 `feat/copy-highlight-text`）完成 Task 1 TDD 双独立 Subagent（Implementer + Task Reviewer）闭环与最终整分支 **Global Reviewer** 审查（捕获 `README.md` 2 处遗留旧文案并经修复波次独立 Re-Reviewer 复核通过）。
  * 经本机真机实测通过后快进合入 `main`，并已清理临时 worktree 与特性分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**136 / 136 全部通过**（`CoreModelTests` 17、`StorageTests` 37、`CaptureEngineTests` 32、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 32），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.2.0` build `6`），并通过 `codesign --verify --deep --strict`。


---

## v1.3.0 功能迭代记录（2026-12-11）

### 变更：多选批量删除高亮与右键删除防误删确认（`ee88900`、`f887328`、`1b6b542`、`b4957f2`、`12bba67`、`9bca171`）

* **背景与目标**：此前在中间列表多选多条高亮后，右键菜单与右侧多选详情栏均仅支持「合并所选高亮」（且跨来源禁用），缺少批量删除入口；同时列表右键与看板右键的单条「删除高亮」会直接删除而无二次确认。本次新增跨视图/跨来源可用的「删除所选高亮」操作，并为所有右键与多选删除入口统一接入防误删确认弹窗。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-11-batch-delete-highlights-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-11-batch-delete-highlights.md`
* **实现摘要**：
  * **`Storage`（`b4957f2`）**：在 `HighlightRepository` 新增 `deleteHighlights(ids: Set<UUID>) throws`；在 `SQLiteHighlightRepository` 实现单次 `dbWriter.write` 事务内 500 条分块删除 `highlights` 与 `highlights_fts` 记录并统一执行一次 `cleanupOrphanTags(db)`（保留来源记录，空集与不存在 UUID 幂等），现有 `deleteHighlight(id:)` 直接委托复用；同步补齐 `CaptureCoordinatorTests` 中 `FailingSaveRepository` 转发。
  * **`JustHighlightsUI`（`12bba67`）**：
    * `LibraryViewModel` 新增 `deleteHighlights(ids: Set<UUID>)`，单次事务删除、一次性清理 `selectedHighlightIDs`、触发单次 `reload()`（孤立标签被删空时自动将 `.tag` 筛选回退到 `.all`）与单次 `onMutation?()`，`deleteHighlight(id:)` 委托复用；
    * `HighlightListView` 多选右键菜单新增破坏性「删除所选高亮」（不限是否同来源），单选「删除高亮」与多选「删除所选高亮」均在点击瞬间快照待删 ID 集合，并通过外层 `Group` 确认弹窗提示条数并防误删；
    * `BoardGridView` 看板卡片右键「删除高亮」接入单条确认弹窗；
    * `HighlightInspectorView` 右侧多选详情栏无论是否同来源均展示「删除所选高亮」按钮，并在外层 `Group` 挂载批量删除确认弹窗。
  * **测试覆盖（`b4957f2`、`12bba67`）**：在 `StorageCRUDTests` 新增 `batchDeleteHighlightsTransactionsFTSAndOrphanTags` 与 `batchDeleteHighlightsChunksOver500IDs`（覆盖同源/跨源删除、FTS5 同步、孤立/共享标签、空源保留、空集/缺失 UUID 幂等及 >500 条分块）；在 `LibraryViewModelAndBoardTests` 新增 3 个用例覆盖跨来源批量删、单次 `onMutation`、标签删空回退 `.all`、空集忽略及失败错误提示。
  * **版本升级（`9bca171`）**：`AppSupport/Info.plist` 版本号升级为 `1.3.0`（`CFBundleVersion` 升至 `7`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-batch-delete-highlights`，分支 `feat/batch-delete-highlights`）串行完成 Task 1 → Task 2 双独立 Subagent（TDD Implementer + Task Reviewer）闭环与最终整分支独立 **Final Branch Reviewer** 端到端审查（Critical / Important 均为 0，Ready to merge: Yes）。
  * 快进合入 `main`，并已清理 `.worktrees/feat-batch-delete-highlights` 与 `feat/batch-delete-highlights` 分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**141 / 141 全部通过**（`CoreModelTests` 17、`StorageTests` 39、`CaptureEngineTests` 32、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 35），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.3.0` build `7`），并通过 `codesign --verify --deep --strict`。


---

## v1.3.1 修复记录（2026-12-13）

### 修复：截取新高亮时中栏高亮列表顶部新卡片被挤压重叠（`0e6ac6d`、`6021baf`）

* **问题现象**：主窗口打开并展示已有高亮时，截取一条新高亮（按 `created_at DESC` 插入中栏列表第 0 行），新卡片会被裁切挤压在约 `24pt` 高度内，下方原有第 1 条卡片直接覆盖在新卡片正文之上。
* **根因**：在 macOS 27.2.1（`MacOSX26.5.sdk`）下，位于 `NavigationSplitView` 详情列中的 SwiftUI `List`（底层 `SwiftUIOutlineListView` / `NSOutlineView`，`usesAutomaticRowHeights = true`，默认估算行高 `rowHeight = 24.0pt`）在非空列表头部单条前插时，未刷新第 0 行的行高缓存：虽然第 0 行的 `NSTableCellView` / `CellHostingView` 已正确测出真实高度（单行约 `67pt`、多行 `86–171pt`），但 `rect(ofRow: 0).height` 与 `NSTableRowView.frame.height` 仍停留在 `24.0pt`，导致第 1 行从 `y = 24.0pt` 开始排布并与第 0 行重叠（且手动调用 `window.layoutIfNeeded()` 亦无法恢复）。
* **修复方案**：
  * `Sources/JustHighlightsUI/Views/HighlightListView.swift`：完整保留原生 SwiftUI `List`（不破坏原生多选、键盘导航、焦点、滚动位置与 `.contextMenu(forSelectionType: UUID.self)`）；在 `List` 背景挂载隐藏的零尺寸 `HighlightListRowHeightRefresher`（`NSViewRepresentable`），通过 `@MainActor` `Coordinator` 追踪 `vm.highlights` 的 ID 增量插入（跳过首次挂载并合并同一 runloop tick 内的连续插入），在下一主线程异步回合中以 `NSSplitView` 为边界精确定位中栏 `NSTableView`（绝不跨栏影响左侧 `SidebarView`），将新增 ID 映射至最新行索引并裁剪到 `0..<numberOfRows`，在零时长无隐式动画的 `NSAnimationContext` 中调用 `noteHeightOfRows(withIndexesChanged:)` 刷新行高缓存。
  * `Tests/JustHighlightsUITests/HighlightListRowHeightTests.swift`：新增 4 条 TDD 回归测试（修复前在默认 `swift test` 与 `sdk=26.5` 下均稳定复现 `24.0pt` 挤压），覆盖真实 `MainWindowView` / `MainWindowContentView` 宿主下的单行前插、连续多行前插无重叠与选区保留，以及索引合并裁剪和 `NSSplitView` 边界隔离单元测试。
  * `AppSupport/Info.plist`：版本号升级为 `1.3.1`（`CFBundleVersion` 升至 `8`）。
* **验证状态**：
  * 按项目轻量 Bug 修复流程在独立 worktree（`.worktrees/fix-highlight-list-row-height`，分支 `fix/highlight-list-row-height`）完成 TDD 实现与全新独立 Reviewer 审查（**`APPROVE`**，0 Critical / 0 Important），经本机真机实测通过后快进合入 `main`，并已清理临时 worktree 与修复分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**145 / 145 全部通过**（`CoreModelTests` 17、`StorageTests` 39、`CaptureEngineTests` 32、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 39），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.3.1` build `8`），并通过 `codesign --verify --deep --strict`。

---

## v1.3.2 修复记录（2026-12-13）

### 修复：Opera 浏览器截取高亮无法识别为 `Web Browser` 且缺失网页 URL（`3c0ddfc`、`b2bd0f4`）

* **问题现象**：在 Opera 浏览器中划词截取高亮时，来源未识别为 `Web Browser`（而是被归类为普通应用 `Opera`），且缺少网页 URL，无法通过 `Open Source` 打开原网页或与其他浏览器同网页高亮自动归并。
* **根因**：`ChromiumAdapter.supportedBundleIDs`（`Sources/CaptureEngine/BrowserAdapters.swift`）此前未包含 Opera 的 Bundle ID（`com.operasoftware.Opera` 等），导致 `SourceResolver` 落入通用 `GenericWindowAdapter`，生成 `kind = .app`、`url = nil`、`appName = "Opera"`、`canonicalKey = "app:com.operasoftware.Opera:<title>"`。经本机核验 `/Applications/Opera.app/Contents/Info.plist` 与 `scripting.sdef`，Opera 完整支持 Chromium AppleScript 对象模型（`window` → `active tab` → `URL` / `title`），且多语言 `InfoPlist.strings` 均保持应用名 `"Opera"`。
* **修复方案**：
  * `Sources/CaptureEngine/BrowserAdapters.swift`：在 `ChromiumAdapter.supportedBundleIDs` 中加入 Opera 四个通道 Bundle ID（`com.operasoftware.Opera`、`com.operasoftware.OperaGX`、`com.operasoftware.OperaNext`、`com.operasoftware.OperaDeveloper`）。
  * `Tests/CaptureEngineTests/SourceResolverTests.swift`：新增 TDD 回归测试 `operaChannelsRoutingUnificationAndFallback()`，覆盖 4 个 Opera 通道路由、AppleScript URL/标题提取与 `missing value` 防护、跨浏览器（Opera / Chrome / Safari）`canonicalKey` 统一归并，以及 AppleScript 被拒时的 AX 标题清洗降级。
  * `README.md`：支持浏览器列表补充 `Opera`。
  * `AppSupport/Info.plist`：版本号升级为 `1.3.2`（`CFBundleVersion` 升至 `9`）。
* **验证状态**：
  * 按项目轻量 Bug 修复流程在独立 worktree（`.worktrees/fix-opera-browser-source`，分支 `fix/opera-browser-source`）完成 TDD 实现与全新独立 Reviewer 审查（**`APPROVE`**，0 Critical / 0 Important / 0 Minor），经本机 Opera 真机实测通过后快进合入 `main`，并已清理临时 worktree 与修复分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**146 / 146 全部通过**（`CoreModelTests` 17、`StorageTests` 39、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 39），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.3.2` build `9`），并通过 `codesign --verify --deep --strict`。


---

## v1.4.0 功能迭代记录（2026-12-13）

### 新增：静默快存浮窗点击打开主窗口并聚焦选中新高亮（`406d990`、`c551c30`、`7061373`、`502d63f`、`e5023c9`、`9815698`）

* **背景与目标**：此前使用 `⌥⇧H` 静默快存后，右上角弹出的保存成功浮窗（`ToastSavedView`）仅支持「撤销」和「添加批注」两个按钮，点击浮窗卡片本身无响应。本次新增整卡点击直达能力：点击浮窗卡片（除「撤销」「添加批注」按钮外的任意区域）后自动关闭浮窗、打开或前置主窗口，统一切换至该条高亮所属来源视图、清空搜索、退出看板模式、展开右侧详情栏（不自动聚焦编辑框），并滚动定位且选中该条新高亮。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-13-toast-click-focus-highlight-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-13-toast-click-focus-highlight.md`
* **实现摘要**：
  * **Task 1 — 浮窗点击与 `AppState` 挂起聚焦队列（`7061373`、`502d63f`）**：
    * `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`：`showSaved` 新增 `onOpen` 回调与内部单次防重动作槽（`performOpenAction()` / `performAnnotateAction()` / `performUndoAction()`，执行前先 `dismiss()` 清理状态），新增 `NSApp != nil` 无头测试保护；`ToastSavedView` 改为底层全卡原生 `Button`（`ToastCardButtonStyle` 提供 hover 边框微亮与按压反馈，`.help("点击在主窗口中查看该高亮")`）+ 上层内容 `.allowsHitTesting(false)` 透传 + 独立「撤销」「添加批注」按钮；根据 Task 1 独立审查意见，在 `NonActivatingToastPanel.init` 开启 `allowsToolTipsWhenApplicationIsInactive = true`，确保后台静默快存时 tooltip 正常显示。
    * `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`：`present` 补齐 `guard NSApp != nil else { return }` 无头测试保护。
    * `Sources/JustHighlightsUI/AppState.swift`：新增 `HighlightFocusRequest`、`pendingHighlightFocus`、`openAndFocusHighlight(id:)` 与按请求 ID 精确匹配的 `consumePendingHighlightFocus(id:)`，并在 `.saved(_, mode: .silent)` 接线 `onOpen`。
  * **Task 2 — 主窗口消费、`LibraryViewModel` 聚焦与列表滚动定位（`e5023c9`）**：
    * `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`：新增 `HighlightScrollRequest`、`scrollRequest`、`consumeScrollRequest(id:)` 与 `focusHighlight(id:)`——查库校验存在并读取最新来源、退出看板模式、强制展开右侧详情栏、清空 `searchQuery` 并切换 `filter = .source(detail.source.id)`、`reload()` 后设置 `selectedHighlightIDs = [detail.id]`、按需刷新 PDF/本地文件状态并发出 `scrollRequest`；目标缺失或查库异常时返回 `false` 且不篡改原视图状态（异常时写入 `"定位高亮失败：..."` 提示）。
    * `Sources/JustHighlightsUI/Views/MainWindowView.swift`：在 `.onAppear`（覆盖主窗口已关闭重新打开）与 `.onChange(of: appState.pendingHighlightFocus)`（覆盖主窗口已打开）双入口消费挂起聚焦请求。
    * `Sources/JustHighlightsUI/Views/HighlightListView.swift`：用 `ScrollViewReader` 包裹中间 `List`、标注 `.id(detail.id)`，并在 `.onAppear` 与 `.onChange(of: vm.scrollRequest)` 异步执行 `scrollTo(highlightID, anchor: .center)`，同时完整保留 `HighlightListRowHeightRefresher` 挂载结构。
  * **测试覆盖（`7061373`、`e5023c9`）**：新增 `Tests/JustHighlightsUITests/AppStateToastFocusTests.swift`（3 项用例覆盖请求队列/ID 精确消费、浮窗单次防重/提示清理及「撤销」「添加批注」隔离）；在 `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift` 新增 4 项 `focusHighlight` 用例及 `FailingFetchHighlightRepository`。
  * **版本升级（`9815698`）**：`AppSupport/Info.plist` 版本号升级为 `1.4.0`（`CFBundleVersion` 升至 `10`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-toast-click-focus-highlight`，分支 `feat/toast-click-focus-highlight`）串行完成 Task 1 → Task 2 双独立 Subagent（TDD Implementer + Task Reviewer）闭环（Task 1 审查捕获非激活浮窗 tooltip 抑制问题并经修复复核通过；Task 2 一次通过）与最终整分支独立 **Final Branch Reviewer** 端到端审查（Critical / Important 均为 0，Ready to merge: Yes）。
  * 快进合入 `main`，并清理 `.worktrees/feat-toast-click-focus-highlight` 与 `feat/toast-click-focus-highlight` 分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**153 / 153 全部通过**（`CoreModelTests` 17、`StorageTests` 39、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 46），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.4.0` build `10`），并通过 `codesign --verify --deep --strict`。


---

## v1.5.0 功能迭代记录（2026-12-13）

### 变更：导出 Markdown 移除每条高亮附带的时间戳（`6a951b8`、`336d090`、`7327429`、`0114140`）

* **背景与目标**：此前导出的 `.md` 文件在每条高亮块末尾均会输出创建时间（无标签时单独输出一行 `yyyy-MM-dd HH:mm`，有标签时在标签后拼接 ` · yyyy-MM-dd HH:mm`），在阅读与归档场景下显得冗余。本次调整移除单条高亮时间戳，保持文档顶部 YAML frontmatter（含 `exported_at`）、一级标题、正文引用块、批注、标签、排序规则、`---` 分隔线及文件名规则不变。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-13-export-markdown-remove-timestamp-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-13-export-markdown-remove-timestamp.md`
* **实现摘要**：
  * **Task 1 — 移除 `MarkdownExporter.formatSource` 单条高亮时间戳（`7327429`）**：
    * `Sources/CoreModel/MarkdownExporter.swift`：移除 `formatSource(_:highlights:exportedAt:)` 内的 `timestampFormatter` 与单条时间戳拼接逻辑；当高亮存在非空标签时仅输出 `` `#tag` ``（不含 ` · ` 与时间），无标签时不追加元数据行；保留 frontmatter 的 `exported_at`、按 `createdAt` 升序排列及 `\n\n---\n\n` 分隔线。单来源导出（`ExportService.exportSource`）与全量导出（`ExportService.exportAllSources`）统一复用该函数同步生效，同时消除了本地时区格式化差异。
    * `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`：新增 `sourceExportOmitsPerHighlightTimestamps()` 整篇精确相等断言，覆盖无批注无标签、空白标签、仅批注、多标签、批注+标签 5 种高亮组合及乱序输入排序与 frontmatter `exported_at` 保留。
    * `Tests/StorageTests/StorageMergeAndExportTests.swift`：在 `exportSingleSourceAndMissingSource()` 补充磁盘导出断言，验证保留 `exported_at` 且不含 ` · ` 与单条时间戳。
  * **版本升级（`0114140`）**：`AppSupport/Info.plist` 版本号升级为 `1.5.0`（`CFBundleVersion` 升至 `11`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-export-markdown-remove-timestamp`，分支 `feat/export-markdown-remove-timestamp`）完成 Task 1 双独立 Subagent（TDD Implementer + Task Reviewer，一次通过，0 Critical / 0 Important）与最终整分支独立 **Final Branch Reviewer** 端到端审查（0 Critical / 0 Important，Ready to merge: Yes）。
  * 合入 `main` 前完成版本号与 `DEVLOG.md` 更新，随后快进合入 `main` 并清理临时 worktree 与功能分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**154 / 154 全部通过**（`CoreModelTests` 18、`StorageTests` 39、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 46），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.5.0` build `11`），并通过 `codesign --verify --deep --strict`。


---

## v1.6.0 功能迭代记录（2026-12-14）

### 新增：导出 Markdown 后点击右上角提示浮窗直接打开导出文件或文件夹（`4d6c7fc`、`3bf9ab0`、`e6fc3ac`、`0aec184`、`405a177`）

* **背景与目标**：此前在主窗口（工具栏「Export MD」或侧边栏来源右键）导出 Markdown 后，右上角仅弹出静态提示浮窗（2.5 秒后自动消失，点击无响应）。本次新增导出提示浮窗整卡点击直达能力：单来源导出或批量导出仅 1 个文件时，点击浮窗直接调用 macOS 系统默认关联的 `.md` 应用打开导出的 Markdown 文件；批量导出 2 个及以上文件时，点击浮窗在 Finder 中打开目标导出文件夹。导出提示浮窗采用 3.5 秒自动消失时长，主文案下方显示浅灰色副标题提示（`点击打开文件` / `点击打开文件夹`，右侧不加小箭头），悬停边框微亮并暂停倒计时。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-14-export-toast-open-file-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-14-export-toast-open-file.md`
* **实现摘要**：
  * **Task 1 — 扩展 `ToastPanelController` 支持可点击通知、副标题与自定义停留时长（`e6fc3ac`）**：
    * `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`：新增 `exportNoticeAutoDismissDuration = 3.5` 与 `activeAutoDismissDuration`；向后兼容扩展 `showNotice(_:isError:subtitle:autoDismissDuration:onTap:)`；可点击通知复用 `ToastCardButtonStyle` + `ZStack` 双层布局与单次幂等 `performOpenAction()`（点击即关闭并清空闭包防重复拉起，悬停离开后保持当前浮窗对应时长重新计时，且后续普通通知 / `showSaved` 自动恢复 2.5 秒默认时长与清空旧回调）。
    * `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`：新增浮窗层单测，覆盖 3.5s/2.5s 时长隔离、单次触发防重、`dismiss()` / 覆盖清空旧回调及普通通知无副作用。
  * **Task 2 — `LibraryViewModel` 结构化导出通知、目标校验与 `MainWindowView` 转发接入（`0aec184`）**：
    * `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`：新增 `ExportOpenTarget`（`.file(URL)` / `.directory(URL)`）、`LibraryBannerNotice`（含唯一 `id: UUID`，确保连续导出同名文件可靠触发）、`@Published pendingNotice`、`consumePendingNotice(id:)` 与 `openExportedTarget(_:)`，并保留 `bannerNotice: String?` 读写兼容；单来源导出及批量导出 1 个文件指向 `.file(...)`（副标题 `点击打开文件`），批量导出 ≥2 个文件指向 `.directory(...)`（副标题 `点击打开文件夹`），打开前通过 `FileManager` 校验文件/目录存在性与类型，缺失或类型不匹配时给出明确错误提示（`无法打开导出文件：文件不存在` / `无法打开导出文件夹：文件夹不存在`）。
    * `Sources/JustHighlightsUI/Views/MainWindowView.swift`：切换监听 `vm.pendingNotice`，按 `id` 消费并通过 `forwardNotice(_:to:onOpenTarget:)` 将副标题、3.5 秒时长与打开回调转发至 `ToastPanelController`，同时保留 `isErrorNotice(_:)` 兼容既有测试。
    * `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`：补充单来源导出、批量 0/1/多文件与失败分支、文件/目录缺失与类型不匹配保护、连续同名导出与 `MainWindowContentView.forwardNotice` 端到端转发单测。
  * **版本升级（`405a177`）**：`AppSupport/Info.plist` 版本号升级为 `1.6.0`（`CFBundleVersion` 升至 `12`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-export-toast-open-file`，分支 `feat/export-toast-open-file`）串行完成 Task 1 → Task 2 双独立 Subagent（TDD Implementer + Task Reviewer，均一次通过，0 Critical / 0 Important）与最终整分支独立 **Final Whole-Branch Reviewer** 端到端审查（0 Critical / 0 Important，Ready to merge: Yes）。
  * 合入 `main` 前完成版本号（`1.6.0` build `12`）与 `DEVLOG.md` 更新，随后快进合入 `main` 并清理临时 worktree 与功能分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**161 / 161 全部通过**（`CoreModelTests` 18、`StorageTests` 39、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 53），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.6.0` build `12`），并通过 `codesign --verify --deep --strict`。



---

## v1.7.0 功能迭代记录（2026-12-14）

### 新增：左侧边栏支持原生多选来源（联合浏览/搜索与批量删除、合并、导出 Markdown）（`a1a5444`、`c2e5caf`、`634ea9d`、`ba96eb9`、`a754d0b`、`02b395a`）

* **背景与目标**：此前主窗口左侧边栏（`SidebarView`）与 `HighlightFilter` 仅支持单选来源，用户无法同时选中多个来源进行跨来源联合查看、搜索或在看板整理，也无法批量删除、批量合并或仅导出选定的多个来源。本次将侧边栏升级为原生多选（`⌘` 跳选 / `⇧` 连选）多个 `SOURCES`：中栏列表/看板与全文搜索实时合并展示所选来源的高亮并集并自动展示各高亮所属来源标签；侧边栏右键与顶部 `Export MD` 按钮支持批量删除、多来源合并为其中选定的 1 个目标来源，以及批量导出为多个独立 `.md` 文件（无缝复用 v1.6.0 可点击导出浮窗）。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-14-sidebar-multi-select-sources-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-14-sidebar-multi-select-sources.md`
* **实现摘要**：
  * **Task 1 — 存储与导出层多来源支持（`634ea9d`）**：
    * `Sources/Storage/HighlightRepository.swift`：在 `HighlightFilter` 保留 `.source(UUID)` 向后兼容的基础上新增 `.sources(Set<UUID>)`、规范化工厂 `forSources(_:)` 与 `selectedSourceIDs`，并在 `HighlightRepository` 协议新增批量 `mergeSources(from: Set<UUID>, into:)` 与 `deleteSources(ids:)`。
    * `Sources/Storage/SQLiteHighlightRepository.swift`：支持 `.sources` 多来源联合查询与 FTS5/LIKE 搜索叠加；实现单事务多来源合并（先验目标与全部待迁出来源存在保证部分缺失时原子回滚，按 500 分块迁移高亮与删除原来源并刷新目标 FTS5 索引）及单事务批量删除（500 分块清理 FTS5 与来源记录并执行一次 `cleanupOrphanTags`），单来源接口统一委托复用。
    * `Sources/Storage/ExportService.swift`：提取共享 `exportSummaries` 逻辑并新增 `exportSources(_:from:to:exportedAt:)`，支持子集导出、空集合/无效 ID 不建空目录及同名安全文件名去重。
    * `Tests/StorageTests/StorageCRUDTests.swift`、`StorageMergeAndExportTests.swift` 与协议测试桩：补齐多源查询、>500 分块删除、合并原子回滚与 FTS5 校验、子集去重导出等 5 项单元测试。
  * **Task 2 — `SidebarSelectionResolver` 与 `LibraryViewModel` 多来源状态及批量操作（`ba96eb9`）**：
    * `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`（新建）：定义 `SidebarSelectionItem` 与纯函数选区归一器 `SidebarSelectionResolver`（`items(for:)`、`resolve(previous:next:)`、`contextMenuSourceIDs(for:)`、`defaultMergeTargetID(for:)`），保证仅 `SOURCES` 允许多选、跨分组点击自动收敛、非来源 `⇧` 连选稳定以及默认合并目标按高亮数最高且平局取侧边栏排最前（最近更新）。
    * `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`：新增 `selectedSourceSummaries`、`已选 N 个来源` 标题、`reload()` 外部删除裁剪、单次刷新通知的批量 `mergeSources(from:into:)` / `deleteSources(ids:)`、`exportSources(_:to:)`（复用 v1.6.0 可点击导出提示浮窗）与 `LibraryExportPanels.exportSources(_:using:)`。
    * `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`（新建）：新增 8 项单元测试覆盖选区归一、默认合并目标、联合筛选搜索、外部删除裁剪、批量合并/删除/失败回滚与可点击导出通知。
  * **Task 3 — `SidebarView` 与 `MainWindowView` 多选 UI、批量菜单、合并弹窗与工具栏导出分流（`a754d0b`）**：
    * `Sources/JustHighlightsUI/Views/SidebarView.swift`：升级 `List(selection:)` 为 `Binding<Set<SidebarSelectionItem>>`，采用列表级 `.contextMenu(forSelectionType: SidebarSelectionItem.self)`（非来源行无右键菜单、单来源维持既有 4 项、多来源展示批量合并/导出/删除），新增 `MergeMultipleSourcesSheet` 与快照保护的统一单/多来源删除确认框。
    * `Sources/JustHighlightsUI/Views/MainWindowView.swift`：新增 `ToolbarExportMode`、`toolbarExportMode(for:)` 与 `toolbarExportHelpText(for:)`，顶部 `Export MD` 按钮与 tooltip 自动按单来源 / 多选来源 / 其他视图分流。
    * `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`：补充 `mainWindowExportModeAndHelpTextMatchActiveFilter` 验证全部 5 种筛选模式分流、tooltip 与多选态 `SidebarView` 构造。
  * **版本升级（`02b395a`）**：`AppSupport/Info.plist` 版本号升级为 `1.7.0`（`CFBundleVersion` 升至 `13`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-sidebar-multi-select-sources`，分支 `feat/sidebar-multi-select-sources`）串行完成 Task 1 → Task 2 → Task 3 双独立 Subagent（TDD Implementer + Task Reviewer，均一次通过，0 Critical / 0 Important）与最终整分支独立 **Final Whole-Branch Reviewer** 端到端审查（0 Critical / 0 Important，`APPROVED`）。
  * 合入 `main` 前完成版本号（`1.7.0` build `13`）与 `DEVLOG.md` 更新，随后快进合入 `main` 并清理临时 worktree 与功能分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**175 / 175 全部通过**（`CoreModelTests` 18、`StorageTests` 44、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 18、`JustHighlightsUITests` 62），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.7.0` build `13`），并通过 `codesign --verify --deep --strict`。

---

## v1.7.1 Bug 修复记录（2026-12-14）

### 修复：「捕获并批注（`⌥⇧N`）」在弹出窗口选择取消时仍将高亮保存至应用（`f947553`、`ea736fe`、`ce5640f`）

* **问题与根因**：
  * 此前 `CaptureCoordinator.handleCapture(mode: .withNote)` 在弹出快捷批注浮窗前就立即调用 `repository.saveCaptured(...)` 落盘并写入 3 秒防重记录 `lastCapture`，而 `QuickNotePanelController` 点击「取消」、按 `Esc` 或点击窗口关闭按钮时仅隐藏浮窗，导致用户取消「捕获并批注」后高亮仍残留于数据库，且同时推进了已有来源的 `updated_at` 与 3 秒防重窗口。
* **修复方案（延迟入库）**：
  * **核心延迟入库与状态一致性（`f947553`、`ea736fe`）**：
    * `Sources/CaptureCoordinator/CaptureCoordinator.swift`：`CaptureEvent` 新增 `.pendingNote(CapturedPayload)`；`handleCapture(mode: .withNote)` 完成权限、选区提取、PDF 断行清理、空选区与 3 秒防重校验后不再提前落盘或写入 `lastCapture`，直接返回 `.pendingNote(payload)`；新增 `commitPendingCapture(_:sourceTitle:note:tagNames:didEditSourceTitle:)` 与 `PendingCaptureCommitError`，仅在用户确认保存时落盘并立即更新 `lastCapture`，在 `saveCaptured` 成功但 `renameSource` 失败时抛出 `.sourceRenameFailed` 保持状态一致。
    * `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`：保留 `present(for detail:...)` 供静默快存 Toast「添加批注」使用，新增 `presentPendingCapture(_:initialSourceTitle:availableTags:onSave:)` 展示未入库捕获草稿；取消 / `Esc` / 关窗（`windowWillClose`）或被新草稿覆盖均不触发保存回调。
    * `Sources/JustHighlightsUI/AppState.swift` & `ToastPanelController.swift`：`.pendingNote` 不提前刷新库状态，按 `canonicalKey` 预填已有来源标题，仅在确认保存后通过串行化任务落盘并刷新库（`renameSource` 失败时仍刷新库并弹出错误 Toast，`saveCaptured` 失败时不误增 `libraryRevision`）；通过 `⌥⇧H` 静默快存后点击 Toast「添加批注」再取消仍保留已静默保存的高亮。
    * 同步更新 `Sources/JustHighlightsUI/Views/OnboardingView.swift` 与 `README.md` 中关于「捕获并批注」取消行为的描述。
  * **回归测试覆盖（`f947553`、`ea736fe`）**：
    * `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift` 与 `Tests/JustHighlightsUITests/QuickNoteCancelTests.swift`（新建）：覆盖 `.withNote` 取消 / 关窗不入库、不改已有来源 `updatedAt`、取消后不被 3 秒防重误拦、保存入库与来源标题预填/重命名、重触发覆盖旧草稿、静默 Toast「添加批注」取消保留高亮，以及 `saveCaptured` / `renameSource` 失败路径。
  * **版本升级（`ce5640f`）**：`AppSupport/Info.plist` 版本号升级为 `1.7.1`（`CFBundleVersion` 升至 `14`）。
* **审查与验证状态**：
  * 按项目轻量 Bug 修复规范在独立 worktree（`.worktrees/fix-cancel-capture-with-note`，分支 `fix/cancel-capture-with-note`）完成 TDD Implementer + 独立 Reviewer 两轮审查（首轮捕获并修复 `renameSource` 失败状态一致性与失败路径测试缺失，复核 `APPROVED`，0 Critical / 0 Important）。
  * 合入 `main` 前完成版本号（`1.7.1` build `14`）与 `DEVLOG.md` 更新，随后快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**188 / 188 全部通过**（`CoreModelTests` 18、`StorageTests` 44、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 22、`JustHighlightsUITests` 71），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.7.1` build `14`），并通过 `codesign --verify --deep --strict`。

---

## v1.8.0 功能迭代记录（2026-12-14）

### 新增：快速批注弹窗支持「保存并查看」一键保存并打开主窗口聚焦选中新高亮（`334eb93`、`70477b8`、`f79f963`、`fe71407`、`04b7008`）

* **背景与目标**：此前通过「捕获并批注（`⌥⇧N`）」或从静默快存浮窗点击「添加批注」打开快速批注弹窗后，仅提供「取消」和「保存」，保存后弹窗关闭但无法直接跳转至主窗口查看刚保存的高亮及其来源上下文。本次在快速批注弹窗中统一新增「保存并查看」按钮及快捷键 `⇧⌘↩`，保存后立即关闭弹窗、唤起主窗口并复用既有 `openAndFocusHighlight(id:)` 管线自动切至所属来源、退出看板模式（如有）、展开右侧详情栏、滚动定位并选中该条高亮。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-14-quick-note-save-and-view-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-14-quick-note-save-and-view.md`
* **实现摘要**：
  * **Task 1 — 批注弹窗「保存并查看」交互、快捷键与 `AppState` 聚焦联动（`f79f963`、`fe71407`）**：
    * `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`：新增 `QuickNoteSaveMode`（`.saveOnly` / `.saveAndOpen`）与纯函数快捷键解析 `resolveKeyAction(keyCode:modifierFlags:hasMarkedText:)`；在 `QuickNotePanel.performKeyEquivalent` 中接入 `⇧⌘↩`（支持主回车 `36` 与小键盘回车 `76`）并保留中文输入法 `hasMarkedText` 下的 `Esc` 短路保护；统一经 `commitSave(mode:)` 防重入落盘并关闭弹窗；面板宽度放宽至 `460 × 280`，底栏更新为 `Esc 取消 · ⌘↩ 保存 · ⇧⌘↩ 查看` 与 `取消` → `保存并查看`（次要边框样式，提示 `保存并在主窗口查看该高亮 (⇧⌘↩)`）→ `保存`（主按钮）。
    * `Sources/JustHighlightsUI/AppState.swift`：`openQuickNote(for:)` 与 `openQuickNote(forPendingCapture:)` 统一透传 `openAfterSave: mode == .saveAndOpen`；高亮保存/更新成功后调用 `openAndFocusHighlight(id:)`；入库/更新本身失败时不刷新库、不打开主窗口仅弹出错误 Toast，入库/更新成功但来源重命名失败时仍刷新库、打开聚焦该高亮并弹出错误 Toast。
    * `Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift`（新建）：新增 8 个 TDD 单元测试覆盖快捷键解析与 IME 保护、捕获并批注保存聚焦与幂等防重入、取消/关窗/普通保存隔离、静默 Toast 添加批注入口、重触发覆盖旧草稿、保存失败隔离、双入口来源重命名失败后聚焦，以及与 `LibraryViewModel.focusHighlight(id:)` 的端到端联动。
  * **版本升级（`04b7008`）**：`AppSupport/Info.plist` 版本号升级为 `1.8.0`（`CFBundleVersion` 升至 `15`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-quick-note-save-and-view`，分支 `feat/quick-note-save-and-view`）完成 Task 1 双独立 Subagent（TDD Implementer + Task Reviewer，Spec Compliance ✅ / Approved，0 Critical / 0 Important），随后按用户要求补齐 2 条 Minor 建议（`fe71407`），并通过最终整分支独立 **Final Whole-Branch Reviewer** 端到端审查（0 Critical / 0 Important / 0 Minor，Ready to merge: Yes）。
  * 合入 `main` 前完成版本号（`1.8.0` build `15`）与 `DEVLOG.md` 更新，随后快进合入 `main` 并清理临时 worktree 与功能分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**196 / 196 全部通过**（`CoreModelTests` 18、`StorageTests` 44、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 22、`JustHighlightsUITests` 79），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.8.0` build `15`），并通过 `codesign --verify --deep --strict`。

---

## v1.9.0 功能迭代记录（2026-12-15）

### 变更：右侧详情栏「Open Source」改造为站内定位「Go to Source」，本地文件「Reveal in Finder」替换为「打开文件」（`7b6029f`、`6630d52`、`1026ac6`、`3222ae4`）

* **背景与目标**：此前右侧详情栏顶部 `Open Source` 按钮用于外部打开原网页或本地 PDF 文件；而在「全部高亮」「无批注」「标签分组」「多选来源分组」或搜索筛选视图中浏览单条高亮时，用户缺少一键跳回该高亮所属唯一来源分组的快捷入口。同时下方「来源信息」卡片中网页来源已有「打开链接」，而本地 PDF 仅有 `Reveal in Finder`。本次将顶部按钮改造为 `Go to Source`，点击后落盘草稿、切至唯一来源分组、清空搜索词、保持当前高亮选中并同步居中滚动中间列表与左侧栏；同时将本地文件行的 `Reveal in Finder` 替换为 `打开文件`，保留直接打开本地 PDF 的能力并与网页「打开链接」保持对称。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-15-inspector-go-to-source-design.md`
  * 串行实现计划：`docs/superpowers/plans/2026-12-15-inspector-go-to-source.md`
* **实现摘要**：
  * **Task 1 — `Go to Source` 站内导航、左侧栏同步滚动与本地文件「打开文件」（`1026ac6`）**：
    * `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`：新增 `SidebarScrollRequest`、`sidebarScrollRequest` 与按 ID 精确匹配的 `consumeSidebarScrollRequest(id:)`；新增 `canGoToSource(sourceID:)`（仅当 `filter.selectedSourceIDs == [sourceID]` 且去除首尾空白后的 `searchQuery` 为空时返回 `false`，与 `SearchQueryBuilder` 对齐）；在 `focusHighlight(id:)` 成功路径中同步发出 `sidebarScrollRequest`，使 Toast 点击、QuickNote「保存并查看」与详情栏「Go to Source」三条定位路径均支持左侧栏同步滚动；保持 `openLocalFile(for:)` 与 `revealLocalFileInFinder(for:)` 公开 API 兼容不变。
    * `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`：顶部工具栏将 `Open Source`（`arrow.up.right.square`）替换为 `Go to Source`（`arrow.right.circle`、`.help("跳转到所属来源分组")`、`.disabled(!vm.canGoToSource(sourceID: detail.source.id))`），点击经静态可测辅助方法 `performGoToSource` 先 `flushPendingEdits()` 再调用 `vm.focusHighlight(id: detail.id)`；移除不再使用的 `canOpenSource(_:)` 与 `openSource(_:)`；下方「来源信息」卡片本地文件行将 `Reveal in Finder` 替换为 `打开文件` 并改调 `vm.openLocalFile(for: latestSource.id)`，保留网页 `打开链接`、文件缺失 `重新定位…` 与未关联 `关联文件…`。
    * `Sources/JustHighlightsUI/Views/SidebarView.swift`：使用 `ScrollViewReader` 包裹侧边栏 `List`，为 `SOURCES` 行补充 `.id(SidebarSelectionItem.source(summary.id))`，在 `.onAppear` 与 `.onChange(of: vm.sidebarScrollRequest)` 中消费请求并异步居中滚动至目标来源行。
    * `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`（新建）：新增 7 个 TDD 测试用例，覆盖 `canGoToSource` 全筛选与空白/非空搜索组合、`focusHighlight` 跨多选来源/无批注/搜索态及 `sidebarScrollRequest` 消费与失败保护、无批注视图中先落盘批注再跳转及来源保存失败中止、宿主 `NSWindow` 下 `Go to Source` 按钮文案/禁用联动/真实点击、本地文件 `打开文件` 替代 `Reveal in Finder`（调用 `onOpenURL` 而非 `onRevealFile`）与网页 `打开链接` 保留，以及 `SidebarView` 在出现与变更时消费 `sidebarScrollRequest`。
  * **版本升级（`3222ae4`）**：`AppSupport/Info.plist` 版本号升级为 `1.9.0`（`CFBundleVersion` 升至 `16`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/feat-inspector-go-to-source`，分支 `feat/inspector-go-to-source`）完成 Task 1 双独立 Subagent（TDD Implementer + Task Reviewer，Spec Compliance ✅ / Approved，0 Critical / 0 Important），并通过最终整分支独立 **Final Whole-Branch Reviewer** 端到端审查（0 Critical / 0 Important，Ready to merge: Yes，且实测验证 macOS 长侧边栏滚动偏移生效）。
  * 快进合入 `main` 并清理临时 worktree 与功能分支后，在 `main` 上完成版本号（`1.9.0` build `16`）与 `DEVLOG.md` 更新。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**203 / 203 全部通过**（`CoreModelTests` 18、`StorageTests` 44、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 22、`JustHighlightsUITests` 86），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.9.0` build `16`），并通过 `codesign --verify --deep --strict`。

---

## v1.9.1 Bug 修复记录（2026-12-17）

### 修复：同一 PDF 或网页重复截取相同高亮无法识别（`d1a5cde`、`d9d8b99`、`858bfa2`）

* **问题根因**：
  * 此前 `CaptureCoordinator` 仅在内存中保存最近一条捕获记录 `lastCapture` 并设置 3 秒防误触窗口（`duplicateWindowSeconds = 3.0`），从未查询 SQLite 数据库中同来源的历史高亮。
  * 导致同一 PDF 或网页中重复截取已保存高亮时，一旦超过 3 秒、中间截取过其他内容（A → B → A）、重启应用，或本地 PDF 移动/改名导致 `canonical_key` 变化，应用都无法识别重复而再次落盘；反之若用户在主窗口删除刚截取的高亮，3 秒内残留的内存状态还会误报重复。
* **修复方案（持久化同源判重）**：
  * **Storage 层（`d1a5cde`）**：
    * `Sources/Storage/HighlightRepository.swift` & `Sources/Storage/SQLiteHighlightRepository.swift`：新增严格只读查询方法 `hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool`。先按 `sources.canonical_key` 精确匹配来源并检查 `highlights` 是否存在同正文记录（保持与 `upsertSource` 一致的优先顺序）；若为 `.pdf` 且未命中 `canonical_key`，在 SQLite 锁外复用 `file_bookmark` + `isSameFile` 只读逻辑匹配移动/改名后的同一 PDF 来源再查重。
  * **CaptureCoordinator 层（`d1a5cde`）**：
    * `Sources/CaptureCoordinator/CaptureCoordinator.swift`：移除内存 `lastCapture` 与 3 秒窗口，在 `handleCapture(mode:)`（同时覆盖 `⌥⇧H` 静默快存与 `⌥⇧N` 捕获并批注）完成文本清洗后直接调用 `repository.hasDuplicateHighlight(for:quote:)`；命中即返回 `.duplicateSkipped(quotePreview:)` 并保持现有「该高亮已保存」Toast 提示且跳过写入，查询异常则映射为 `.failure`。
  * **回归测试覆盖（`d1a5cde`、`d9d8b99`）**：
    * `Tests/StorageTests/StorageCRUDTests.swift`、`StorageLocalFileTrackingTests.swift` 与 `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`：补充覆盖同源同文查重与删后可重截、移动 PDF 经 Bookmark 只读无锁查重及 `canonical_key` 优先顺序、超过 3 秒重复截取、A → B → A 交错重复、跨 Coordinator 实例重启、直接删库后立即可重截以及查重报错映射；同时消除严格并发下测试重启闭包捕获警告（`d9d8b99`）。
  * **版本升级（`858bfa2`）**：`AppSupport/Info.plist` 版本号升级为 `1.9.1`（`CFBundleVersion` 升至 `17`）。
* **审查与验证状态**：
  * 按项目轻量 Bug 修复规范在独立 worktree（`.worktrees/fix-duplicate-highlight-detection`，分支 `fix/duplicate-highlight-detection`）完成 TDD Implementer + 独立 Reviewer 审查（`APPROVED`，0 Critical / 0 Important），经真机实测确认后快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**210 / 210 全部通过**（`CoreModelTests` 18、`StorageTests` 47、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 26、`JustHighlightsUITests` 86），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.9.1` build `17`），并通过 `codesign --verify --deep --strict`。

---

## v1.10.0 功能迭代记录（2026-12-17 ～ 2026-12-18）

### 变更：全应用三语本地化（简体中文 / 繁體中文 / English）与即时语言切换（`e227c4d`、`f8b1849`、`0c1d9fd`、`d95bf21`、`2b3cf2b`、`31b6132`、`d6266e6`、`5a2ed13`、`1058b62`）

* **背景与目标**：此前应用 UI 文案直接硬编码在视图与模型代码中，存在明显的中英文混用（如 `Export MD` / `SOURCES` / `TAGS` / `Copy Text` / `Go to Source` / `Add tag` / `Reveal in Finder` 与中文按钮并存），且缺少语言切换能力。本次引入可扩展的标准 `.lproj/Localizable.strings` 本地化架构，完整支持 **简体中文（`zh-Hans`）**、**繁體中文（`zh-Hant`）** 与 **English（`en`）** 三种界面语言，默认「跟随系统」，提供偏好设置与首次引导页双切换入口、全应用即时刷新（含 `KeyboardShortcuts` 控件）、可选安全重启以及 macOS `.app` 顶层本地化资源打包；同时保持导出 Markdown 格式（YAML 键名、`**Note:**`、`Untitled`）英文不变以确保与笔记工具兼容。
* **设计与规划文档**：
  * 设计规格书：`docs/superpowers/specs/2026-12-17-app-localization-design.md`
  * 串行实现计划（5 个 Task）：`docs/superpowers/plans/2026-12-17-app-localization.md`
* **实现摘要**：
  * **Task 1 — `AppLocalization` 基础模块与三语资源包（`0c1d9fd`）**：
    * `Package.swift` 声明 `defaultLocalization: "en"` 并新增零依赖库 `AppLocalization` 与 `AppLocalizationTests`。
    * 新增 `AppLanguagePreference`（`.system` / `.zhHans` / `.zhHant` / `.en`，显式语言采用固定原生名）、`ResolvedLanguage`（读取 `UserDefaults.globalDomain` 优先解析真实 macOS 系统语言，非中文回退英文）、锁保护的 `AppLocalization` 运行时语言与 `.lproj` 子包缓存、17 个强类型 `L10n` 命名空间，以及三语各 **214 个 key** 的 `Localizable.strings`（繁中遵循 macOS 台湾正体习惯），配套三语 key 完整性与占位符签名一致性单测。
  * **Task 2 — `AppSettings`、`StorageError`、`CaptureCoordinator` 与 `KeyboardShortcuts` 运行时适配（`d95bf21`）**：
    * `AppSettings` 新增 `languagePreference` 持久化、`AppleLanguages` 同步/清除、`launchResolvedLanguage` 与 `needsRestartForSystemChrome` 判定，以及写后触发的 `languagePreferenceDidChange` 发布者。
    * `StorageError.errorDescription` 全量接入 `L10n.StorageError`；`LiveFrontmostAppProvider` 兜底应用名接入 `L10n.Capture.unknownApp()`。
    * 本地 `Packages/KeyboardShortcuts` 新增线程安全的 `localizationLanguageCode: String?` 与 `.lproj` 子包缓存（支持 `en` / `zh-Hans` / `zh-TW` 即时切换）。
  * **Task 3 — `AppState` 实时联动、安全重启、`LibraryViewModel` 与 AppKit 浮窗（`2b3cf2b`）**：
    * 新增 `EnvironmentValues.appLanguage` 与 `Notification.Name.justHighlightsFlushPendingEdits`；`AppState` 订阅 `languagePreferenceDidChange` 同步刷新 `resolvedLanguage`、`AppLocalization`、`KeyboardShortcuts` 与引导窗口标题，新增 `relaunchApplication()` 在重启前先刷盘未保存编辑再拉起 `.app` 新实例。
    * `LibraryViewModel` 所有内部通知改用显式 `setNotice(_:isError:)`（消除此前依赖中文前缀判断报错的缺陷），完整本地化标题、通知、Undo 动作名与导出/选 PDF 面板；`ToastPanelController` 与 `QuickNotePanelController`（宽度调至 `490 × 280`）全量本地化。
  * **Task 4 — `JustHighlightsApp` 与全部 9 个 SwiftUI 视图本地化及切换入口（`31b6132`、`d6266e6`）**：
    * `JustHighlightsApp` 通过 `LocalizedSceneRoot` 与 `WindowOpenCommands` 实时向主窗口、菜单栏弹窗、设置页及窗口命令注入 `\.appLanguage`（保持 `MainWindowSession` 状态不重置）。
    * `SettingsView` 将「捕获与外观」更名为「通用与外观 / 一般與外觀 / General & Appearance」，新增界面语言选择器、条件重启提示与可选「重新启动」按钮、`KeyboardShortcuts.Recorder` `.id` 即时刷新与 `500 × 470` 窗口尺寸；`OnboardingView` 右上角新增地球图标语言切换菜单，步骤说明与试抓示例文本实时切换；其余 7 个视图全量收归 `L10n` 并由 `HighlightInspectorView` 监听 `.justHighlightsFlushPendingEdits`；补充视图渲染测试并隔离异步 run-loop 与同步 `.body` 反射竞态（`d6266e6`）。
  * **Task 5 — `.app` 打包本地化与验证（`5a2ed13`）**：
    * `AppSupport/Info.plist` 新增 `CFBundleLocalizations`（`en`、`zh-Hans`、`zh-Hant`）；新增三语 `AppSupport/Localizations/{en,zh-Hans,zh-Hant}.lproj/InfoPlist.strings`（本地化 `NSAppleEventsUsageDescription`）；`scripts/bundle-app.sh` 复制顶层 `.lproj` 至 `Contents/Resources/` 并在签名前校验 `JustHighlights_AppLocalization.bundle` 与三份 `InfoPlist.strings`。
  * **版本升级（`1058b62`）**：`AppSupport/Info.plist` 版本号升级为 `1.10.0`（`CFBundleVersion` 升至 `18`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/app-localization`，分支 `feat/app-localization`）串行完成 Task 1 → Task 5 双独立 Subagent（TDD Implementer + Task Reviewer）闭环审查，并通过最终整分支独立 **Final Global Reviewer** 端到端审查（`APPROVE`，0 Critical / 0 Important，214 个 key 零缺失/零孤儿，201 个 `L10n` 方法全量引用，`Sources/` 零残留中英文混用 UI 文案，`CoreModel`/`MarkdownExporter` 零改动）。
  * 快进合入 `main`、升级版本号至 `1.10.0`（build `18`）后，在 `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**229 / 229 全部通过**（`CoreModelTests` 18、`StorageTests` 48、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 92、`AppLocalizationTests` 7），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.10.0` build `18`），并通过 `codesign --verify --deep --strict`。

---

## v1.11.0 功能迭代记录（2026-12-19 ～ 2026-12-20）

### 变更：全应用 Stitch「Sage Archive」原生 UI 视觉重构、内置编辑排版字体与主窗可折叠架构（`eeb2234`、`6bebb36`、`ce0bd67`、`ade2f7e`、`a8287cf`、`14c681f`、`5771a46`、`6d3a0b1`、`fd74092`、`fcaf3fb`、`b7bc66a`、`703a29e`、`08e5609`、`10f5e88`、`90b29ab`）

* **背景与目标**：将 JustHighlights 全部 10 个界面（主窗口展开/收起双态、看板展开/收起双态、二级来源操作 Sheet、快捷编辑弹窗、全局捕获 Toast、快捷批注浮窗、菜单栏弹窗、首次引导页、偏好设置页）以 100% 原生 SwiftUI + AppKit 重构为 **Sage Archive** 编辑档案美学（完整支持 Light / Dark 自适应），零 WebView/CSS 运行时开销，并完整保留既有全部捕获、编辑防抖落盘、PDF 文件追踪、多选来源、拖拽合并 Undo、IME 保护与三语即时切换能力（`CoreModel`、`Storage`、`MarkdownExporter`、`CaptureEngine`、`CaptureCoordinator` 零改动）。
* **实现摘要**：
  * **Task 1 — 设计系统基础层、内置字体与三语术语对齐（`eeb2234`、`6bebb36`）**：
    * 新增 `Sources/JustHighlightsUI/Theme/`（`SageArchiveTheme.swift` 34 个动态明暗 `NSColor` 语义色与间距/圆角/动效规范、`SageArchiveTypography.swift` CoreText 字体注册与 12 套排版样式、`SageArchiveComponents.swift` 按钮/筛选胶囊/搜索框/流式标签布局/快捷键徽章/开关样式）。
    * 在 `Sources/JustHighlightsUI/Resources/Fonts/` 内置 7 个 OFL 字体文件（`Newsreader`、`Proza Libre`、`Red Hat Mono` 及 `OFL.txt`），启动时经 `CTFontManagerRegisterFontsForURL` 幂等注册，CJK 自动回退系统字体；同步更新 `Package.swift` 与 `scripts/bundle-app.sh` 资源打包及校验；`AppLocalization` 补齐三语新增键与术语对齐，新增 `SageArchiveThemeTests`。
  * **Task 2 — `LibraryViewModel` 侧栏状态与 `MainWindowView` 可折叠外壳及统一顶栏（`ce0bd67`、`ade2f7e`）**：
    * 主窗口从三栏 `NavigationSplitView + .inspector` 重构为自定义可折叠左侧栏（`256pt`）+ 统一顶栏命令条 + 原生 `HSplitView` 5:7 阅读画布（Home）与全宽看板（Board），采用 `.windowStyle(.hiddenTitleBar)` 并为红绿灯留出安全区；新增 `⌘⌥S` 切换侧栏与 `⌘F` 聚焦搜索，侧栏收起态顶栏无缝切换为 4 项筛选条（全部、无批注、可搜索来源 Popover、标签 Popover），且切换 List / Board 时保持折叠与筛选状态；移除遗留 `Color.justHighlightsAmber`。
  * **Task 3 — `SidebarView` 与来源管理 Sheet（`a8287cf`、`14c681f`）**：
    * 重构 `256pt` 侧边栏（顶部快捷筛选、可折叠来源列表含悬停 `...` 菜单与 `⌘`/`⇧` 多选、可折叠流式标签胶囊与底部收起栏）及 `RenameSourceSheet`、`MergeSourceSheet`、`MergeMultipleSourcesSheet`，保持 `LazyVStack` 虚拟化与长列表滚动定位，新增 `SidebarRedesignTests`。
  * **Task 4 — `HighlightListView` 档案卡片流与 `HighlightInspectorView` 阅读编辑画布（`5771a46`、`6d3a0b1`）**：
    * 重构中栏 `56pt` 子顶栏与档案卡片（统一 `1.5pt` `SageColors.primary` 选中描边，保持原生 `List` 虚拟化与 `HighlightListRowHeightRefresher`、空库/空搜索状态）；重构右侧 `max-w-prose` 阅读编辑画布、`56pt` 工具栏、来源元数据卡片与多选批量操作栏，保留 `.justHighlightsFlushPendingEdits` 刷盘、Go to Source 与 PDF 追踪能力。
  * **Task 5 — `BoardGridView` 与 `QuickEditHighlightSheet`（`fd74092`）**：
    * 重构看板模式子顶栏（含 `Undo ⌘Z` 按钮）、多列自适应档案卡片与 `2pt` 虚线 `SageColors.primary` 拖拽合并落点状态，以及 `560pt` Sage Archive 快捷编辑弹窗，新增 `BoardAndQuickEditViewTests`。
  * **Task 6 — `ToastPanelController` 与 `QuickNotePanelController`（`fcaf3fb`、`b7bc66a`）**：
    * 重构 `380pt` 不抢焦点实底 Toast 卡片（Saved 撤销/添加批注与 Notice/Export `Reveal` 动作、悬停暂停与首次点击直达）及 `512pt` 动态高度快捷批注浮窗（支持「展开全文 / 收起」引文预览、`NSScreen.visibleFrame` 屏幕边界钳位、`Esc` / `⌘↩` / `⇧⌘↩` 与中文 IME 保护），新增 `FloatingPanelsRedesignTests`。
  * **Task 7 — `MenuBarView`、`OnboardingView`、`SettingsView` 与遗留清理（`703a29e`、`08e5609`）**：
    * 重构 `360pt` 菜单栏弹窗（新增可取消的复制反馈计时任务）、`576×520` 双步引导窗（保留真实 `KeyboardShortcuts.Recorder` 与 `Newsreader` `SelectableSampleTextView`，三语无裁切无需滚动且结构化保护头尾）及 `600×580` 偏好设置页（移除 `.formStyle(.grouped)`，实现 Stitch 顶栏 `Back to Library` + 4 张分组 Sage 卡片并配置 `.windowResizability(.contentSize)`）；全量清零遗留橙/绿/琥珀色与 `just-highlights` 拼写，新增 `SecondaryViewsRedesignTests`。
  * **全局审查后打磨与版本升级（`10f5e88`、`90b29ab`）**：
    * 结合最终全局审查 Minor 提示与真机实测体验：将主窗最小宽度提升至 `1000pt`（避免 `998pt` 展开态突跳）、为 `⌘⌥S` / `⌘F` 补充主窗 keyWindow 与 `attachedSheet == nil` 守卫及三语动词菜单文案（`Toggle Sidebar` / `Search Highlights…`）、将 `SageTextStyle.lineSpacing` 改为基于 `NSFont` 自然行高计算（`max(0, lineHeight - naturalLineHeight)`）消除多行正文偏松问题。
    * `AppSupport/Info.plist` 版本号升级为 `1.11.0`（`CFBundleVersion` 升至 `19`）。
* **审查与验证状态**：
  * 严格按项目规范在独立 worktree（`.worktrees/stitch-redesign`，分支 `ui/stitch-redesign`）串行完成 Task 1 → Task 7 双独立 Subagent（TDD Implementer + Task Reviewer）闭环审查；随后由全新独立 **Final Global Reviewer** 对整条分支完成端到端全局审查（`PASS WITH MINOR NOTES`，0 Critical / 0 Important），按用户确认修复其中 3 项 Minor 并经独立 Reviewer 复核 `PASS`。
  * 经真机实测 `build/JustHighlights.app` 确认后，版本号升级至 `1.11.0`（build `19`）并快进合入 `main`。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**276 / 276 全部通过**（`CoreModelTests` 18、`StorageTests` 48、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 138、`AppLocalizationTests` 8），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.11.0` build `19`），`JustHighlights_JustHighlightsUI.bundle` 内 7 个字体 `.ttf` 与三语资源完整，并通过 `codesign --verify --deep --strict`。

---

## v1.11.1 修复与打磨记录（2026-12-20）

### 变更：List 视图移除系统选中高亮底色并提亮亮色模式主色（`1657f13`、`5e92375`、`1582beb`）

* **问题根因**：
  * `HighlightListView` 中栏卡片流使用原生 SwiftUI `List(vm.highlights, selection: $vm.selectedHighlightIDs)`，尽管已配置 `.listRowBackground(Color.clear)`，macOS 底层 `NSTableView`（`SwiftUIOutlineListView`）默认的 `selectionHighlightStyle = .regular` 仍会在亮色与暗色模式下由 `NSTableRowView` 绘制系统整行选中底色。
  * 亮色模式下 `SageNSColors.primary` 原值 `#14422D` 明度过低，与未选中 `onSurfaceVariant`（`#414943`）在 12pt 细笔画来源标题与 13pt 图标上对比偏暗，肉眼难以分辨选中绿色反馈。
* **修复与调整**：
  * **`HighlightListView` 底层表格选中态配置（`1657f13`、`5e92375`）**：
    * 扩展既有 `HighlightListRowHeightRefresher`（引入 `AnchorView.viewDidMoveToWindow()` 与合并异步校验 `Coordinator.update(rowIDs:anchorView:)`、`flushPendingRefresh`），经 `HighlightListRowHeightHelper.locateEnclosingTableView(from:)`（保持 `NSSplitView` 边界隔离）将中栏 `NSTableView` 及已物化 `NSTableRowView` 的 `selectionHighlightStyle` 设为 `.none`，彻底移除亮/暗色系统行选中背景色，完整保留原生单击、多选（`⌘` / `⇧`）、键盘导航与右键 `contextMenu(forSelectionType:)`，仅呈现卡片自身的 `1.5pt` `SageColors.primary` 描边与左上角来源图标/标题高亮。
  * **亮色模式全局主色提亮（`1582beb`）**：
    * 将 `Sources/JustHighlightsUI/Theme/SageArchiveTheme.swift` 中 `SageNSColors.primary` 亮色值由 `0x14422D` 更新为 `0x1F6B48`（暗色 `0xA1D1B4` 及其他全部暗色/亮色 token 保持不变；`#FFFFFF` 在 `#1F6B48` 上对比度 `6.45:1`，全界面满足 WCAG AA），并同步更新 `SageArchiveThemeTests` 与 `HighlightListSelectionStyleTests`。
  * **回归测试覆盖（`1657f13`、`5e92375`、`1582beb`）**：
    * 新增 `Tests/JustHighlightsUITests/HighlightListSelectionStyleTests.swift`（5 项测试），覆盖亮色（`.aqua`）与暗色（`.darkAqua`）模式下非活动态与活动高亮态（`isEmphasized = true`、`interiorBackgroundStyle == .normal`）、外边距透明像素与卡片内部不透明阳性对照、单选/多选同步、空列表转非空挂载、已挂载列表前插新项并选中，以及明暗主题色值契约。
* **审查与验证状态**：
  * 按项目轻量 Bug 修复规范在独立 worktree（`.worktrees/fix-list-selection-bg`，分支 `fix/list-selection-bg`）完成 TDD Implementer + 独立 Reviewer 双轮闭环审查（列表选中修复经 2 项 Important 打回修改后复核 `APPROVE`；亮色主色替换由全新独立 Reviewer 审核 `APPROVE`，0 Critical / 0 Important），经真机实测确认后快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**281 / 281 全部通过**（`CoreModelTests` 18、`StorageTests` 48、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 143、`AppLocalizationTests` 8），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.11.1` build `20`），并通过 `codesign --verify --deep --strict`。

---

## v1.11.2 修复与图标接入记录（2026-12-21）

### 修复：解决中文摘录在 Newsreader 摘录容器中首行顶部被裁切（`baa6dcd`）

* **问题根因**：
  * 摘录正文样式 `SageTextStyle.quoteLg`（`19pt`）与 `SageTextStyle.quoteMd`（`15pt`）采用内嵌西文衬线字体 `Newsreader16pt-Regular`，其 `ascender` 较小（`19pt` 下 `13.97pt`，`15pt` 下 `11.03pt`）；当摘录内容含中文时，CoreText 自动回退到系统字体 `PingFangSC-Regular`（`ascender` 分别为 `20.14pt` 与 `15.90pt`，高出 `+6.18pt` / `+4.88pt`）。
  * TextKit 2（SwiftUI `TextEditor` 与 AppKit `NSTextView`）仍按主字体 `ascender` 计算首行基线，导致中文首行绘制溢出至负 Y 坐标（`renderingSurfaceBounds.minY` 约 `-7pt` / `-5pt`），被默认 `textContainerInset.height = 0` 的 `NSClipView` 或 SwiftUI `ScrollView` 在 `y = 0` 处硬裁切。
* **修复与调整**：
  * **动态中文顶部溢出度量（`Sources/JustHighlightsUI/Theme/SageArchiveTypography.swift`）**：新增 `SageTextStyle.cjkTopOverflowInset`，基于 CoreText 实际回退字体（`CTFontCreateForString` 查询 `"汉"`）与主字体 `ascender` 差值计算安全内边距（`overflow > 0 ? ceil(overflow) + 1 : 0`，`.quoteLg` 为 `8pt`、`.quoteMd` 为 `6pt`），保留全部既有西文字体与行高 token 不变。
  * **精确隔离的 `TextEditor` 垂直内边距修饰器（`Sources/JustHighlightsUI/Theme/SageArchiveComponents.swift`）**：新增 `SageTextEditorInsetHelper` 与 `View.sageTextEditorVerticalInset(_:)`，按窗口坐标（`2pt` 容差）仅定位当前 `TextEditor` 的底层 `NSTextView` 设置 `textContainerInset.height`，不误改同级批注 `TextEditor`、保留水平内边距、避免触发 TextKit 1 回退且不拦截点击事件。
  * **统一覆盖 4 处同源裁剪/滚动摘录容器**：
    * `HighlightInspectorView.quoteSection` 与 `QuickEditHighlightSheet.quoteSection`：分别应用 `.quoteLg` / `.quoteMd` 安全内边距，并等量扣减外层垂直 padding、微调 `minHeight`/`maxHeight` 以保持卡片视觉高度一致。
    * `QuickNotePanelController.capturedPassageSection`：展开全文 `ScrollView` 内为 `Text(expandedQuote)` 补充 `.padding(.top, SageTextStyle.quoteMd.cjkTopOverflowInset)`。
    * `OnboardingView.SelectableSampleTextView`：`textContainerInset.height` 由 `2pt` 提升至 `SageTextStyle.quoteMd.cjkTopOverflowInset` 并在 `updateNSView` 保持同步。
  * **回归测试覆盖（`Tests/JustHighlightsUITests/CJKQuoteTopClippingTests.swift`）**：新增 6 项回归测试，覆盖 `cjkTopOverflowInset` 度量、多编辑器同级隔离，以及托管窗口下 4 处容器的 TextKit 2 首行 `topRenderY >= 0` 与 `ScrollView` 顶边像素无裁切校验。
* **审查与验证状态**：
  * 按项目轻量 Bug 修复规范在独立 worktree（`.worktrees/fix-cjk-quote-top-clipping`，分支 `fix/cjk-quote-top-clipping`）完成 TDD Implementer + 独立 Reviewer 闭环审查（`APPROVED`，0 Critical / 0 Important / 0 Minor），经真机实测确认后快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**287 / 287 全部通过**（`CoreModelTests` 18、`StorageTests` 48、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 149、`AppLocalizationTests` 8），零项目 Swift 编译警告。
  * `./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`，并通过 `codesign --verify --deep --strict`。


### 变更：接入 macOS 品牌应用图标 `AppIcon.icns`（`42e5b22`、`27405b9`、`fbc0350`、`5906ebe`、`2a70c6a`）

* **设计规格与计划**：
  * `docs/superpowers/specs/2026-12-21-macos-app-icon-design.md`、`docs/superpowers/plans/2026-12-21-macos-app-icon.md`
  * 采用单一明亮版满幅 `1024 × 1024` 原稿，零 Xcode / 零第三方依赖、纯 Command Line Tools 预生成提交方案，统一覆盖 Finder、Dock、Spotlight、`Cmd+Tab` 与关于窗口（菜单栏继续保持单色模板 SF Symbol `highlighter`，应用内现有 UI 不变）。
* **核心实现**：
  * **Task 1 — 源素材、CLT 生成脚本与预生成 `AppIcon.icns`（`fbc0350`）**：
    * 入库 `AppSupport/AppIconSource.png`（`1024 × 1024` 满幅明亮版 PNG）并编写零外部依赖脚本 `scripts/generate-app-icon.sh`（基于 macOS 原生 Swift `CoreGraphics`/`QuartzCore`/`ImageIO` + `/usr/bin/iconutil`），按 Apple macOS HIG 网格渲染 `1024 × 1024` sRGB 透明底画布（`824 × 824` 居中连续圆角超椭圆、`100 px` 安全边距、`185 px` 连续圆角半径、向下投影）并下采样生成全部 10 档 `.iconset` 分辨率，产出 `AppSupport/AppIcon.icns`（`590,007` 字节，含全部 10 档 Apple 标准块与 `info` 元数据块）。
    * 新增 `Tests/AppLocalizationTests/AppIconPackagingTests.swift`（4 项测试），覆盖源图规格、`.icns` 透明边距、含空格路径、向下投影方向及异常输入/非法参数拦截。
  * **Task 2 — `Info.plist` 与 `bundle-app.sh` 接入（`5906ebe`）**：
    * `AppSupport/Info.plist` 新增 `CFBundleIconFile = AppIcon`。
    * `scripts/bundle-app.sh` 新增构建前 `AppSupport/AppIcon.icns` 存在校验、组装阶段复制至 `Contents/Resources/AppIcon.icns`，以及 `codesign` 前的产物校验。
    * `AppIconPackagingTests.swift` 补齐 `Info.plist` 声明与 `bundle-app.sh` 复制/校验顺序断言（共 6 项测试）。
  * **全局审查 Minor 打磨（`2a70c6a`）**：
    * `scripts/generate-app-icon.sh` 改为先将 `.icns` 输出到临时目录 `${TMP_DIR}/AppIcon.icns`，打包成功后再创建目标父目录并原子移动至目标路径；在 `iconutil` 触发沙盒回退时向 stderr 输出明确警告。
  * **版本升级**：`AppSupport/Info.plist` 版本号升级至 `1.11.2`（`CFBundleVersion` 升至 `21`）。
* **审查与验证状态**：
  * 按项目规范在独立 worktree（`.worktrees/macos-app-icon`，分支 `feat/macos-app-icon`）串行完成 Task 1 → Task 2 双独立 Subagent（Implementer + Task Reviewer）闭环审查；随后经全新独立 **Final Global Reviewer** 端到端像素与二进制核验（`Ready to merge: Yes`，0 Critical / 0 Important），修复 2 项 Minor 并经定向复核 `Approved` 后快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**293 / 293 全部通过**（`CoreModelTests` 18、`StorageTests` 48、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 149、`AppLocalizationTests` 14），零项目 Swift 编译警告。
  * `plutil -lint AppSupport/Info.plist` 通过；`./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.11.2` build `21`），确认 `CFBundleIconFile = AppIcon`、`Contents/Resources/AppIcon.icns` 与源产物逐字节一致，并通过 `codesign --verify --deep --strict`。


---

## v1.12.0 三维度正交组合筛选记录（2026-12-22）

### 变更：支持批注范围 × 来源 × 标签三维度正交组合筛选（`4c2ceee`、`77ca8d4`、`04f7899`、`96261b3`、`2796e2a`、`ba565d0`、`93aaf9b`）

* **设计规格与计划**：
  * `docs/superpowers/specs/2026-12-22-orthogonal-filters-design.md`、`docs/superpowers/plans/2026-12-22-orthogonal-filters.md`
  * 将原有互斥的 `HighlightFilter` 演进为「批注范围（`AnnotationScope`）× 来源（`sourceIDs`）× 标签（`tagIDs`）」三维度正交组合筛选模型（来源组内 OR、标签组内 AND 交集、三维度与搜索词之间 AND 交集），并预留 `AnnotationScope` 未来扩展「已批注（`.annotated`）」的自然扩展点；侧边栏与收起态弹窗计数保持全库总数，Markdown 导出仍按来源粒度执行，无需修改数据库 Schema。
* **核心实现**：
  * **Task 1 — 三语本地化文案与 `L10n` 接口（`04f7899`）**：
    * 在 `en` / `zh-Hans` / `zh-Hant` 三份 `Localizable.strings` 同步新增 7 个 Key（多标签回退标题单复数、顶栏「清除」、移除单个筛选无障碍标签、筛选空态标题/描述/清除按钮），并在 `Sources/AppLocalization/L10n.swift` 补齐 6 个对应静态方法及 `AppLocalizationTests` 校验。
  * **Task 2 — `HighlightFilter` 三维度结构体与 SQLite 组合查询（`96261b3`）**：
    * `Sources/Storage/HighlightRepository.swift` 新增 `AnnotationScope` 枚举并将 `HighlightFilter` 重构为不可变结构体，保留 `.all` / `.unannotated` / `.source(_:)` / `.sources(_:)` / `.forSources(_:)` / `.tag(_:)` / `.tags(_:)` 静态构造器，并新增 `togglingUnannotated()`、`clearingAnnotationScope()`、`settingSources(_:)`、`clearingSources()`、`togglingTag(_:)`、`clearingTags()` 纯函数变换（同时将 `.sources([])` 语义统一收敛为 `.all`）。
    * `Sources/Storage/SQLiteHighlightRepository.swift` 的 `fetchHighlights(filter:searchQuery:)` 改为按批注范围、来源（单选 `=` / 多选排序 `IN`）、多标签 AND（按排序 `tagID` 逐个生成 `EXISTS` 子查询）与 FTS5 / LIKE 搜索独立拼接 `AND` 条件。
    * `StorageCRUDTests` 补齐纯函数变换及三维度交集叠加英文/中文 FTS5 与 2 字中文 LIKE 搜索的回归测试。
  * **Task 3 — 视图模型状态收敛与侧边栏正交交互（`2796e2a`）**：
    * `LibraryViewModel` 新增 `selectedTagSummaries`、支持三维度 `" · "` 拼接的 `headerTitle(language:)`、`reload()` 对删源与孤立标签的独立维度裁剪、`mergeSources` / `deleteSources` 仅收敛 `sourceIDs` 而保留批注与标签维度，以及 `canGoToSource(sourceID:)` 纯单源判定（单源叠加标签或未批注时仍可一键跳回纯单源视图）。
    * `SidebarSelectionResolver.items(for:)` 支持同时映射三维度并移除旧互斥 `resolve(previous:next:)` 分支。
    * `SidebarView` 与 `SidebarSourceClickResolver` 在单击 / `⌘`-多选 / `⇧`-连选来源时始终保留批注与标签维度，且再次单击唯一已选来源可取消来源筛选；「未批注」单击切换开关；标签芯片直接单击多选/取消（无需按 `⌘`）；「全部高亮」一键清空三维度。
  * **Task 4 & 细节打磨 — 展开态可逐项关闭筛选胶囊条、收起态多标签弹窗与三态空态（`ba565d0`、`93aaf9b`）**：
    * `SageArchiveComponents.swift` 新增 `SageActiveFilterChip` 组件（`.standard` / `.tag` 双样式、悬停反馈、无障碍移除标签）并抽离共享的非贪婪 `MaxWidthCapLayout`。
    * `MainWindowView.swift` 在侧边栏展开且有筛选时展示横向可滚动的 `activeFilterChipsBar`（按 `[未批注, 单来源或聚合多来源, 各独立 #tag]` 顺序呈现、幂等 `.removeTag`、固定结果数、`≥ 2` 胶囊时展示「清除」）；收起态四按钮按各自维度独立高亮，多标签标题显示 `#tag +N`，标签弹窗单击多选保持打开，「全部来源 / 全部标签」仅清除各自维度。
    * `HighlightListView.swift` 与 `BoardGridView.swift` 接入共享 `LibraryEmptyStateKind` 三态空态（`.emptyLibrary` / `.emptyFiltered` / `.emptySearch(hasActiveFilters:)`），搜索与筛选支持独立清除且互不干扰。
  * **版本升级**：`AppSupport/Info.plist` 版本号升级至 `1.12.0`（`CFBundleVersion` 升至 `22`）。
* **审查与验证状态**：
  * 按项目规范在独立 worktree（`.worktrees/orthogonal-filters`，分支 `feat/orthogonal-filters`）严格串行完成 Task 1 → Task 4 双独立 Subagent（Implementer + Task Reviewer）闭环审查及 Minor 细节打磨；随后经全新独立 **Final Whole-Branch Reviewer** 对整条分支（`77ca8d4..93aaf9b`）做端到端审查通过（`APPROVED`，0 Critical / 0 Important），快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**300 / 300 全部通过**（`CoreModelTests` 18、`StorageTests` 49、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 154、`AppLocalizationTests` 15），零项目 Swift 编译警告。
  * `plutil -lint AppSupport/Info.plist` 通过；`./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.12.0` build `22`），并通过 `codesign --verify --deep --strict`。


---

## v1.13.0 左侧栏「已批注」资料库筛选记录（2026-12-23）

### 变更：新增「已批注」资料库入口并支持三维度正交交集筛选（`b1c2d84`、`359259f`、`1033339`、`c653581`、`149d932`）

* **设计规格与计划**：
  * `docs/superpowers/specs/2026-12-23-annotated-library-filter-design.md`、`docs/superpowers/plans/2026-12-23-annotated-library-filter.md`
  * 在三维度正交组合筛选（`AnnotationScope × Sources × Tags`）基础上新增「已批注（`.annotated`）」资料库筛选项，与「未批注（`.unannotated`）」按批注正文 `note` 去除空白字符后非空/为空严格互补，可与多来源（OR）、多标签（AND）及关键词搜索（FTS5 / LIKE）全维度叠加；同步统一中文「未批注 / 未批註」文案并更新展开态与收起态顶栏，无需修改数据库 Schema。
* **核心实现**：
  * **Task 1 — 三语本地化新增与文案统一（`1033339`）**：
    * 在 `Sources/AppLocalization/L10n.swift` 新增 `L10n.Sidebar.annotated(language:)`，并在 `en` / `zh-Hans` / `zh-Hant` 三份 `Localizable.strings` 同步新增 `sidebar.annotated`（`Annotated` / `已批注` / `已批註`），将原有 `sidebar.unannotated` 从「无批注 / 無批註」统一为「未批注 / 未批註」，并将 `highlight_list.empty.filtered_description` 泛化为「批注筛选条件」，补齐 `AppLocalizationTests` 校验。
  * **Task 2 — `LibraryCounts` 原子计数契约与 SQLite `.annotated` 查询（`c653581`）**：
    * `Sources/Storage/HighlightRepository.swift` 新增 `LibraryCounts` 结构体（`all`、`annotated`、`unannotated`、`.zero`）、`AnnotationScope.annotated`、`HighlightFilter.annotated` 与正交纯函数 `togglingAnnotated()`，更新 `HighlightRepository.fetchCounts() throws -> LibraryCounts` 协议签名及 `LibraryViewModel.counts` / 测试代理实现。
    * `Sources/Storage/SQLiteHighlightRepository.swift` 抽离共享 `trimmedNoteExpression(column:)`，使 `fetchHighlights(filter:searchQuery:)` 的 `.annotated` / `.unannotated` 过滤与单次 `SELECT` 原子统计 `fetchCounts()` 保持绝对一致（纯空白 `note` 与仅打标签高亮恒归入 `unannotated`，满足 `annotated + unannotated == all`）。
    * `StorageCRUDTests` 与 `StorageSearchTests` 补齐空白字符/标签语义、`annotated ↔ unannotated` 直切及 `.annotated + 多来源(OR) + 多标签(AND) + FTS5/LIKE 搜索` 三维度交集测试。
  * **Task 3 — 侧边栏、展开态/收起态顶栏接入与 UI 集成测试（`149d932`）**：
    * `LibraryViewModel.headerTitle(language:)` 与 `SidebarSelectionResolver.items(for:)` 改为穷尽 `switch filter.annotationScope` 支持 `.annotated` 及三维度 `" · "` 拼接。
    * `SidebarView.librarySection` 按 **`全部高亮 (tray)` → `已批注 (note.text)` → `未批注 (note)`** 顺序渲染；`MainWindowView` 展开态 `expandedActiveFilterChips` 同步支持 `annotation.annotated`（`note.text`）与 `annotation.unannotated`（`note`）胶囊并可逐项清除；收起态 `collapsedFilterBar` 新增 `.annotated` 独立胶囊（共 5 胶囊按序排列并在 `1000pt` 最小宽度下保持完整不压缩）。
    * 补齐 `SidebarRedesignTests`、`SidebarMultiSelectTests`、`MainWindowLayoutAlignmentTests`、`LibraryViewModelAndBoardTests`、`InspectorGoToSourceTests` 与 `AppLocalizationIntegrationTests`。
  * **版本升级**：`AppSupport/Info.plist` 版本号升级至 `1.13.0`（`CFBundleVersion` 升至 `23`）。
* **审查与验证状态**：
  * 按项目规范在独立 worktree（`.worktrees/annotated-library-filter`，分支 `feat/annotated-library-filter`）严格串行完成 Task 1 → Task 3 双独立 Subagent（Implementer + Task Reviewer）闭环审查；随后经全新独立 **Final Whole-Branch Reviewer** 对整条分支（`359259f..149d932`）做端到端审查通过（`APPROVED_FOR_INTEGRATION`，0 Critical / 0 Important / 0 Minor），快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**304 / 304 全部通过**（`CoreModelTests` 18、`StorageTests` 51、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 156、`AppLocalizationTests` 15），零项目 Swift 编译警告。
  * `plutil -lint AppSupport/Info.plist` 通过；`./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.13.0` build `23`），并通过 `codesign --verify --deep --strict`。


---

## v1.14.0 列表视图分栏宽度与右侧详情栏自适应布局记录（2026-12-24）

### 变更：解除列表视图中栏宽度上限并重构右侧详情栏全宽与 5:3:2 纵向自适应布局（`64ecd59`、`e7bdd26`、`5f6a792`、`068511c`、`529e984`、`747c8b8`、`d09c709`）

* **设计规格与计划**：
  * `docs/superpowers/specs/2026-12-24-list-splitview-and-inspector-layout-design.md`、`docs/superpowers/plans/2026-12-24-list-splitview-and-inspector-layout.md`
  * 解决列表视图中栏受 `maxWidth: 560` 锁死导致的大屏比例失衡与分割线无法向右拖动问题，同时移除右侧详情栏 `maxWidth: 640` 宽度限制，并将右侧纵向空间重构为「来源卡片固有高度实时测量 + 上方摘录/批注/标签 `400pt` 保底 `5:3:2` 严格比例自适应 + 矮窗无缝退化为整页一体滚动」。
* **核心实现**：
  * **Task 1 — 解除列表视图 `HSplitView` 中栏 `560pt` 宽度上限（`529e984`）**：
    * `Sources/JustHighlightsUI/Views/MainWindowView.swift` 将 `HighlightListView(vm: vm)` 的 `maxWidth` 从 `560` 调整为 `.infinity`，保留中栏 `minWidth: 320`、右栏 `minWidth: 420` 与最小窗口 `1000 × 600` 全部 `MainWindowLayout` 不变量；在 MacBook 小屏（`1440pt`）与外接大屏（`2560pt`）无论侧栏展开或收起均默认 `50% / 50%` 均衡分布且分割线支持左右双向自由拖动。
    * 新增 `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift`（含 `UnconstrainedTestWindow` 消除宿主物理屏幕宽度对宽屏用例的截断），覆盖 `2560 × 780`、`1440 × 780`、`1000 × 600` 双向拖动极限与侧栏展开/收起切换回归测试。
  * **Task 2 & 审查修复 — 右侧详情栏全宽铺满与单一 `ScrollView` 5:3:2 纵向自适应（`747c8b8`、`d09c709`）**：
    * `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift` 新增 `InspectorVerticalSectionLayout`、`InspectorVerticalLayoutMetrics`（`baseSectionsTotalHeight = 400`、`5:3:2`、`scrollVerticalChrome = 160`）、`InspectorLayoutRegionID`、`InspectorLayoutRegionFramesKey` 及 `resolvedVerticalSectionLayout(availableViewportHeight:sourceCardHeight:)` 纯函数算法（含非有限值/负值归零防护与 `isCompactWholePageScroll` 双态判定）。
    * 移除 `maxWidth: 640` 限制，正文四区块以 `.padding(SageSpacing.section)`（`32pt`）横向铺满右栏并与顶栏 `actionToolbar` 左右对齐；采用单一 `ScrollView` + `.background(GeometryReader)` 实时测量视口高度与 `sourceMetadataCard` 真实固有高度（纯应用 `~58pt` / 普通网页或 PDF `~108pt` / PDF 缺失警告态 `~175pt`，`> 0.5pt` 防抖），跨阈值调整窗口大小时不重建视图树、不丢失编辑焦点。
    * 摘录与批注移除旧 `240pt` / `180pt` 上限并铺满各自分配高度（继续保留摘录 CJK 顶部防裁剪与批注 `0` 隔离）；标签区保持标题固定、内容区包裹在 `.scrollBounceBehavior(.basedOnSize)` 纵向 `ScrollView` 内实现三区各自区域内滚动；高度不足时无缝退化为整页一体滚动。
    * 审查阶段捕获并修复了 `+ 添加标签` 按钮误加 `.focusable(false)` 导致的键盘无障碍焦点回归，并将 `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift` 的 `hostedToolbarButtonViews(in:)` 修正为窗口顶下坐标系判定；同步补齐同窗来源切换重算与标签溢出内部滚动断言。
  * **版本升级**：`AppSupport/Info.plist` 版本号升级至 `1.14.0`（`CFBundleVersion` 升至 `24`）。
* **审查与验证状态**：
  * 按项目规范在独立 worktree（`.worktrees/list-splitview-inspector-layout`，分支 `feat/list-splitview-inspector-layout`）严格串行完成 Task 1 → Task 2 双独立 Subagent（Implementer + Task Reviewer）闭环审查；随后经全新独立 **Final Branch Reviewer** 对整条分支（`068511c..d09c709`）做端到端审查通过（`APPROVED`，0 Critical / 0 Important / 0 Minor），快进合入 `main` 并清理临时 worktree 与分支。
  * `main` 主目录复跑全量 `swift test -Xswiftc -strict-concurrency=complete`：**310 / 310 全部通过**（`CoreModelTests` 18、`StorageTests` 51、`CaptureEngineTests` 33、`CaptureCoordinatorTests` 31、`JustHighlightsUITests` 162、`AppLocalizationTests` 15），零项目 Swift 编译警告。
  * `plutil -lint AppSupport/Info.plist` 通过；`./scripts/bundle-app.sh` 重建 `build/JustHighlights.app`（`1.14.0` build `24`），并通过 `codesign --verify --deep --strict`。
