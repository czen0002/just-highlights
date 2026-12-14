# JustHighlights 侧边栏多选来源（Sidebar Multi-Select Sources）设计规格

- **日期**：2026-12-14
- **状态**：待评审
- **目标范围**：
  1. 将主窗口左侧边栏（`SidebarView`）升级为支持原生多选（`⌘` 跳选 / `⇧` 连选）多个来源（`SOURCES`），其他分组（`全部高亮`、`无批注`、`TAGS`）保持互斥单选并自动收敛跨分组误选；
  2. 多选来源时，中栏（列表模式、看板模式及顶部全文搜索）实时合并展示所选全部来源的高亮并集，自动展示各高亮所属来源标签，并保持既有「仅同来源高亮允许合并」的保护；
  3. 侧边栏右键菜单与主窗口顶部 `Export MD` 按钮支持多选来源的批量操作：**批量删除所选来源**、**将所选多个来源合并为其中选定的 1 个目标来源**、**批量导出所选来源为多个独立 `.md` 文件**（复用 v1.6.0 可点击导出提示浮窗）。

---

## 1. 背景与目标

当前左侧边栏（`SidebarView`）的 `List(selection:)` 仅绑定单个 `HighlightFilter?`，`HighlightFilter` 也仅支持单个 `.source(UUID)`，导致用户无法同时选中多个来源：
- 无法跨多个相关网页/PDF 来源联合浏览、搜索或在看板视图中集中检视高亮；
- 清理或整理多个旧来源/重复来源时，只能逐个右键删除、逐个合并或全量导出，操作繁琐。

### 核心目标

- **macOS 原生多选交互**：在左侧栏 `SOURCES` 分组内支持原生 `⌘` 跳选与 `⇧` 范围连选，不引入额外的「勾选模式」或拆分多套列表。
- **确定性的跨分组收敛**：仅 `SOURCES` 允许多选；`全部高亮`、`无批注` 与 `TAGS` 维持互斥单选，通过纯函数选区归一器处理一切跨分组点击与空选场景。
- **联合筛选与搜索**：多选来源时，中栏顶部显示 `已选 N 个来源` 与合并后的高亮条数，列表与看板视图均展示所选来源的高亮并集（按 `created_at DESC, id DESC` 排序），顶部搜索框仅在所选来源范围内检索；各卡片自动显示其所属来源标识。
- **完整的批量来源管理**：
  - **批量删除**：右键菜单提供「删除所选来源」，弹窗快照待删来源列表并展示来源数与高亮总条数，确认后在单次 SQLite 事务内删除并同步 FTS5 索引与孤立标签。
  - **多来源合并**：右键菜单提供「合并所选来源…」，弹出选择窗口从**所选来源中**挑选 1 个保留作为目标来源（默认高亮条数最多者，条数相同时取侧边栏排在最前即最近更新者），在单次 SQLite 事务内迁移其余来源的高亮、删除原来源并刷新目标来源 FTS5 索引，合并后自动聚焦到目标来源。
  - **批量导出 Markdown**：侧边栏右键「导出所选来源为 Markdown」与中栏顶部 `Export MD` 按钮均弹出文件夹选择器，为每个所选来源各导出一个独立的 `.md` 文件（自动文件名去重），并复用现有可点击导出提示浮窗（单文件点击打开文件，多文件点击打开目标文件夹）。
- **单来源路径完全兼容**：保留 `HighlightFilter.source(UUID)` 及既有单来源仓储/ViewModel API 与菜单文案，确保所有现有功能与测试零破坏。

---

## 2. 非目标

- 不为 `TAGS` 分组增加多选筛选（保持单标签筛选）。
- 不支持「跨分组交集筛选」（例如同时选中多个来源与某个标签或「无批注」取交集）。
- 不为「删除来源 / 合并来源」实现 `⌘Z` 撤销（与既有单来源操作一致，统一采用确认弹窗或确认 Sheet 保护）。
- 不支持将多选来源合并导出为单个 `.md` 文件（统一采用「选择目录，每来源一个独立 `.md` 文件」模式，与「导出全部来源」一致）。
- 不新增侧边栏键盘 `Delete` / `Backspace` 快捷键删除来源（避免与搜索框或其他文本输入焦点冲突）。

