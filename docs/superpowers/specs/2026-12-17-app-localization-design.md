# JustHighlights 三语本地化（简体中文 / 繁體中文 / English）设计规格

- **日期**：2026-12-17
- **状态**：已确认设计，待规格复核
- **目标范围**：消除应用 UI 中的中英文混用，建立可扩展的标准 `.lproj/Localizable.strings` 本地化体系，完整支持 **简体中文（`zh-Hans`）**、**繁體中文（`zh-Hant`）** 与 **English（`en`）** 三种界面语言，并提供「跟随系统」默认策略、偏好设置与首次引导页双入口、应用内即时刷新（含 `KeyboardShortcuts` 控件）、可选安全重启以及 macOS `.app` 资源包完整本地化。

---

## 1. 背景与目标

当前应用内大量 UI 文案直接硬编码在视图与模型代码中，存在明显的中英文混用（例如主窗口工具栏的 `Export MD` 与「看板/列表」、侧边栏的 `SOURCES`/`TAGS` 与「全部高亮/无批注」、详情栏的 `Copy Text`/`Go to Source`/`Add tag` 与「高亮正文/批注/来源信息」、设置页的 `Reveal in Finder` 与「本地存储」等），且缺少语言切换能力。

### 核心目标

1. **三语统一与扩展性**：
   - 使用 macOS 标准 `.lproj/Localizable.strings` 资源文件承载 `zh-Hans`、`zh-Hant`、`en` 三套文案，配合强类型 `L10n` 访问外观与自动化一致性单元测试；后续扩展新语言仅需新增 `.lproj` 文件与枚举项，无需修改业务代码。
2. **语言选项与默认策略**：
   - 提供 4 个选项：`跟随系统`（`system`，默认）、`简体中文`（`zh-Hans`）、`繁體中文`（`zh-Hant`）、`English`（`en`）。
   - 首次启动默认「跟随系统」，根据 macOS 全局首选语言自动解析为简中、繁中或英文（非中文系统回退英文）。
3. **双入口语言切换**：
   - **偏好设置（`SettingsView`）**：在「通用与外观」（由原「捕获与外观」更名）区块顶部提供界面语言选择器。
   - **首次引导页（`OnboardingView`）**：在顶部标题栏右上角提供紧凑语言切换菜单，方便新用户首次打开即可切换语言。
4. **即时刷新 + 可选重启**：
   - 切换语言后，应用自身全部界面（主窗口、侧边栏、详情栏、看板、快速编辑弹窗、菜单栏弹窗、设置、首次引导页含试抓示例文本、悬浮 Toast、快捷批注浮窗、通知/错误提示、自定义文件弹窗标题与按钮、`KeyboardShortcuts` 快捷键录制框）**立即刷新**，无需重启。
   - 同步更新 `UserDefaults` 中的 `AppleLanguages`；当当前生效语言与进程启动时的系统框架语言不一致时，在设置页语言选择器下方展示一行轻量提示与可选的「重新启动」按钮（切回启动时语言则自动隐藏），帮助用户在需要时一键同步 macOS 系统菜单栏与系统文件弹窗按钮。
5. **macOS 系统层 `.app` 打包支持**：
   - 为 `AppSupport/Info.plist` 声明 `CFBundleLocalizations`，提供三语 `InfoPlist.strings`（本地化 `NSAppleEventsUsageDescription`），并由 `scripts/bundle-app.sh` 打包至 `build/JustHighlights.app/Contents/Resources/{en,zh-Hans,zh-Hant}.lproj/`。

---

## 2. 非目标

- **不改变导出的 Markdown 文件格式**：`MarkdownExporter` 输出的 YAML frontmatter 键名、`**Note:**` 前缀、`# Untitled` / `Untitled.md` 兜底文件名保持英文不变，确保与 Obsidian 等笔记软件及历史导出格式稳定兼容。
- **不翻译固定品牌与通用技术名词**：`JustHighlights`、`Markdown`、`PDF`、`URL`、`Finder`、快捷键符号（`⌥⇧H`、`⌥⇧N`、`⌘Z`、`⌘0`、`⌘2`、`⌘,`、`⌘↩`、`⇧⌘↩`、`Esc`）保持原样。
- **不引入 Xcode `.xcstrings` String Catalog**：保持对无 Xcode.app 的 Apple Command Line Tools + `swift build` / `swift test` 工具链 100% 兼容。
- **不在菜单栏弹窗（`MenuBarView`）增加语言切换器**：菜单栏保持精简。
- **不改动数据库 schema 或捕获核心逻辑**。

---

## 3. 架构与模块边界

### 3.1 模块依赖关系

在 `Package.swift` 顶层声明 `defaultLocalization: "en"`，新增零依赖基础库 target **`AppLocalization`**（及对应单测 `AppLocalizationTests`）：

