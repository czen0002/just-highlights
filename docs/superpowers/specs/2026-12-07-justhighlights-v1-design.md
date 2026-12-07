# JustHighlights v1 设计规格书（Design Spec）

- **日期**：2026-12-07
- **目标平台**：macOS 14.0 (Sonoma) 及以上（非沙盒独立分发，个人自用优先，面向后续开源）
- **技术栈**：Swift 5.10+ / SwiftUI + AppKit / SQLite（GRDB + FTS5）/ KeyboardShortcuts

---

## 1. 产品定位与范围

### 1.1 核心定位
**JustHighlights** 是一款轻量、本地优先的 macOS 原生阅读高亮与笔记工具：
1. 在任意 macOS 应用（优先适配各类浏览器与第三方 PDF/文献阅读器）中选中文本后，通过全局快捷键**无感捕获高亮正文与来源上下文**。
2. 提供清爽的原生三栏主窗口，以**来源（网页文章 / PDF 文档）分组为主**，辅以全部时间流、标签与中英文全文搜索，用于回顾、编辑与整理。
3. 提供一键切换的**聚焦看板（多列卡片网格）模式**，用于将同一来源下跳句摘录的多条高亮通过拖拽直观合并，并支持无损撤销（`⌘Z`）。
4. 支持单条复制及按来源/全量导出为标准 Markdown 文件，数据完全掌控在本地。

### 1.2 v1 明确非目标（Non-Goals）
为保持 v1 轻量与可控，以下能力**不纳入**本阶段：
- Mac App Store 沙盒适配（改用官网 / GitHub Release 独立分发）。
- 多设备云同步（iCloud / 自建后端）。
- 自由白板 `(x, y)` 坐标画布（看板模式限定为多列自适应卡片网格）。
- 间隔重复复习（Spaced Repetition）、AI 自动总结、OCR 图片文字识别、浏览器扩展插件。
- 网页原文内嵌着色高亮（不在目标网页/PDF 内反向染色）。

---

## 2. 核心交互流程与界面设计

### 2.1 两种全局捕获模式
围绕「不打断阅读心流」设计两套全局快捷键（均可在设置页自定义）：

| 模式 | 默认快捷键 | 行为 |
| :--- | :--- | :--- |
| **静默快存** | `⌥⇧H` | 静默抓取高亮与来源并立即入库，在屏幕右上角弹出**不抢焦点**的轻量 Toast（`NSPanel` + `.nonactivatingPanel`）。Toast 展示前 1–2 行摘录与来源名，默认 **2.5 秒**后自动消失（鼠标悬停时暂停倒计时），提供 **「添加批注」** 和 **「撤销」** 两个快捷按钮。 |
| **捕获并批注** | `⌥⇧N` | 同样立即捕获入库，但同时弹出紧凑的快捷批注浮窗（点击静默 Toast 上的「添加批注」也会打开同一浮窗）。展示刚捕获的正文与可编辑来源标题，光标直接聚焦在批注输入框，下方支持快速选择/新建 `#标签`。`⌘+Enter` 保存并关闭；`Esc` 关闭浮窗并保留已保存的高亮正文。 |

### 2.2 菜单栏常驻（`MenuBarExtra`）
- 应用默认常驻顶部菜单栏；Dock 图标默认显示，可在偏好设置中切换为纯菜单栏模式。
- 菜单内容：最近 5 条高亮快速预览（点击即复制正文）、打开主窗口（`⌘0` / 点击菜单项）、偏好设置、权限状态指示、退出。

### 2.3 原生三栏主窗口（`NavigationSplitView`）
- **左栏（导航）**：
  - 快捷视图：`全部高亮（时间流）`、`无批注`
  - `来源（Sources）`：按网页文章 / PDF 文档聚合，区分图标并显示高亮条数，按最近更新倒序排列。右键支持「重命名来源」「合并到其他来源…」「导出为 Markdown」「删除来源」。
  - `标签（Tags）`：展示全部标签及计数，点击筛选对应高亮。