---

## 3. 架构与数据流

```text
用户操作左侧栏 List（点击 / ⌘ 点击 / ⇧ 连选）
  ↓
SidebarView.selectionBinding (Binding<Set<SidebarSelectionItem>>)
  ↓
SidebarSelectionResolver.resolve(previous:next:)
  ├─ 空选 → HighlightFilter.all
  ├─ 仅 1 个来源 → HighlightFilter.source(id)
  ├─ ≥ 2 个来源 → HighlightFilter.sources(ids)
  └─ 非来源单项 / 跨分组收敛 → 对应单项或纯来源集合
       ↓
LibraryViewModel.filter 更新
  ↓
MainWindowContentView (.onChange(of: vm.filter)) → vm.reload()
  ├─ 裁剪已不存在的 sourceID（HighlightFilter.forSources(validIDs)）
  ├─ repository.fetchHighlights(filter:searchQuery:)
  │    └─ .sources(ids) → WHERE h.source_id IN (?, ...) [+ FTS5/LIKE 搜索]
  └─ 刷新中栏列表 / 看板（isSingleSourceFilter == false → 卡片自动显示来源名）

用户右键侧边栏或点击工具栏 Export MD
  ├─ 单来源 → 维持既有单来源菜单（重命名 / 合并到其他来源… / 导出单文件 / 删除来源）
  └─ 多选来源（count ≥ 2）
       ├─ 合并所选来源… → MergeMultipleSourcesSheet（从所选来源中选 1 个目标）
       │    └─ vm.mergeSources(from:into:) → 单 SQLite 事务迁移 + FTS 刷新 + filter 规范化
       ├─ 导出所选来源为 Markdown / 顶部 Export MD → NSOpenPanel 选目录
       │    └─ vm.exportSources(_:to:) → ExportService.exportSources → 可点击导出 Toast
       └─ 删除所选来源 → 二次确认 Alert（快照来源列表与高亮总数）
            └─ vm.deleteSources(ids:) → 单 SQLite 事务删除 + FTS 同步 + 清理孤立标签 + filter 规范化
```

---

## 4. 详细设计与改动边界

### 4.1 `Storage` 层

#### `Sources/Storage/HighlightRepository.swift`
- 扩展 `HighlightFilter`：
  ```swift
  public enum HighlightFilter: Hashable, Sendable {
      case all
      case unannotated
      case source(UUID)
      case sources(Set<UUID>)
      case tag(UUID)

      public static func forSources(_ ids: Set<UUID>) -> HighlightFilter {
          switch ids.count {
          case 0:
              return .all
          case 1:
              return .source(ids.first!)
          default:
              return .sources(ids)
          }
      }

      public var selectedSourceIDs: Set<UUID> {
          switch self {
          case .source(let id):
              return [id]
          case .sources(let ids):
              return ids
          case .all, .unannotated, .tag:
              return []
          }
      }
  }
  ```
- 在 `HighlightRepository` 协议新增批量来源方法（保留既有 `mergeSources(from:into:)` 单源重载与 `deleteSource(id:)`）：
  ```swift
  func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws
  func deleteSources(ids: Set<UUID>) throws
  ```

#### `Sources/Storage/SQLiteHighlightRepository.swift`
- **`fetchHighlights(filter:searchQuery:)`**：
  - 处理 `.sources(let sourceIDs)`：
    - 当 `sourceIDs.isEmpty` 时直接返回 `[]`（防御直接传入空集合的调用）；
    - 当 `sourceIDs.count == 1` 时生成 `h.source_id = ?`；
    - 当 `sourceIDs.count > 1` 时，将 `sourceIDs.map(\.uuidString).sorted()` 绑定到 `h.source_id IN (?, ?, ...)`，与后续 FTS5 / LIKE 搜索子句以 `AND` 组合，排序保持 `ORDER BY h.created_at DESC, h.id DESC`。