```text
AppLocalization (resources: en.lproj, zh-Hans.lproj, zh-Hant.lproj)
  ▲
  ├── Storage             (StorageError.errorDescription)
  ├── CaptureCoordinator  (AppSettings.languagePreference, LiveFrontmostAppProvider 兜底应用名)
  ├── JustHighlightsUI    (AppState, LibraryViewModel, NoticeMessage, 全部 SwiftUI 视图与 AppKit 浮窗)
  └── JustHighlightsApp   (窗口命令菜单、场景根部环境注入)

CoreModel 保持零外部依赖与语言无关（MarkdownExporter 不受界面语言影响）。
```

### 3.2 `AppLocalization` 核心类型与契约

1. **`AppLanguagePreference`**：
   ```swift
   public enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
       case system = "system"
       case zhHans = "zh-Hans"
       case zhHant = "zh-Hant"
       case en = "en"

       public var id: String { rawValue }
   }
   ```
   - 提供原生显示名用于选择器：`.zhHans` 恒为 `"简体中文"`、`.zhHant` 恒为 `"繁體中文"`、`.en` 恒为 `"English"`；`.system` 按当前界面语言显示（`跟随系统` / `跟隨系統` / `Follow System`）。

2. **`ResolvedLanguage`**：
   ```swift
   public enum ResolvedLanguage: String, CaseIterable, Identifiable, Sendable {
       case zhHans = "zh-Hans"
       case zhHant = "zh-Hant"
       case en = "en"

       public var id: String { rawValue }
       /// 用于打包在 AppLocalization.bundle 内的 .lproj 目录名
       public var lprojName: String { rawValue }
       /// 用于本地 vendored KeyboardShortcuts 包的 .lproj 目录名（繁中为 zh-TW）
       public var keyboardShortcutsCode: String {
           switch self {
           case .zhHans: return "zh-Hans"
           case .zhHant: return "zh-TW"
           case .en: return "en"
           }
       }
   }
   ```
   - **系统语言解析算法** `ResolvedLanguage.resolve(preferredLanguages: [String]) -> ResolvedLanguage`：
     - 遍历首选语言列表，归一化为小写并替换 `_` 为 `-`：
       - 若以 `zh-hant`、`zh-tw`、`zh-hk`、`zh-mo` 开头 → 返回 `.zhHant`
       - 若以 `zh-hans`、`zh-cn`、`zh-sg` 开头，或等于 `zh` → 返回 `.zhHans`
       - 若以 `en` 开头 → 返回 `.en`
     - 若列表中无明确命中（含空列表或仅含日/韩/欧等其他语言）→ 回退返回 `.en`。
   - **真实 macOS 系统语言读取** `ResolvedLanguage.systemPreferredLanguages(from defaults: UserDefaults = .standard) -> [String]`：
     - 优先读取 `defaults.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]`（非空时使用），避免被本应用自身写入 `UserDefaults` 的 `AppleLanguages` 覆盖污染；若无法读取则回退到 `Locale.preferredLanguages`。
     - 确保用户在运行期间从手动语言切回「跟随系统」时，能立即解析为真实的 macOS 系统语言。

3. **运行时当前语言存储与 `L10n` 查找器**：
   - `AppLocalization` 内部通过 `NSLock` 保护当前活跃语言 `activeLanguage: ResolvedLanguage`（默认由系统首选语言解析），提供：
     - `AppLocalization.activeLanguage`（读）
     - `AppLocalization.setActiveLanguage(_ language: ResolvedLanguage)`（写）
     - `AppLocalization.string(_ key: String, language: ResolvedLanguage? = nil) -> String`
     - `AppLocalization.formatted(_ key: String, language: ResolvedLanguage? = nil, _ args: CVarArg...) -> String`
   - `.lproj` 子包缓存：按 `ResolvedLanguage.lprojName` 在 `Bundle.module` 下通过 `path(forResource: lprojName, ofType: "lproj")` 加载对应 `Bundle` 并缓存；查找失败时回退至 `en.lproj`，最终回退至 `key` 本身。
   - **强类型 `L10n` 命名空间**：按页面/功能分区组织（`L10n.App`、`L10n.Settings`、`L10n.Onboarding`、`L10n.MenuBar`、`L10n.MainWindow`、`L10n.Sidebar`、`L10n.HighlightList`、`L10n.Board`、`L10n.Inspector`、`L10n.QuickEdit`、`L10n.QuickNote`、`L10n.Toast`、`L10n.Notice`、`L10n.Panels`、`L10n.StorageError`、`L10n.Undo`），所有带参数的文案（如高亮条数、来源数量、错误信息拼装）均封装为强类型函数，支持可选 `language: ResolvedLanguage? = nil` 参数以方便测试。