- **中栏（高亮展示区，支持「列表 ↔ 看板」一键切换）**：
  - 顶部工具栏：当前视图/来源标题与条数、全文搜索框、视图切换按钮（列表 / 看板，快捷键 `⌘2`）、`Export MD` 按钮（当前为单来源时导出该来源，当前为全部视图时提供全量导出）。
  - **列表模式（默认）**：自上而下的卡片流，每条卡片包含左侧暖琥珀色强调竖条、高亮正文、批注摘要、标签 pill、来源名（仅在非单来源视图下显示）与时间。支持 `⌘` 多选后右键「合并所选高亮」（仅同来源可用）。
  - **看板聚焦模式**：
    - 点击切换按钮或按 `⌘2` 进入，**自动折叠左栏与右栏**，中栏铺满窗口；切回列表模式时自动恢复切换前的左右栏展开状态。
    - 采用**多列自适应卡片网格**（`LazyVGrid`，按窗口宽度自适应 3–4 列，单卡正文最多截断展示 5–6 行以保持排版规整）。
    - **拖拽合并**：拖动卡片 A 悬停到卡片 B 上方时：
      - 若两者属于**同一来源**：卡片 B 显示高亮边框与「松手合并」提示，松手后将两者合并为一条高亮（B 的正文在前，A 的正文在后，中间用空行 `\n\n` 衔接）。
      - 若两者属于**不同来源**（例如在「全部高亮」视图下）：拒绝放置并弹出轻提示「仅支持合并同一来源的高亮」。
    - **无损撤销**：每次合并均注册到窗口 `UndoManager`，按 `⌘Z` 立即精准还原合并前的两条独立卡片，按 `⇧⌘Z` 可重做。
    - 双击任意看板卡片打开紧凑编辑 Sheet（支持修改正文、批注与标签），避免跳出当前整理心流。
- **右栏（详情与编辑区，可折叠）**：
  - 顶部操作栏：`Copy Markdown`、`Open Source`（网页调用系统默认浏览器打开 URL；本地 PDF 若有 `file_path` 则打开文件，并提供 `Reveal in Finder`）、删除。
  - 内容编辑区：高亮正文编辑框（方便手动修正摘录）、纯文本批注编辑区、标签增删 pill、只读/可编辑的来源元信息卡片（App、标题、路径/URL、捕获时间）。

---

## 3. 跨应用捕获引擎与来源识别

### 3.1 文本提取双通道管线
快捷键触发后，按确定性顺序执行：

```mermaid
flowchart LR
    A["全局快捷键触发"] --> B["锁定 frontmostApplication"]
    B --> C["尝试 AXUIElement 读取 kAXSelectedTextAttribute"]
    C -- "命中非空文本" --> F["文本清洗"]
    C -- "为空或失败" --> D["备份 NSPasteboard + 模拟 ⌘+C"]
    D --> E["轮询 changeCount (15ms, 超时250ms) 并还原剪贴板"]
    E -- "读到文本" --> F
    E -- "超时无变化" --> G["Toast 提示：未检测到选中文本"]
    F --> H["SourceResolver 提取来源元数据"]
    H --> I["3 秒同源同文去重校验"]
    I --> J["SQLite 落盘 + Toast / 批注浮窗"]
```

关键工程细节：
1. **按键修饰符隔离**：在模拟 `⌘+C` 构造 `CGEvent` 时，显式将 `flags` 设为 `.maskCommand`（清除快捷键本身附带的 `⌥` / `⇧` 修饰位），避免目标应用收到 `⌥⇧⌘+C` 而忽略复制。
2. **剪贴板无痕保护**：
   - 备份 `NSPasteboard.general.pasteboardItems` 中所有项的全部 UTI 类型原始 `Data`。
   - 恢复原剪贴板时写入 `org.nspasteboard.TransientType` 标记，防止 Paste / Raycast / Maccy 等剪贴板管理器记录本次临时复制。
3. **PDF 文本断行清洗**（仅当识别来源为 PDF 类应用，且用户开启设置项「智能修复 PDF 换行」，默认开启）：
   - 保留连续双换行（`\n\n`）作为真实段落分隔。
   - 去除英文行末断词连字符加换行（`([A-Za-z])-\n([A-Za-z])` → `$1$2`）。
   - 将段内单个硬换行合并：若换行两侧均为 CJK 字符则直接拼接（不插多余空格），否则合并为单个空格。

### 3.2 来源上下文识别（可插拔 `SourceAdapter`）
依据锁定的 `frontmostApplication.bundleIdentifier` 路由到对应适配器：