- **`mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws`**：
  - 在单次 `dbWriter.write { db in ... }` 事务中执行：
    1. 校验目标来源存在：`guard let targetSource = try fetchSource(db, id: targetSourceID) else { throw StorageError.sourceNotFound(targetSourceID) }`；
    2. 计算待迁出集合 `let movingIDs = sourceIDs.subtracting([targetSourceID])`，若 `movingIDs.isEmpty` 则直接返回（保留既有自合并 no-op 与目标不存在必抛错语义）；
    3. 按 `uuidString` 升序逐一校验 `movingIDs` 中每个来源均存在，任意缺失即抛出 `StorageError.sourceNotFound(missingID)` 并回滚事务；
    4. 按 `chunkSize = 500` 分块执行：
       - `UPDATE highlights SET source_id = ? WHERE source_id IN (?, ...)`；
       - `DELETE FROM sources WHERE id IN (?, ...)`；
    5. 更新目标来源时间戳 `UPDATE sources SET updated_at = ? WHERE id = ?`；
    6. 调用一次 `try refreshFTSForSource(db, sourceID: targetSourceID, sourceTitle: targetSource.title)` 同步目标来源下全部高亮的 `source_title` 索引。
  - 现有 `mergeSources(from sourceID: UUID, into targetSourceID: UUID)` 直接委托给 `try mergeSources(from: [sourceID], into: targetSourceID)`。
- **`deleteSources(ids: Set<UUID>) throws`**：
  - 若 `ids.isEmpty` 直接返回，不开启写事务。
  - 在单次 `dbWriter.write { db in ... }` 事务中：
    1. 将 `ids.map(\.uuidString).sorted()` 按 `chunkSize = 500` 分块执行：
       - `DELETE FROM highlights_fts WHERE highlight_id IN (SELECT id FROM highlights WHERE source_id IN (?, ...))`；
       - `DELETE FROM sources WHERE id IN (?, ...)`（外键 `ON DELETE CASCADE` 自动级联删除 `highlights` 与 `highlight_tags`）；
    2. 事务末尾执行一次 `try cleanupOrphanTags(db)`。
  - 集合中包含不存在的 `UUID` 时静默忽略（幂等、不抛错，与 `deleteSource(id:)` 及 `deleteHighlights(ids:)` 一致）。
  - 现有 `deleteSource(id: UUID)` 直接委托给 `try deleteSources(ids: [id])`。

#### `Sources/Storage/ExportService.swift`
- 新增批量导出子集来源方法：
  ```swift
  public static func exportSources(
      _ sourceIDs: Set<UUID>,
      from repo: any HighlightRepository,
      to directoryURL: URL,
      exportedAt: Date = Date()
  ) throws -> [URL]
  ```
  - 若 `sourceIDs.isEmpty` 直接返回 `[]`（不创建目录）。
  - 从 `try repo.fetchSourceSummaries()` 过滤 `sourceIDs.contains($0.id)`（保持侧边栏顺序、自动忽略已不存在的 ID）；若过滤后为空则返回 `[]`。
  - 复用内部共享方法 `exportSummaries(_:from:to:exportedAt:)` 创建目录并按 `MarkdownExporter.safeFileName(forTitle:existingNames:)` 去重逐个写出 `.md` 文件。
- 现有 `exportAllSources(from:to:exportedAt:)` 保留「先创建目标目录」的既有语义，随后委托给 `exportSummaries(...)`。

#### 测试桩同步
- 同步以下实现 `HighlightRepository` 协议的测试桩，补齐 `mergeSources(from: Set<UUID>, into:)` 与 `deleteSources(ids:)` 转发方法：
  - `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`（`FailingSaveRepository`）
  - `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`（`FailingDeleteRepository`、`FailingFetchHighlightRepository`）

---

### 4.2 `JustHighlightsUI` 选区归一与 ViewModel 层

#### `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`（新建）
- 定义侧边栏行标识：
  ```swift
  public enum SidebarSelectionItem: Hashable, Sendable {
      case all
      case unannotated
      case source(UUID)
      case tag(UUID)

      public var sourceID: UUID? {
          if case .source(let id) = self {
              return id
          }
          return nil
      }
  }
  ```