---

## 4. 数据流与即时切换机制

### 4.1 `AppSettings` 持久化与 `AppleLanguages` 同步

在 `Sources/CaptureCoordinator/AppSettings.swift` 中扩展：
- 新增键：`static let languagePreference = "justhighlights.settings.languagePreference"`。
- 新增静态键：`static let appleLanguages = "AppleLanguages"`。
- 新增只读属性 `public let launchResolvedLanguage: ResolvedLanguage`：
  - 在 `init(defaults:launchPreferredLanguages:)` 中计算一次：读取初始化时 `defaults.stringArray(forKey: "AppleLanguages")`（若非空），否则读取系统首选语言，再通过 `ResolvedLanguage.resolve(preferredLanguages:)` 得出进程启动时系统框架所使用的语言。
- 新增发布者 `public let languagePreferenceDidChange = PassthroughSubject<AppLanguagePreference, Never>()`（在写入 `defaults` 之后发送，避免 Combine `objectWillChange` 在值变更前触发导致订阅方读到旧值）。
- 新增读写属性 `public var languagePreference: AppLanguagePreference`：
  - `get`：读取 `defaults.string(forKey: Keys.languagePreference)` 并反序列化，缺失或非法值回退 `.system`。
  - `set`：若值变更则先发送 `objectWillChange.send()`，写入 `Keys.languagePreference` 并同步 `AppleLanguages`：
    - `.system` → `defaults.removeObject(forKey: Keys.appleLanguages)`
    - `.zhHans` / `.zhHant` / `.en` → `defaults.set([newValue.rawValue], forKey: Keys.appleLanguages)`
    随后调用 `languagePreferenceDidChange.send(newValue)` 通知 `AppState` 等订阅方。
- 新增计算属性 `public var resolvedLanguage: ResolvedLanguage`：
  - `.system` → `ResolvedLanguage.resolve(preferredLanguages: systemPreferredLanguagesProvider())`
  - 其他 → 对应 `ResolvedLanguage`
- 新增计算属性 `public var needsRestartForSystemChrome: Bool`：
  - 返回 `resolvedLanguage != launchResolvedLanguage`。
- 在 `AppSettings.init` 中支持注入 `systemPreferredLanguagesProvider` 与 `launchPreferredLanguages`（均有合理默认值），确保单元测试完全隔离、不依赖宿主机真实语言设置。

### 4.2 `AppState` 响应联动与安全重启

在 `Sources/JustHighlightsUI/AppState.swift` 中：
- 新增 `@Published public private(set) var resolvedLanguage: ResolvedLanguage`。
- 初始化时及每次订阅到 `settings.languagePreferenceDidChange` 时调用 `syncActiveLanguage()`：
  1. 重新计算 `let target = settings.resolvedLanguage`；
  2. 调用 `AppLocalization.setActiveLanguage(target)`；
  3. 调用 `KeyboardShortcuts.localizationLanguageCode = target.keyboardShortcutsCode`；
  4. 更新 `resolvedLanguage = target`（若变化）；
  5. 若 `onboardingWindow` 已存在，实时更新 `onboardingWindow?.title = L10n.Onboarding.windowTitle(language: target)`。
- 新增 `public var needsRestartForSystemChrome: Bool`：转发 `settings.needsRestartForSystemChrome`（在 `.app` 之外的非 bundle 环境如 `swift run` 下可通过 `canRelaunchApplication` 控制重启按钮可用性）。
- 新增通知名 `Notification.Name.justHighlightsFlushPendingEdits`：
  - `HighlightInspectorView` 监听该通知并立即执行 `flushPendingEdits()`，确保重启前所有防抖中的正文/批注/来源元数据编辑落盘到 SQLite。
- 新增 `public func relaunchApplication()`：
  1. 广播 `.justHighlightsFlushPendingEdits`；
  2. 校验 `Bundle.main.bundleURL.pathExtension == "app"`（可注入测试桩回调以便单测覆盖）；
  3. 使用 `NSWorkspace.shared.openApplication(at: bundleURL, configuration: config)`（设 `config.createsNewApplicationInstance = true`），在拉起回调成功后调用 `NSApp?.terminate(nil)`。

### 4.3 SwiftUI 环境注入与 AppKit 浮窗同步

- 定义 `EnvironmentValues.appLanguage: ResolvedLanguage`（默认值读取 `AppLocalization.activeLanguage`）。
- 在 `JustHighlightsApp` 中：
  - 使用观察 `appDelegate.appState` 的根容器或在 `JustHighlightsApp` 上观察 `appDelegate.appState`（`@ObservedObject`），将 `.environment(\.appLanguage, appState.resolvedLanguage)` 注入 `MainWindowView`、`MenuBarView`、`SettingsView`；
  - `CommandGroup(after: .windowList)` 中的「打开主窗口」按钮标题通过 `L10n.App.openMainWindow(language: appState.resolvedLanguage)` 动态渲染。