| 来源类别 | 覆盖应用示例 | 提取机制 | 降级策略 |
| :--- | :--- | :--- | :--- |
| **Safari** | `com.apple.Safari` | 轻量 AppleScript 读取 `URL` + `name` | 无自动化权限时降级为 AX 窗口标题 |
| **Chromium 系浏览器** | Chrome / Arc / Edge / Brave / Vivaldi | 轻量 AppleScript 读取活跃 Tab `URL` + `title` | 无自动化权限时降级为 AX 窗口标题 |
| **Firefox** | `org.mozilla.firefox` | AX 读取窗口标题（去除 `— Mozilla Firefox` 后缀）并尝试从地址栏元素读取 URL | 拿不到 URL 时仅保留网页标题 |
| **PDF / 文献阅读器** | PDF Expert / Skim / Zotero / Adobe Acrobat / Preview | AX 读取焦点窗口 `kAXTitleAttribute`（清洗尾部应用名）与 `kAXDocumentAttribute`（解析 `file://` 本地路径） | 无 `AXDocument` 时以清洗后的窗口标题 + App 名兜底 |
| **通用应用** | 任意其他 macOS 应用 | AX 窗口标题 + `localizedName` | 仅记录 App 名 |

### 3.3 边界与错误处理
- **缺少辅助功能权限**：拦截捕获并拉起权限引导弹窗（提供一键打开系统设置按钮），不静默失败。
- **未选中文本或目标禁用复制**：弹出轻量错误 Toast（「未检测到选中文本」），不创建空高亮。
- **3 秒误触去重**：记录最近一次捕获的 `(canonical_key, normalized_quote, timestamp)`；3 秒内命中完全一致记录时跳过写入，弹出提示「该高亮已保存」。

---

## 4. 数据模型、存储与 Markdown 导出

### 4.1 存储路径与表结构（SQLite via GRDB）
数据库路径：`~/Library/Application Support/JustHighlights/library.sqlite`（启用 WAL 模式与外键约束）。

```sql
CREATE TABLE sources (
    id            TEXT PRIMARY KEY,          -- UUID
    kind          TEXT NOT NULL,             -- 'web' | 'pdf' | 'app'
    canonical_key TEXT NOT NULL UNIQUE,      -- 自动归并键
    title         TEXT NOT NULL,
    url           TEXT,
    file_path     TEXT,
    app_name      TEXT NOT NULL,
    app_bundle_id TEXT NOT NULL,
    created_at    REAL NOT NULL,             -- Unix timestamp
    updated_at    REAL NOT NULL
);

CREATE TABLE highlights (
    id         TEXT PRIMARY KEY,             -- UUID
    source_id  TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
    quote      TEXT NOT NULL,
    note       TEXT NOT NULL DEFAULT '',
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL
);

CREATE TABLE tags (
    id              TEXT PRIMARY KEY,        -- UUID
    name            TEXT NOT NULL,           -- 展示名（去首尾空白与前导 #）
    normalized_name TEXT NOT NULL UNIQUE     -- 小写规范名
);

CREATE TABLE highlight_tags (
    highlight_id TEXT NOT NULL REFERENCES highlights(id) ON DELETE CASCADE,
    tag_id       TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (highlight_id, tag_id)
);

CREATE VIRTUAL TABLE highlights_fts USING fts5(
    highlight_id UNINDEXED,
    quote,
    note,
    source_title,
    tokenize = 'trigram'
);
```

### 4.2 全文搜索策略（中英文友好）
- 查询词长度 ≥ 3 个字符时，走 `highlights_fts MATCH`（`trigram` 分词天然支持中文连续子串与英文前缀/子串搜索）。
- 查询词长度 1–2 个字符时（如单个中文词「系统」「架构」），自动回退为对 `quote`、`note`、`sources.title` 的 `LIKE '%query%'` 查询，保证短词零漏召回。
- 写入、编辑、合并、重命名来源及删除高亮时，在同一 SQLite 事务内同步维护 `highlights_fts`。

### 4.3 来源自动归并规则（`canonical_key`）
- **网页（`kind = web`）**：若有 URL，取协议小写 + 主机小写 + 路径 + 剔除常见追踪参数（`utm_*`、`fbclid`、`gclid`、`spm`、`ref`）并按 key 排序后的查询串，且去除 `#fragment`。格式：`web:<normalized_url>`。
- **本地 PDF（`kind = pdf`）**：若有 `file_path`，取标准展开后的绝对路径。格式：`file:<standardized_path>`。若无 `file_path`，回退为 `app:<bundle_id>:<cleaned_title>`。
- **通用应用（`kind = app`）**：格式：`app:<bundle_id>:<cleaned_title>`。
- **手动修正**：左栏提供「合并来源」操作（将来源 A 的全部 `highlights.source_id` 迁移到来源 B 并删除来源 A，单事务完成）。

### 4.4 高亮合并与 Undo 事务规格
支持两种触发入口，共用同一底层事务逻辑：
- **看板拖拽合并（2 条）**：顺序固定为「目标卡片 `target` 在前，拖入卡片 `dropped` 在后」。
- **列表多选合并（2 条及以上）**：按捕获时间 `created_at` 升序排列，取最早一条为 `target`，其余依次追加。