- 定义纯函数工具 `SidebarSelectionResolver`：
  1. `public static func items(for filter: HighlightFilter) -> Set<SidebarSelectionItem>`：
     - `.all` → `[.all]`
     - `.unannotated` → `[.unannotated]`
     - `.source(id)` → `[.source(id)]`
     - `.sources(ids)` → `ids.isEmpty ? [.all] : Set(ids.map { .source($0) })`
     - `.tag(id)` → `[.tag(id)]`
  2. `public static func resolve(previous: Set<SidebarSelectionItem>, next: Set<SidebarSelectionItem>) -> HighlightFilter`：
     - 若 `next.isEmpty` → 返回 `.all`；
     - 将 `next` 拆分为 `nextSourceIDs: Set<UUID>` 与 `nextNonSources: Set<SidebarSelectionItem>`；
     - 若 `nextNonSources.isEmpty` → 返回 `HighlightFilter.forSources(nextSourceIDs)`；
     - 若 `nextSourceIDs.isEmpty`（仅含非来源项）：
       - 令 `addedNonSources = nextNonSources.subtracting(previous)`；
       - 若 `addedNonSources.count == 1`，返回该唯一新增项对应的 `HighlightFilter`；
       - 否则若 `previous.count == 1`，且其唯一项仍在 `nextNonSources` 中，保持该项（避免跨非来源项 `⇧` 连选产生随机跳变）；
       - 否则按确定性顺序回退（`.all` > `.unannotated` > 按 `uuidString` 升序首个 `.tag`）；
     - 若同时包含来源与非来源项（跨分组混合）：
       - 令 `added = next.subtracting(previous)`，拆分为 `addedSourceIDs` 与 `addedNonSources`；
       - 若 `!addedNonSources.isEmpty && addedSourceIDs.isEmpty`（例如已选多个来源时 `⌘` 点击了 `无批注` 或 `#tag`）：切换为该非来源项（优先唯一新增项，否则确定性回退）；
       - 否则（例如原本在 `全部高亮` 上 `⌘`/`⇧` 点选来源，或 `⇧` 跨分界线选入了新来源）：剔除所有非来源项，返回 `HighlightFilter.forSources(nextSourceIDs)`。
  3. `public static func contextMenuSourceIDs(for items: Set<SidebarSelectionItem>) -> Set<UUID>`：
     - 若 `items.isEmpty` 或包含任何非来源项，返回 `[]`；
     - 否则返回提取出的所有来源 UUID 集合。
  4. `public static func defaultMergeTargetID(for sources: [SourceSummary]) -> UUID?`：
     - 在按侧边栏顺序排列的 `sources` 中选取 `highlightCount` 最大的来源；条数相同时保留排在更前面（即 `updatedAt` 最新）的来源（使用严格 `>` 更新最优解，避免 Swift `Array.max(by:)` 在平局时取末项）。

#### `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`
- **计算属性**：
  - `isSingleSourceFilter`：保持仅 `case .source = filter` 时为 `true`（`.sources` 时为 `false`，确保列表和看板展示来源名）。
  - `activeSourceSummary`：保持仅 `case .source(let id) = filter` 时返回对应 `SourceSummary`。
  - 新增 `public var selectedSourceSummaries: [SourceSummary]`：返回 `sources.filter { filter.selectedSourceIDs.contains($0.id) }`（严格保持侧边栏展示顺序）。
  - 更新 `currentHeaderTitle`：
    - `.sources(let sourceIDs)`：取有效计数 `let count = selectedSourceSummaries.isEmpty ? sourceIDs.count : selectedSourceSummaries.count`，返回 `"已选 \(count) 个来源"`。
- **`reload()` 选区裁剪**：
  - 新增 `.sources(let sourceIDs)` 分支：
    ```swift
    case .sources(let sourceIDs):
        let existingIDs = Set(fetchedSources.map(\.id))
        let normalized = HighlightFilter.forSources(sourceIDs.intersection(existingIDs))
        if normalized != filter {
            filter = normalized
        }
    ```