- 所有视图文件（`MainWindowView`、`SidebarView`、`HighlightListView`、`HighlightInspectorView`、`BoardGridView`、`QuickEditHighlightSheet`、`MenuBarView`、`SettingsView`、`OnboardingView`）声明 `@Environment(\.appLanguage) private var language`，通过 `L10n.*(language: language)` 渲染文案，确保语言变更瞬间整棵视图树同步重绘。
- AppKit 浮窗与面板：
  - `AppState.presentOnboarding()` 托管 `OnboardingView` 时注入 `.environment(\.appLanguage, resolvedLanguage)` 并设置 `window.title`。
  - `ToastPanelController`：`showSaved` 与 `showNotice` 接收或读取当前 `ResolvedLanguage` 注入 `ToastSavedView` / `ToastNoticeView`。
  - `QuickNotePanelController`：每次 `present` / `presentPendingCapture` 时更新 `panel.title = L10n.QuickNote.windowTitle` 并将当前 `ResolvedLanguage` 注入 `QuickNoteContentView`。
  - `LibraryExportPanels` 与 `LibraryFilePanels`：每次弹出 `NSSavePanel` / `NSOpenPanel` 时实时读取 `L10n.Panels.*` 设置 `title`、`message`、`prompt`。
- `LibraryViewModel` 通知与错误判定修复：
  - 消除原 `isErrorNotice(_:)` 依赖中文前缀 `"已导出"` / `"已更新"` 的缺陷：在 `LibraryViewModel` 内新增私有方法 `setNotice(_ message: String, isError: Bool)`，所有内部赋值均显式指定 `isError`；兼容旧 `bannerNotice` setter 时检查本地化成功提示或显式构造 `LibraryBannerNotice`。
  - `UndoManager.setActionName(...)` 改为 `L10n.Undo.mergeHighlights`。
- `NoticeMessage`（`AppState.swift`）：
  - 原 `static let` 改为计算属性 `static var`，实时返回 `L10n.Notice.*`，保持公开 API 名称兼容且随语言即时切换。

### 4.4 本地 `KeyboardShortcuts` 包即时适配

在 `Packages/KeyboardShortcuts/Sources/KeyboardShortcuts/` 中做最小扩展：
- 在 `KeyboardShortcuts` 命名空间新增线程安全的 `public static var localizationLanguageCode: String?`（受 `NSLock` 保护，默认 `nil`）。
- 在 `Utilities.swift` 中调整 `String.localized`：
  - 若 `KeyboardShortcuts.localizationLanguageCode` 非空且在 `Bundle.module` 中存在对应 `.lproj` 子包，则从该子包读取 `localizedString(forKey: self, value: nil, table: nil)`；
  - 否则保持原有 `NSLocalizedString(self, bundle: .module, comment: self)` 行为。
- 在 `SettingsView` 与 `OnboardingView` 的 `KeyboardShortcuts.Recorder` 上附加 `.id("\(recorderKey)-\(language.rawValue)")`，确保切换语言时底层 `RecorderCocoa` 立即重建并刷新占位符（`Record Shortcut` / `设置快捷键` / `設定快速鍵`）。

### 4.5 `.app` 打包与 `InfoPlist.strings`

- `AppSupport/Info.plist` 新增：
  ```xml
  <key>CFBundleLocalizations</key>
  <array>
      <string>en</string>
      <string>zh-Hans</string>
      <string>zh-Hant</string>
  </array>
  ```
- 新增 `AppSupport/Localizations/`：
  - `en.lproj/InfoPlist.strings`
  - `zh-Hans.lproj/InfoPlist.strings`
  - `zh-Hant.lproj/InfoPlist.strings`
  各自包含本地化的 `NSAppleEventsUsageDescription`。
- 更新 `scripts/bundle-app.sh`：将 `AppSupport/Localizations/*.lproj` 复制到 `${RESOURCES_DIR}/`（即 `build/JustHighlights.app/Contents/Resources/`），与既有 `*.bundle` 复制逻辑并列。

---

## 5. UI 入口设计与布局适配

### 5.1 偏好设置（`SettingsView`）

- 将原第二分组「捕获与外观」更名为 **「通用与外观」**（`zh-Hans`: `通用与外观` / `zh-Hant`: `一般與外觀` / `en`: `General & Appearance`）。
- 在该分组顶部新增语言选择器：
  - `Picker(L10n.Settings.languageLabel(language: language), selection: $settings.languagePreference)`：
    - `.system` → `跟随系统` / `跟隨系統` / `Follow System`
    - `.zhHans` → `简体中文`
    - `.zhHant` → `繁體中文`
    - `.en` → `English`