执行步骤：
1. **前置校验**：所有待合并高亮必须满足相同的 `source_id` 且无重复 ID，否则抛出 `MergeError.differentSources`。
2. **快照记录**：修改前读取所有参与合并高亮的完整快照（含各自正文、批注、标签 ID 列表、`created_at`、`updated_at`）。
3. **合并规则**（单 SQLite 事务）：
   - `quote` = 按顺序以空行 `\n\n` 拼接各条正文。
   - `note` = 过滤掉空批注后，按顺序以空行 `\n\n` 拼接（全为空则保持空字符串）。
   - `tags` = 所有参与高亮的标签 ID 取并集。
   - 保留 `target.id` 与 `target.created_at`，更新 `target.updated_at = now`；删除其余被合并记录，并同步更新 `highlights_fts`。
4. **Undo / Redo**：向主窗口 `UndoManager` 注册撤销动作——执行 `⌘Z` 时在单个 SQLite 事务内将 `target` 恢复为快照状态，重新插入所有被删除记录及其原标签关系，并同步更新 `highlights_fts`；同时注册对应的 Redo 动作支持 `⇧⌘Z`。

### 4.5 Markdown 复制与导出格式
- **单条复制（`Copy Markdown`）**：
  ```markdown
  > Reliability means continuing to work correctly, even when things go wrong.
  >
  > Designing for fault tolerance is better than preventing every fault.

  批注：区分 fault 与 failure。

  #distributed-systems #architecture
  — [Designing Data-Intensive Applications.pdf](file:///Users/name/Books/DDIA.pdf)
  ```
  （若批注或标签为空，则省略对应行；网页来源展示 `[标题](https://...)`，无 URL/路径时仅显示来源名。）
- **单来源 / 全量导出（`.md` 文件）**：
  文件名由清洗后的来源标题生成（冲突时追加短后缀），结构如下：
  ```markdown
  ---
  title: "Designing Data-Intensive Applications.pdf"
  source_type: pdf
  file: "/Users/name/Books/DDIA.pdf"
  app: "PDF Expert"
  tags: [architecture, distributed-systems]
  exported_at: "2026-12-07T17:10:00+11:00"
  ---

  # Designing Data-Intensive Applications.pdf

  > Reliability means continuing to work correctly, even when things go wrong.

  **Note:** Key distinction between fault vs failure.

  `#distributed-systems` `#architecture` · 2026-12-07 14:22

  ---
  ```

---

## 5. 模块架构边界与依赖方向

项目按 5 个职责单一的模块组织，严格遵守单向依赖（上层可依赖下层，下层绝不反向依赖上层）：

```mermaid
flowchart TD
    UI["UI (SwiftUI + AppKit NSPanel)"] --> Coord["CaptureCoordinator"]
    UI --> Storage["Storage (GRDB + FTS5)"]
    UI --> Core["CoreModel (纯模型 & 纯函数)"]
    Coord --> Capture["CaptureEngine (AX / CGEvent / Adapters)"]
    Coord --> Storage
    Coord --> Core
    Capture --> Core
    Storage --> Core