- **批量来源操作方法**：
  - `public func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID)`：
    - 计算 `let movingIDs = sourceIDs.subtracting([targetSourceID])`，若为空直接返回；
    - 调用 `try repository.mergeSources(from: movingIDs, into: targetSourceID)`；
    - 对 `movingIDs` 中每个 ID 调用 `clearLocalFileStatus(for:)`；
    - 更新 `filter`：
      - 若 `case .source(let currentID) = filter, movingIDs.contains(currentID)` → `filter = .source(targetSourceID)`；
      - 若 `case .sources(let activeIDs) = filter, !activeIDs.isDisjoint(with: movingIDs)` → `filter = HighlightFilter.forSources(activeIDs.subtracting(movingIDs).union([targetSourceID]))`；
    - 执行一次 `reload()` 与一次 `onMutation?()`；
    - 异常时设置 `bannerNotice = "合并来源失败：\(error.localizedDescription)"`（不改原 `filter` 与本地文件状态缓存）。
    - 现有 `mergeSources(from sourceID: UUID, into targetSourceID: UUID)` 直接委托给 `mergeSources(from: [sourceID], into: targetSourceID)`。
  - `public func deleteSources(ids: Set<UUID>)`：
    - 若 `ids.isEmpty` 直接返回；
    - 调用 `try repository.deleteSources(ids: ids)`；
    - 对 `ids` 中每个 ID 调用 `clearLocalFileStatus(for:)`；
    - 更新 `filter`：
      - 若 `case .source(let currentID) = filter, ids.contains(currentID)` → `filter = .all`；
      - 若 `case .sources(let activeIDs) = filter, !activeIDs.isDisjoint(with: ids)` → `filter = HighlightFilter.forSources(activeIDs.subtracting(ids))`；
    - 执行一次 `reload()` 与一次 `onMutation?()`；
    - 异常时设置 `bannerNotice = "删除来源失败：\(error.localizedDescription)"`。
    - 现有 `deleteSource(id: UUID)` 直接委托给 `deleteSources(ids: [id])`。
  - `public func exportSources(_ sourceIDs: Set<UUID>, to directoryURL: URL)`：
    - 调用 `let exportedURLs = try ExportService.exportSources(sourceIDs, from: repository, to: directoryURL)`；
    - 与 `exportAllSources(to:)` 共用内部方法 `applyBatchExportNotice(exportedURLs:directoryURL:)`：
      - `0` 个 → `bannerNotice = "当前没有可导出的来源"`（不可点击错误提示）；
      - `1` 个 → 可点击成功浮窗 `"已导出 1 个 Markdown 文件"` / `"点击打开文件"` / `.file(exportedURLs[0])` / 3.5 秒；
      - `≥ 2` 个 → 可点击成功浮窗 `"已导出 \(exportedURLs.count) 个 Markdown 文件"` / `"点击打开文件夹"` / `.directory(directoryURL)` / 3.5 秒；
    - 异常时设置 `bannerNotice = "导出失败：\(error.localizedDescription)"`。
- **`LibraryExportPanels`**：
  - 新增 `static func exportSources(_ sources: [SourceSummary], using vm: LibraryViewModel)`：打开 `NSOpenPanel`（仅选目录、允许建目录、单选），标题 `"导出所选来源为 Markdown"`，提示文案 `"请选择用于保存 \(sources.count) 个 Markdown 文件的文件夹"`，按钮 `"导出到此处"`，确认后调用 `vm.exportSources(Set(sources.map(\.id)), to: directoryURL)`。

---

### 4.3 `JustHighlightsUI` 视图层

#### `Sources/JustHighlightsUI/Views/SidebarView.swift`
- 选区绑定改为 `Binding<Set<SidebarSelectionItem>>`：
  ```swift
  private var selectionBinding: Binding<Set<SidebarSelectionItem>> {
      Binding(
          get: { SidebarSelectionResolver.items(for: vm.filter) },
          set: { newValue in
              let previous = SidebarSelectionResolver.items(for: vm.filter)
              vm.filter = SidebarSelectionResolver.resolve(previous: previous, next: newValue)
          }
      )
  }
  ```
- 所有行的 `.tag(...)` 统一迁移为 `SidebarSelectionItem`：
  - `.tag(SidebarSelectionItem.all)`
  - `.tag(SidebarSelectionItem.unannotated)`
  - `.tag(SidebarSelectionItem.source(summary.id))`
  - `.tag(SidebarSelectionItem.tag(summary.id))`