- 当 `appState.needsRestartForSystemChrome` 为 `true` 时，在语言选择器正下方展示紧凑的水平提示行：
  - 左侧：次级说明文字（`应用内界面已更新。重启后系统菜单栏与文件弹窗也将同步生效。` / 繁中 / 英文）；
  - 右侧：若 `appState.canRelaunchApplication` 为 `true`，显示紧凑 `.bordered`（`.controlSize(.small)`）按钮「重新启动 / 重新啟動 / Restart」。
- 窗口尺寸由 `width: 480, height: 420` 调整为 `width: 500, height: 470`（或适配内容高度），保证英文与繁中长文案及重启提示行出现时均不发生裁剪或重叠。

### 5.2 首次引导页（`OnboardingView`）

- 在 `headerSection` 末尾（`Spacer()` 之后）增加紧凑的语言切换菜单：
  - 触发器为 `Label`（`globe` 图标 + 当前选择简短名称），使用 `.menuStyle(.borderlessButton)` + `.fixedSize()`；
  - 菜单项为与设置页一致的 4 个选项（勾选当前生效偏好）。
- 切换语言后，窗口标题、步骤标签、权限说明、快捷键描述、试抓示例段落（`SelectableSampleTextView`）、底部按钮以及 `KeyboardShortcuts.Recorder` 全部即时刷新。

### 5.3 英文版紧凑区域宽度复核

- **主窗口顶部工具栏（`MainWindowView`）**：导出按钮文案统一为简短形式（`导出` / `匯出` / `Export`），详细范围说明继续放在 `.help(...)` 悬浮提示中，避免窄窗口下挤压搜索框。
- **右侧详情栏操作栏（`HighlightInspectorView`）**：`Copy Text` / `Go to Source` 与 `复制正文` / `前往来源` / `複製內文` / `前往來源` 均在 `minWidth: 280` 内正常排布。
- **快捷批注浮窗（`QuickNotePanelController`）**：底部提示与三个按钮（`Cancel` / `Save & View` / `Save`）在英文下略宽，将浮窗默认宽度由 `460` 微调为 `490`（`height: 280` 不变）以确保底部提示与按钮绝不截断。

---

## 6. 三语核心术语与页面文案规范

### 6.1 通用与主界面核心术语

| 位置 / 概念 | 简体中文 (`zh-Hans`) | 繁體中文 (`zh-Hant`) | English (`en`) |
| --- | --- | --- | --- |
| 应用名（固定） | JustHighlights | JustHighlights | JustHighlights |
| 主窗口导出按钮（原 `Export MD`） | 导出 | 匯出 | Export |
| 视图模式切换 | 列表 / 看板 | 列表 / 看板 | List / Board |
| 侧边栏预设分类 | 全部高亮 / 无批注 | 全部高亮 / 無批註 | All Highlights / Unannotated |
| 侧边栏分组（原 `SOURCES` / `TAGS`） | 来源 / 标签 | 來源 / 標籤 | SOURCES / TAGS |
| 复制正文（原 `Copy Text`） | 复制正文 | 複製內文 | Copy Text |
| 复制反馈 | 已复制 | 已複製 | Copied |
| 跳转来源（原 `Go to Source`） | 前往来源 | 前往來源 | Go to Source |
| 通用操作按钮 | 取消 / 保存 / 删除 / 合并 | 取消 / 儲存 / 刪除 / 合併 | Cancel / Save / Delete / Merge |
| 快捷批注底部按钮 | 取消 / 保存并查看 / 保存 | 取消 / 儲存並檢視 / 儲存 | Cancel / Save & View / Save |
| 高亮计数格式 | `%d 条高亮` | `%d 則高亮` | `%d highlight`（单数）/ `%d highlights`（复数） |

> 复数键约定：所有涉及英文单复数差异的计数文案（如高亮数、导出文件数、来源数）均拆分为 `*_one` 与 `*_other` 两个键，且三语两侧均保留相同的 `%d` 占位符，确保格式化占位符一致性校验严格通过。

### 6.2 右侧详情栏与快速编辑弹窗