```

| 模块 | 职责 | 对外接口 | 依赖 |
| :--- | :--- | :--- | :--- |
| **`CoreModel`** | 领域实体（`Source`, `Highlight`, `Tag`, `CapturedPayload`, `HighlightMergeSnapshot`）与纯函数（`PDFTextCleaner`, `URLNormalizer`, `HighlightMerger`, `MarkdownExporter`） | 值类型 + 纯函数 | 仅 Foundation |
| **`Storage`** | SQLite 建表迁移、CRUD、来源归并、FTS5/短词检索、事务级合并与快照回滚 | `HighlightRepository` 协议 + `SQLiteHighlightRepository` | `CoreModel`, GRDB |
| **`CaptureEngine`** | 全局快捷键绑定、AX + 模拟复制文本提取、剪贴板无痕恢复、可插拔来源适配器注册表 | `HotkeyService`, `TextExtracting`, `SourceResolving`, `CaptureServicing` | `CoreModel`, AppKit/Carbon/ApplicationServices, KeyboardShortcuts |
| **`CaptureCoordinator`** | 编排快捷键回调、权限检查、3 秒防重、调用落盘并派发 UI 事件（Toast / QuickNote / Error） | `CaptureCoordinator` + `CaptureEvent` 流/回调 | `CoreModel`, `Storage`, `CaptureEngine` |
| **`UI`** | `MenuBarExtra`、不抢焦点 Toast 面板、快捷批注浮窗、三栏主窗口（含列表/看板切换与 `UndoManager`）、设置与 2 步权限引导 | SwiftUI Views + AppKit Panel Controllers | `CoreModel`, `Storage`, `CaptureCoordinator` |

---

## 6. 权限引导与本地开发签名约定

### 6.1 首次启动引导（2 步）
1. **辅助功能权限（必需）**：显示当前状态（未授权 / 已授权），提供「前往系统设置」按钮（跳转 `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`），每 1 秒轮询 `AXIsProcessTrusted()`，授权通过立即自动打勾。
2. **快捷键确认与试抓（即刻反馈）**：展示 `⌥⇧H` 与 `⌥⇧N` 的自定义控件，并提供一段内置示例文本，让用户当场划选试按一次以验证整条采集链路畅通。
- **自动化（Automation）权限**：不在引导期强制索要，在用户首次从浏览器触发抓取 URL 时由系统按需弹出；拒绝后平滑降级为窗口标题。

### 6.2 本地开发与开源分发要点
- **固定签名身份**：本地开发期使用钥匙串自签名证书或 Apple Development 证书固定代码签名，避免 Ad-hoc 签名每次重编导致 macOS TCC 辅助功能权限失效。
- **开源分发**：早期通过 GitHub Release 提供签名/源码构建方案（README 附 `xattr -cr` 说明及源码构建步骤）；后续有 Developer ID 时接入自动签名与公证（Notarization）。

---

## 7. 测试与验收策略

### 7.1 自动化单元测试（XCTest）
1. **`CoreModelTests`**：
   - `PDFTextCleaner`：英文连字符跨行断词、中文单换行无多余空格拼接、双换行分段保留、首尾空白裁剪。
   - `URLNormalizer`：移除 `#fragment` 与 `utm_*` 等追踪参数、保留业务 query 参数并稳定排序。
   - `HighlightMerger`：空行 `\n\n` 正文拼接、批注四种空/非空组合、标签并集去重。
   - `MarkdownExporter`：单条复制（含/不含批注、标签、URL/本地路径）与单来源完整 Frontmatter 导出。
2. **`StorageTests`（基于 SQLite `:memory:`）**：
   - 同 `canonical_key` 来源自动归并、手动合并两个来源。
   - 中英文 FTS5 搜索（≥ 3 字符）与短词（1–2 字符）`LIKE` 回退搜索。
   - 同来源高亮合并 + 快照精准 `Undo` 还原（校验正文、批注、标签、原 ID、时间戳及 FTS 索引全部恢复）；跨来源合并抛出 `differentSources`。
3. **`CaptureEngineTests` & `CaptureCoordinatorTests`（基于协议 Mock）**：
   - AX 读取成功时零剪贴板调用。
   - AX 为空时触发模拟复制、读取新值并恢复全部原始剪贴板项（附带 `TransientType`）。
   - 3 秒内同源同文触发防重跳过；超过 3 秒或内容变化正常保存。
   - 无辅助功能权限时发出权限缺失事件而不静默失败。

### 7.2 真机端到端手工验收清单
- [ ] **Safari / Chrome / Arc / Firefox**：划选网页文字 → `⌥⇧H` 静默保存，自动抓取网页标题与 URL（Firefox 至少拿到清洗后的标题），多次摘录归并到同一来源。
- [ ] **PDF Expert / Skim / Zotero / Preview**：划选跨行段落 → `⌥⇧H` 自动修复硬换行断词，提取文档标题（支持 `AXDocument` 的阅读器自动记录路径并可「Open Source / Reveal in Finder」）。
- [ ] **剪贴板无污染验证**：复制任意内容后触发 5 次高亮捕获，按 `⌘+V` 仍粘贴出原剪贴板内容，且剪贴板历史工具未出现多余条目。
- [ ] **捕获并批注**：按 `⌥⇧N`（或点击 Toast 的「添加批注」），输入批注与标签后 `⌘+Enter` 保存，主窗口即时刷新。
- [ ] **看板拖拽合并与撤销**：按 `⌘2` 自动隐藏左右栏进入多列卡片网格 → 拖动同源卡片 A 到卡片 B 松手合并（空行换行衔接）→ 按 `⌘Z` 完整还原为两条独立卡片 → 尝试拖跨来源卡片被拒绝并轻提示。
- [ ] **Markdown 导出**：单条 `Copy Markdown` 与单来源 `Export MD` 输出格式符合规范，可直接导入 Obsidian 正常渲染。