- 移除 `SOURCES` 行内的 `.contextMenu { ... }`，改为挂载在 `List` 上的 `.contextMenu(forSelectionType: SidebarSelectionItem.self) { items in ... }`：
  - 通过 `SidebarSelectionResolver.contextMenuSourceIDs(for: items)` 提取来源 ID，并按 `vm.sources` 顺序映射为 `summaries: [SourceSummary]`；
  - `summaries.isEmpty`：不输出任何菜单项（右键非来源行或空白区无右键菜单）；
  - `summaries.count == 1`：展示原有 4 项单来源菜单（`重命名来源`、`合并到其他来源…`、`导出为 Markdown`、`删除来源`）；
  - `summaries.count > 1`：展示多来源批量菜单：
    - `Button("合并所选来源…")`：设置 `batchMergeTargetID = SidebarSelectionResolver.defaultMergeTargetID(for: summaries)` 并打开 `batchMergeContext = BatchMergeContext(sources: summaries)`；
    - `Button("导出所选来源为 Markdown")`：调用 `LibraryExportPanels.exportSources(summaries, using: vm)`；
    - `Divider()`；
    - `Button("删除所选来源", role: .destructive)`：快照 `pendingDeleteSources = summaries` 并置 `isConfirmingDeleteSources = true`。
- **多来源合并弹窗 `MergeMultipleSourcesSheet`**：
  - 复用现有 `MergeSourceSheet` 的视觉规范（`width: 440`、`List(..., selection: $selectedTargetID)` 高度 `200`、`.listStyle(.bordered(alternatesRowBackgrounds: true))`、图标 + 标题 + `N 条` 计数）。
  - 标题 `"合并所选来源"`；动态说明文案：选定目标时显示 `"选择要保留的目标来源，其余 \(movingSources.count) 个来源中的 \(movingHighlightCount) 条高亮将迁移至目标来源并删除原来源。"`，未选定目标时显示通用提示并禁用「合并」按钮。
  - 确认后调用 `vm.mergeSources(from: Set(context.sources.map(\.id)), into: targetID)` 并关闭弹窗。
- **统一删除来源确认弹窗（快照保护）**：
  - 使用 `@State private var pendingDeleteSources: [SourceSummary] = []` 与 `@State private var isConfirmingDeleteSources: Bool = false`（与 `HighlightListView` 模式一致，避免关闭动画期间文案闪烁）：
    - 单来源（`count == 1`）：标题 `"删除来源"`，文案 `"确定要删除「\(summary.source.title)」及其包含的 \(summary.highlightCount) 条高亮吗？此操作无法撤销。"`；
    - 多来源（`count > 1`）：标题 `"删除所选来源"`，文案 `"确定要删除所选的 \(pendingDeleteSources.count) 个来源及其包含的 \(totalHighlights) 条高亮吗？此操作无法撤销。"`；
    - 确认时统一调用 `vm.deleteSources(ids: Set(pendingDeleteSources.map(\.id)))`。

#### `Sources/JustHighlightsUI/Views/MainWindowView.swift`
- 更新 `headerBar` 中的 `Export MD` 按钮动作与 tooltip：
  - `if let activeSource = vm.activeSourceSummary` → `LibraryExportPanels.exportSource(activeSource.source, using: vm)`（tooltip `"导出当前来源为 Markdown"`）；
  - `else if vm.selectedSourceSummaries.count > 1` → `LibraryExportPanels.exportSources(vm.selectedSourceSummaries, using: vm)`（tooltip `"导出所选来源为 Markdown"`）；
  - `else` → `LibraryExportPanels.exportAllSources(using: vm)`（tooltip `"导出全部来源为 Markdown"`）。

#### 中栏视图（无需修改代码）
- `HighlightListView` 与 `BoardGridView` 均已通过 `!vm.isSingleSourceFilter` 控制是否展示每条高亮的来源副标题/角标，且 `LibraryViewModel.canMerge(ids:)` 与 `mergeDrag` 已按每条高亮各自的 `source.id` 做同源校验，因此在多选来源模式下自动展现正确行为。