| 区域 / 概念 | 简体中文 (`zh-Hans`) | 繁體中文 (`zh-Hant`) | English (`en`) |
| --- | --- | --- | --- |
| 高亮正文区块 | 高亮正文 | 高亮內文 | Highlight Text |
| 批注区块 | 批注 | 批註 | Note |
| 批注占位符 | 添加批注… | 新增批註… | Add a note… |
| 标签区块 | 标签 | 標籤 | Tags |
| 标签输入框（原 `Add tag`） | 添加标签… | 新增標籤… | Add tag… |
| 来源信息区块 | 来源信息 | 來源資訊 | Source Info |
| 来源信息 → 标题 | 标题 | 標題 | Title |
| 来源信息 → 标题占位符 | 来源标题 | 來源標題 | Source title |
| 来源信息 → URL | URL | URL | URL |
| 来源信息 → 打开链接 | 打开链接 | 開啟連結 | Open Link |
| 来源信息 → 本地文件 | 本地文件 | 本機檔案 | Local File |
| 来源信息 → 文件路径占位符 | 本地文件路径 | 本機檔案路徑 | Local file path |
| 来源信息 → 文件缺失状态 | 文件不存在 | 找不到檔案 | File Missing |
| 来源信息 → 文件操作按钮 | 打开文件 / 重新定位… / 关联文件… | 開啟檔案 / 重新定位… / 關聯檔案… | Open File / Relocate… / Link File… |
| 未选中状态标题 | 未选择高亮 | 未選擇高亮 | No Highlight Selected |
| 多选计数 | 已选择 %d 条高亮 | 已選擇 %d 則高亮 | %d Highlights Selected |

### 6.3 偏好设置（`SettingsView`）

| 区域 / 概念 | 简体中文 (`zh-Hans`) | 繁體中文 (`zh-Hant`) | English (`en`) |
| --- | --- | --- | --- |
| 分组 1 | 全局快捷键 | 全域快速鍵 | Global Shortcuts |
| 快捷键 1 / 2 | 静默快存： / 捕获并批注： | 靜默快存： / 擷取並批註： | Quick Save: / Capture with Note: |
| 分组 2（更名） | 通用与外观 | 一般與外觀 | General & Appearance |
| 界面语言标签 | 界面语言 | 介面語言 | Language |
| 语言选项 | 跟随系统 / 简体中文 / 繁體中文 / English | 跟隨系統 / 简体中文 / 繁體中文 / English | Follow System / 简体中文 / 繁體中文 / English |
| 可选重启提示 | 应用内界面已更新。重启后系统菜单栏与文件弹窗也将同步生效。 | 應用程式內介面已更新。重新啟動後，系統選單列與檔案視窗也會同步生效。 | In-app UI updated. Restart to also apply to system menus and file dialogs. |
| 可选重启按钮 | 重新启动 | 重新啟動 | Restart |
| PDF 换行开关 | 智能修复 PDF 换行 | 智慧修復 PDF 換行 | Smart PDF Line-Break Cleanup |
| Dock 图标开关 | 在 Dock 中显示图标 | 在 Dock 中顯示圖示 | Show Dock Icon |
| 分组 3 | 辅助功能权限 | 輔助使用權限 | Accessibility Permission |
| 权限状态 | 已授权 / 未授权 | 已授權 / 未授權 | Granted / Not Granted |
| 已授权说明 | 全局文本捕获与来源识别已就绪。 | 全域文字擷取與來源辨識已就緒。 | Global text capture and source detection are ready. |
| 未授权说明 | 请在系统设置中启用 JustHighlights 辅助功能权限。 | 請在系統設定中啟用 JustHighlights 的輔助使用權限。 | Please enable Accessibility permission for JustHighlights in System Settings. |
| 按钮 | 前往系统设置 / 打开配置引导 | 開啟系統設定 / 開啟設定引導 | Open System Settings / Open Setup Guide |
| 分组 4 | 本地存储 | 本機儲存 | Local Storage |
| 存储位置按钮（原 `Reveal in Finder`） | 在 Finder 中显示 | 在 Finder 中顯示 | Reveal in Finder |

### 6.4 首次引导页（`OnboardingView`）与系统权限弹窗