---

## 5. 边界与异常场景矩阵

| 场景 | 预期行为 |
| --- | --- |
| 在 `SOURCES` 中点击 A，再 `⌘` 点击 B | `filter` 变为 `.sources({A, B})`，中栏标题显示 `已选 2 个来源`，展示 A 与 B 的高亮并集且每条卡片显示各自来源名 |
| 在 `SOURCES` 中点击 A，再 `⇧` 点击 C | `filter` 变为 `.sources({A, B, C})`，连续选中范围内全部来源 |
| 已选 `{A, B}` 时 `⌘` 点击 A 取消选中 | `filter` 规范化为 `.source(B)`，中栏标题切为 B 的标题，恢复单来源视图 |
| 仅选 `{B}` 时 `⌘` 点击 B 取消选中 | 空集合自动回退为 `.all`（「全部高亮」） |
| 在「全部高亮」下按 `⌘` 点选 A，或 `⇧` 连选至 B | 归一器剔除 `.all`/`无批注`，分别收敛为 `.source(A)` 与 `.sources({A, B})` |
| 已选 `{A, B}` 时按 `⌘` 点击「无批注」或 `#tag` | 归一器识别新增纯非来源项，切换为 `.unannotated` 或 `.tag(id)` |
| 已选 `{A, B}` 时右键未选中的 C | `.contextMenu(forSelectionType:)` 仅传入 `{.source(C)}`，弹出单来源菜单，操作仅作用于 C，不影响 `{A, B}` |
| 已选 `{A, B}` 时右键 A 或 B | 传入 `{.source(A), .source(B)}`，弹出多来源批量菜单（合并所选来源… / 导出所选来源为 Markdown / 删除所选来源） |
| 右键「全部高亮」「无批注」或任意 `#tag` | `contextMenuSourceIDs` 返回空集合，不弹出右键菜单 |
| 多选 `{A, B, C}` 合并，选择保留 A | B、C 的高亮迁至 A，B、C 删除，A 的 FTS5 `source_title` 更新，当前 `filter` 自动收敛为 `.source(A)` |
| 多选 `{A, B}` 删除并确认 | 单事务删除 A、B 及关联高亮/FTS5 索引/孤立标签，`filter` 回退为 `.all` |
| 多选 `{A, B, C}` 期间外部删除了 B（或 B 与 C） | `reload()` 自动将 `filter` 收敛为 `.sources({A, C})`（或 `.source(A)`）；若全被删则回退为 `.all` |
| 多选 `{A, B}` 时在搜索框输入关键词 | 仅在 A 与 B 两个来源的高亮中执行 FTS5/LIKE 搜索 |
| 多选 `{A, B}` 时在列表/看板尝试跨来源合并两条高亮 | 沿用既有保护：列表右键「合并所选高亮」禁用，看板拖拽拒绝并提示「仅支持合并同一来源的高亮」；同一来源的两条高亮仍可正常合并 |
| 多选 `{A, B}` 点击右键「导出所选来源为 Markdown」或顶部 `Export MD` | 弹出目录选择器，在目标目录写出 A 与 B 两个独立 `.md` 文件并弹出可点击浮窗「已导出 2 个 Markdown 文件 / 点击打开文件夹」 |
| 批量删除或批量合并期间数据库写入报错 | 事务回滚，保留原 `filter` 与选区，通过 `bannerNotice` 弹出错误提示 Toast，且不触发 `onMutation` |

---

## 6. 测试与验证策略