| 区域 / 概念 | 简体中文 (`zh-Hans`) | 繁體中文 (`zh-Hant`) | English (`en`) |
| --- | --- | --- | --- |
| 窗口与主标题 | 欢迎使用 JustHighlights | 歡迎使用 JustHighlights | Welcome to JustHighlights |
| 副标题 | 两步完成配置，在任意应用中无感保存高亮与批注。 | 兩步驟完成設定，在任意應用程式中無感儲存高亮與批註。 | Set up in two steps to capture highlights and notes seamlessly from any app. |
| 步骤 1 / 2 | 1. 辅助功能权限 / 2. 快捷键确认与试抓 | 1. 輔助使用權限 / 2. 快速鍵確認與試抓 | 1. Accessibility / 2. Shortcuts & Practice |
| 步骤 1 标题 | 授予辅助功能权限（必需） | 授予輔助使用權限（必要） | Grant Accessibility Permission (Required) |
| 步骤 1 说明 | JustHighlights 需要辅助功能权限以读取当前应用的选中文本与文档来源。本应用纯本地运行，绝不上传任何文本数据。 | JustHighlights 需要輔助使用權限以讀取目前應用程式的選取文字與文件來源。本應用程式純本機執行，絕不上傳任何文字資料。 | JustHighlights needs Accessibility permission to read your selected text and detect its source. Everything stays local on your Mac and is never uploaded. |
| 已授权标题 | 已授权辅助功能权限 | 已授權輔助使用權限 | Accessibility Permission Granted |
| 已授权说明 | 检测已通过，可以继续下一步测试快捷键捕获。 | 偵測已通過，可繼續下一步測試快速鍵擷取。 | Verification passed. Continue to the next step to test shortcut capture. |
| 未授权标题 | 当前状态：未授权 | 目前狀態：未授權 | Current Status: Not Granted |
| 未授权说明 | 请在系统设置中开启 JustHighlights，授权后此处将在 1 秒内自动更新。 | 請在系統設定中啟用 JustHighlights，授權後此處會在 1 秒內自動更新。 | Enable JustHighlights in System Settings. This status refreshes automatically within 1 second. |
| 步骤 1 底部提示 | 提示：从浏览器抓取网页 URL 时，macOS 会在首次捕获时按需询问自动化权限，无需在此提前配置。 | 提示：從瀏覽器擷取網頁 URL 時，macOS 會在首次擷取時按需詢問自動化權限，無需在此提前設定。 | Tip: When capturing from a browser, macOS will ask for Automation permission on first use to read the page URL—no upfront setup needed. |
| 步骤 2 标题 | 确认全局快捷键并立即试抓 | 確認全域快速鍵並立即試抓 | Confirm Shortcuts & Try Capturing |
| 静默快存说明 | 立即保存并在右上角弹出不抢焦点的 Toast | 立即儲存並在右上角彈出不搶焦點的通知 | Save immediately with a non-intrusive toast in the top-right corner |
| 捕获并批注说明 | 弹出快捷批注浮窗，支持添加批注与标签，确认保存后入库 | 彈出快速批註浮窗，支援新增批註與標籤，確認儲存後入庫 | Open a quick-note panel to add notes and tags before saving |
| 试抓标题 / 成功徽章 | 示例文本（请用鼠标划选其中任意文字并按快捷键试抓） / 试抓成功 | 範例文字（請用滑鼠選取其中任意文字並按快速鍵試抓） / 試抓成功 | Sample text (select any text below and press a shortcut to try) / Captured! |
| 底部按钮 | 上一步 / 下一步 / 完成并开始使用 | 上一步 / 下一步 / 完成並開始使用 | Back / Next / Finish & Get Started |
| `NSAppleEventsUsageDescription` | JustHighlights 需要读取浏览器当前标签页的网址和标题，以便自动归类你的阅读高亮。 | JustHighlights 需要讀取瀏覽器目前分頁的網址與標題，以便自動歸類你的閱讀高亮。 | JustHighlights needs to read the URL and title of your active browser tab to automatically organize your reading highlights. |

> 其余所有界面文案（菜单栏弹窗、Toast 提示与按钮、右键菜单、删除与合并确认弹窗、空状态说明、文件选择/导出面板标题与提示、`StorageError`、`NoticeMessage`、启动内存降级提示、`Unknown App` 兜底名）同样按同等三语规范完整收归 `Localizable.strings` 与 `L10n`，不得遗留任何硬编码展示字符串。

---

## 7. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 首次启动（无已保存偏好）且 macOS 系统为 `zh-Hans-CN` | 默认 `.system`，解析为 `.zhHans`，全应用显示简体中文，不显示重启提示 |
| 首次启动且 macOS 系统为 `zh-Hant-TW` / `zh-HK` / `zh-MO` | 默认 `.system`，解析为 `.zhHant`，全应用显示繁體中文，不显示重启提示 |
| 首次启动且 macOS 系统为 `en-US` 或 `ja-JP` | 默认 `.system`，解析为 `.en`，全应用显示英文，不显示重启提示 |
| 运行中从简体中文切换为英文 | 应用内全部窗口、设置页、引导页、菜单栏弹窗、Toast、QuickNote、`KeyboardShortcuts` 占位符立即切换为英文；写入 `AppleLanguages = ["en"]`；设置页出现可选「Restart」提示行 |
| 运行中切换为英文后，又切回与启动一致的简体中文 | 全部界面立即切回简体中文；设置页重启提示行自动消失 |
| 运行中从手动英文切回「跟随系统」（系统为简体中文） | 移除 `AppleLanguages` 覆盖；读取 `UserDefaults.globalDomain` 立即解析为简体中文并刷新全界面，不因进程内旧 `AppleLanguages` 误判为英文 |
| 详情栏正在输入批注（350ms 防抖未落盘）时点击设置页「重新启动」 | 先广播 `.justHighlightsFlushPendingEdits` 强制落盘，再拉起新 `.app` 实例并退出当前进程，编辑内容不丢失 |
| 英文模式下执行导出 Markdown / 重新定位本地文件成功 | Toast 以非错误样式展示成功提示（`isError == false`），不再误判为错误提示 |
| 英文模式下查看单条与多条高亮计数 | `1 highlight` 使用单数，`0 highlights` / `2 highlights` 使用复数 |
| 未来新增第四种语言（例如 `ja`） | 仅需新增 `ja.lproj/Localizable.strings`、`ja.lproj/InfoPlist.strings`、更新枚举与 `Info.plist`，一致性测试自动校验其完整性 |