### 6.1 存储与导出层单元测试
- **`Tests/StorageTests/StorageCRUDTests.swift`**：
  - `fetchHighlightsSupportsMultiSourceFilterAndEmptySources`：验证 `.sources({A, B})` 返回两来源高亮并集（排除 C）、保持倒序、叠加搜索词生效，以及 `.sources([])` 返回 `[]`。
  - `batchDeleteSourcesTransactionsFTSAndOrphanTags`：验证 `deleteSources(ids:)` 单事务删除多个来源及关联高亮、同步清除 `highlights_fts`、仅清理孤立标签保留共享标签、保留未删来源，以及空集与包含不存在 ID 的幂等行为。
  - `batchDeleteSourcesChunksOver500IDs`：验证 >500 来源分块删除的完整性（可选用轻量批量写入验证跨 500 边界）。
  - `batchMergeSourcesMovesHighlightsUpdatesFTSAndValidatesInputs`：验证 `mergeSources(from: {A, B, C}, into: C)` 在单事务内迁移 A、B 高亮至 C、删除 A 与 B、更新 C 的 FTS5 `source_title`；验证仅传目标自身（`from: {C}, into: C`）为安全 no-op；验证目标不存在或任一待迁出来源不存在时抛出 `StorageError.sourceNotFound` 且事务回滚不破坏原数据。
- **`Tests/StorageTests/StorageMergeAndExportTests.swift`**：
  - `exportSourcesWritesOnlySelectedSubsetWithSafeDeduplicatedFileNames`：验证 `ExportService.exportSources` 仅导出所选子集、忽略不存在的 ID、同名来源自动文件名去重，以及空集合返回 `[]` 且不创建目录。

### 6.2 选区归一与 ViewModel 单元测试
- **`Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`**（新建）：
  - **选区归一器（`SidebarSelectionResolver`）**：
    - `items(for:)` 覆盖 `.all` / `.unannotated` / `.source` / `.sources` / `.sources([])` / `.tag`。
    - `resolve(previous:next:)` 覆盖空选回退、单来源、多来源 `⌘`/`⇧` 累加与取消、从非来源跨区选来源、从多来源 `⌘` 切回非来源、多非来源跨区保护。
    - `contextMenuSourceIDs(for:)` 覆盖纯来源单选/多选、空选与含非来源项。
    - `defaultMergeTargetID(for:)` 覆盖按高亮数最高优先、条数相同时按侧边栏顺序取最前者、空数组返回 `nil`。
  - **ViewModel 多选流程（`LibraryViewModel`）**：
    - 多选来源下 `isSingleSourceFilter == false`、`activeSourceSummary == nil`、`selectedSourceSummaries` 按侧边栏顺序返回、`currentHeaderTitle == "已选 N 个来源"`、联合筛选与搜索结果正确。
    - `reload()` 在部分/全部所选来源被外部删除时正确收敛为剩余 `.sources` / `.source` / `.all`。
    - `mergeSources(from:into:)` 合并多来源后：`onMutation` 仅调用 1 次、被迁出来源的 `sourceFileStatuses` 被清理、`filter` 从 `.sources({A, B, C})` 自动收敛为 `.source(A)`；失败时设置 `"合并来源失败：..."` 错误提示且不改选区。
    - `deleteSources(ids:)` 删除多来源后：`onMutation` 仅调用 1 次、被删来源的 `sourceFileStatuses` 被清理、`filter` 正确收敛（全删回退 `.all`，删部分剩余收敛）；空集 no-op；失败时设置 `"删除来源失败：..."` 错误提示且不改选区。
    - `exportSources(_:to:)` 导出 2 个来源时产生可点击目录通知（`"已导出 2 个 Markdown 文件"` / `"点击打开文件夹"` / `.directory(dir)` / 3.5 秒）；仅 1 个有效来源时产生可点击文件通知；空集或全无效 ID 产生 `"当前没有可导出的来源"` 非可点击错误提示。

### 6.3 构建与真机验证
- 运行 `swift test` 全量通过且项目目标 0 警告。
- 运行 `./scripts/bundle-app.sh` 打包验证。
- 真机手动验证：
  - 左侧栏 `⌘` 跳选 / `⇧` 连选多个来源，确认中栏实时合并显示高亮与来源标签、标题显示 `已选 N 个来源`、搜索与看板切换正常；
  - 跨分组点击「全部高亮」「无批注」「标签」确认自动收敛无异常残留；
  - 右键多选来源测试「合并所选来源…」「导出所选来源为 Markdown」「删除所选来源」，以及右键未选中来源确认仅作用于该单项；
  - 多选来源时点击中栏顶部 `Export MD` 确认仅导出所选来源，并点击导出浮窗验证在 Finder 中打开目标文件夹。