---

## 8. 测试与验证策略

### 8.1 新增 `AppLocalizationTests`

1. **三语资源完整性与占位符一致性测试**：
   - 加载 `en`、`zh-Hans`、`zh-Hant` 三个 `.lproj/Localizable.strings` 字典；
   - 断言三个表的 key 集合完全相等（无漏翻、无孤儿 key）；
   - 断言所有 value 去除空白后均非空；
   - 提取并断言每个 key 在三语下的格式化占位符序列（`%@`、`%d`、`%lld` 等）完全匹配。
2. **系统语言解析测试**：
   - 覆盖 `["zh-Hans-CN"]`、`["zh-CN"]`、`["zh-SG"]`、`["zh-Hant-TW"]`、`["zh-HK"]`、`["zh-MO"]`、`["en-US"]`、`["ja-JP"]`、`["ja-JP", "zh-Hant-HK"]`、`[]` 等全部组合。
3. **跨语言查找确定性测试**：
   - 验证在显式传入 `.zhHans` / `.zhHant` / `.en` 及切换 `AppLocalization.setActiveLanguage` 时，关键 `L10n` 接口均返回对应语种译文，且英文单复数格式正确。

### 8.2 设置、状态与控件测试

1. **`AppSettings` 语言偏好测试**：
   - 默认 `.system`、跨实例持久化、写入与移除 `AppleLanguages`、切回 `.system` 时通过 `systemPreferredLanguagesProvider` 正确解析、`needsRestartForSystemChrome` 随切换与切回启动语言正确翻转。
2. **`AppState` 与 `KeyboardShortcuts` 联动测试**：
   - 验证修改 `settings.languagePreference` 后 `appState.resolvedLanguage`、`AppLocalization.activeLanguage`、`KeyboardShortcuts.localizationLanguageCode` 同步更新；
   - 验证 `KeyboardShortcuts` 在 `"en"`、`"zh-Hans"`、`"zh-TW"` 下返回对应本地化字符串；
   - 验证 `relaunchApplication()` 先触发 `.justHighlightsFlushPendingEdits` 再执行重启回调。
3. **视图模型、错误提示与视图测试**：
   - 验证 `StorageError.errorDescription`、`NoticeMessage`、`LibraryViewModel.currentHeaderTitle`、`MainWindowContentView.toolbarExportHelpText` 在三语下均正确本地化；
   - 验证 `LibraryViewModel` 导出成功与重定位成功在英文与繁中模式下 `pendingNotice?.isError == false`；
   - 挂载 `SettingsView` 与 `OnboardingView` 断言存在语言切换入口，且 `SettingsView` 在 `needsRestartForSystemChrome == true` 时显示重启提示行；
   - 更新既有 UI 测试中硬编码中文按钮标题的断言，使其基于 `L10n` 或显式指定语言保持稳定通过（同时确保 `MarkdownExporter` 既有英文格式测试全部保持不变并通过）。

### 8.3 打包与真机验证

- 运行全套 `swift test` 全部通过；
- 运行 `./scripts/bundle-app.sh`，校验：
  - `build/JustHighlights.app/Contents/Info.plist` 包含 `CFBundleLocalizations`（`en`、`zh-Hans`、`zh-Hant`）；
  - `build/JustHighlights.app/Contents/Resources/` 包含 `en.lproj/InfoPlist.strings`、`zh-Hans.lproj/InfoPlist.strings`、`zh-Hant.lproj/InfoPlist.strings` 与 `JustHighlights_AppLocalization.bundle`；
- 真机启动 `build/JustHighlights.app`：分别切换到简体中文、繁體中文、English，检查主窗口、侧边栏、详情栏、看板、菜单栏弹窗、设置页、引导页、Toast、快捷批注浮窗均无中英文混用，验证点击设置页「重新启动」后系统菜单栏与导出弹窗按钮也完全同步为目标语言。
