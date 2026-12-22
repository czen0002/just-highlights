# JustHighlights 三维度正交组合筛选（批注范围 × 来源 × 标签）设计规格

- **日期**：2026-12-22
- **状态**：已确认设计，待用户规格复核
- **目标范围**：将现有互斥的 `HighlightFilter` 演进为「批注范围（AnnotationScope）× 来源（Sources）× 标签（Tags）」三维度正交组合筛选；支持多来源（OR）× 多标签（AND）× 未批注（预留未来扩展「已批注」）同时激活；同步升级侧边栏、收起态顶栏弹窗、展开态可逐项关闭的筛选胶囊条、列表/看板空态与三语本地化。

---

## 1. 背景与目标

当前 `HighlightFilter`（`Sources/Storage/HighlightRepository.swift`）是一个扁平互斥枚举（`.all` / `.unannotated` / `.source(UUID)` / `.sources(Set<UUID>)` / `.tag(UUID)`），导致用户无法同时激活来源筛选与标签筛选（例如查看某篇 PDF 下带有 `#AI` 的高亮），也无法在已选来源或标签的范围内进一步筛选「未批注」高亮。

### 核心目标

1. **三维度正交组合筛选**：
   - **维度 1 — 批注范围（`AnnotationScope`）**：当前包含 `.all` 与 `.unannotated`，以枚举建模，未来新增 `.annotated`（已批注）时无需改动组合逻辑。
   - **维度 2 — 来源（`sourceIDs: Set<UUID>`）**：支持单选与多选（沿用现有 `⌘`-点击 / `⇧`-连选），来源组内为 **OR** 语义（`source_id IN (...)`）。
   - **维度 3 — 标签（`tagIDs: Set<UUID>`）**：支持单选与多选，标签组内为 **AND 交集**语义（单条高亮必须同时拥有全部已选标签）。
   - 三个维度之间以及关键词搜索（`searchQuery`）之间均为 **AND 交集**。
2. **自然、零负担的点击与清除交互**：
   - 侧边栏「全部高亮」仅在无任何筛选时高亮，点击一键清空三维度。
   - 侧边栏「未批注」点击切换开关，保留已选来源与标签。
   - 侧边栏标签芯片与收起态标签弹窗均为**直接单击切换多选/取消**（无需按 `⌘`）；收起态标签弹窗点击标签后保持打开以便连选。
   - 侧边栏与收起态来源弹窗沿用现有单击单选、`⌘`-多选、`⇧`-连选；当仅选中 1 个来源时，再次单击该来源可取消来源筛选（保留标签与未批注）。
3. **清晰可见的激活态反馈与空态**：
   - 侧边栏展开时，顶栏左侧展示**可逐项点 `×` 关闭的筛选胶囊条**（多来源聚合成单个 `已选 N 个来源 ×` 胶囊，无下拉菜单；每个标签独立显示 `#tag ×` 胶囊；≥ 2 个胶囊时附带「清除」按钮），避免滚动侧边栏后遗忘已激活条件。
   - 侧边栏收起时，顶栏四个独立按钮（`全部高亮` / `未批注` / `来源 ▾` / `标签 ▾`）按各自维度独立高亮，可同时激活。
   - 列表与看板在「组合筛选交集为空」时展示专用的筛选空态与「清除筛选条件」按钮，而非误显首次引导文案。
4. **保持全库计数稳定**：侧边栏来源、标签与资料库行旁的数字始终显示全库总数，不随其他维度动态跳动或隐藏条目。

---

## 2. 非目标

- 本次不实现「已批注（Annotated）」资料库入口与 SQL 查询，仅在 `AnnotationScope` 枚举模型上预留自然扩展点。
- 不实现侧边栏动态分面计数（Faceted Counts）。
- 不修改数据库表结构（Schema）或新增迁移脚本（现有 `highlights`、`sources`、`tags`、`highlight_tags` 与 `highlights_fts` 索引已完全支持三维度查询）。
- 不改动 Markdown 导出粒度的业务定义（`ExportService` 仍按来源导出完整 Markdown，不按标签过滤导出内容）。
- 不在展开态聚合多来源胶囊上添加下拉子菜单。

---

## 3. 数据模型与 SQLite 查询层（`Sources/Storage`）

### 3.1 `AnnotationScope` 与 `HighlightFilter`（`Sources/Storage/HighlightRepository.swift`）

```swift
public enum AnnotationScope: Hashable, Sendable {
    case all
    case unannotated
    // 未来可直接扩展: case annotated
}

public struct HighlightFilter: Hashable, Sendable {
    public var annotationScope: AnnotationScope
    public var sourceIDs: Set<UUID>
    public var tagIDs: Set<UUID>

    public init(
        annotationScope: AnnotationScope = .all,
        sourceIDs: Set<UUID> = [],
        tagIDs: Set<UUID> = []
    ) {
        self.annotationScope = annotationScope
        self.sourceIDs = sourceIDs
        self.tagIDs = tagIDs
    }
}
```

#### 便捷属性与静态构造器

- **状态属性**：
  - `public var isAll: Bool`：`annotationScope == .all && sourceIDs.isEmpty && tagIDs.isEmpty`
  - `public var hasActiveFilters: Bool`：`!isAll`
  - `public var selectedSourceIDs: Set<UUID>`：返回 `sourceIDs`（保持已有属性名兼容）
  - `public var selectedTagIDs: Set<UUID>`：返回 `tagIDs`
- **静态构造器**（与既有 `.all` / `.unannotated` / `.source(_:)` / `.sources(_:)` / `.tag(_:)` 语法保持兼容）：
  - `public static let all = HighlightFilter()`
  - `public static let unannotated = HighlightFilter(annotationScope: .unannotated)`
  - `public static func source(_ id: UUID) -> HighlightFilter` → `HighlightFilter(sourceIDs: [id])`
  - `public static func sources(_ ids: Set<UUID>) -> HighlightFilter` → `HighlightFilter(sourceIDs: ids)`
  - `public static func forSources(_ ids: Set<UUID>) -> HighlightFilter` → `HighlightFilter(sourceIDs: ids)`
  - `public static func tag(_ id: UUID) -> HighlightFilter` → `HighlightFilter(tagIDs: [id])`
  - `public static func tags(_ ids: Set<UUID>) -> HighlightFilter` → `HighlightFilter(tagIDs: ids)`
- **正交纯函数变换方法**（仅修改目标维度，原样保留其余两维）：
  - `public func togglingUnannotated() -> HighlightFilter`：`.unannotated` ↔ `.all`
  - `public func clearingAnnotationScope() -> HighlightFilter`：`annotationScope = .all`
  - `public func settingSources(_ ids: Set<UUID>) -> HighlightFilter`：`sourceIDs = ids`
  - `public func clearingSources() -> HighlightFilter`：`sourceIDs = []`
  - `public func togglingTag(_ id: UUID) -> HighlightFilter`：存在则移除，不存在则插入
  - `public func clearingTags() -> HighlightFilter`：`tagIDs = []`

> **历史行为收敛说明**：旧枚举中 `HighlightFilter.sources([])` 在 `SQLiteHighlightRepository` 里会提前返回空数组 `[]`，而 `HighlightFilter.forSources([])` 返回 `.all`。演进为结构体后，`HighlightFilter.sources([]) == HighlightFilter.forSources([]) == HighlightFilter.all`，空 `sourceIDs` 统一表示“不限制来源”，需同步更新原 `StorageCRUDTests` 中的该条断言。

### 3.2 SQLite 组合查询（`Sources/Storage/SQLiteHighlightRepository.swift`）

`HighlightRepository.fetchHighlights(filter:searchQuery:)` 协议签名保持不变。实现中按四个独立条件块依次向 `clauses` / `arguments` 追加并以 `AND` 连接：

1. **批注范围维度**：
   - `filter.annotationScope == .unannotated`：
     `TRIM(h.note, ' ' || char(9) || char(10) || char(13)) = ''`
2. **来源维度**：
   - `!filter.sourceIDs.isEmpty`：
     - `count == 1`：`h.source_id = ?`
     - `count > 1`：按 `uuidString` 排序后生成 `h.source_id IN (?, ?, ...)`（组内 OR）
3. **标签维度（组内 AND 交集）**：
   - `!filter.tagIDs.isEmpty`：
     对 `filter.tagIDs.map(\.uuidString).sorted()` 中每一个 `tagID` 追加一条子句：
     ```sql
     EXISTS (
         SELECT 1 FROM highlight_tags ht
         WHERE ht.highlight_id = h.id AND ht.tag_id = ?
     )
     ```
4. **搜索维度**：
   - 沿用现有 `SearchQueryBuilder.strategy(for: searchQuery)` 生成 FTS5 `INNER JOIN highlights_fts` 与/或 `LIKE` 子句，继续以 `AND` 叠加。

排序保持 `ORDER BY h.created_at DESC, h.id DESC`。

---

## 4. 状态管理、交互规则与边界收敛

### 4.1 侧边栏交互（`Sources/JustHighlightsUI/Views/SidebarView.swift`）

| 区域 | 高亮判断 | 点击行为 | 保留维度 |
| --- | --- | --- | --- |
| 全部高亮 | `vm.filter.isAll` | `vm.filter = .all`；`anchorSourceID = nil` | 无（全清空） |
| 未批注 | `vm.filter.annotationScope == .unannotated` | `vm.filter = vm.filter.togglingUnannotated()` | 保留 `sourceIDs`、`tagIDs`、`anchorSourceID` |
| 来源行（普通单击） | `vm.filter.sourceIDs.contains(id)` | 若 `current.sourceIDs == [id]` 则清空 `sourceIDs`（`anchorSourceID = nil`）；否则设为 `[id]`（`anchorSourceID = id`） | 保留 `annotationScope`、`tagIDs` |
| 来源行（`⌘`-单击） | 同上 | 在 `current.sourceIDs` 中切换 `id` 并更新 `anchorSourceID` | 保留 `annotationScope`、`tagIDs` |
| 来源行（`⇧`-单击 / `⌘+⇧`-单击） | 同上 | 以 `anchorSourceID` 到 `clickedID` 做闭区间选择（带 `⌘` 时与原 `sourceIDs` 求并集） | 保留 `annotationScope`、`tagIDs` |
| 标签芯片（单击） | `vm.filter.tagIDs.contains(id)` | `vm.filter = vm.filter.togglingTag(id)`（直接多选/取消，无需 `⌘`） | 保留 `annotationScope`、`sourceIDs`、`anchorSourceID` |

- `SidebarSourceClickResolver.nextFilter(...)` 统一在 `current` 上通过 `settingSources(...)` 产出新 `HighlightFilter`，保证任何来源操作都不会意外覆盖 `annotationScope` 或 `tagIDs`。
- `SidebarSourceClickResolver.contextMenuTarget(...)` 逻辑保持不变：右键某来源时，仅当 `activeFilter.sourceIDs.count > 1` 且包含该来源时弹出多源菜单，否则弹出单源菜单。

### 4.2 `SidebarSelectionResolver` 演进（`Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`）

- `items(for filter: HighlightFilter) -> Set<SidebarSelectionItem>`：
  - `filter.isAll` → 返回 `[.all]`；
  - 否则按激活维度组装：`annotationScope == .unannotated` 加入 `.unannotated`；`sourceIDs` 映射加入 `.source(id)`；`tagIDs` 映射加入 `.tag(id)`。
- 保留 `contextMenuSourceIDs(for:)` 与 `defaultMergeTargetID(for:)` 的既有语义。
- 删除旧的 `SidebarSelectionResolver.resolve(previous:next:)`（原方法仅用于旧版 `List(selection:)` 互斥冲突裁决，侧边栏现已改由按钮点击与 `HighlightFilter` 纯函数直接驱动）；`SidebarSourceClickResolver` 与 `MainWindowContentView` 直接使用 `HighlightFilter` 的纯函数变换方法，不再经由 `items → resolve` 绕行。

### 4.3 收起态顶栏与弹窗交互（`Sources/JustHighlightsUI/Views/MainWindowView.swift`）

- **`全部高亮` 芯片**：`isSelected: vm.filter.isAll`；点击关闭两个弹窗并执行 `vm.filter = .all`。
- **`未批注` 芯片**：`isSelected: vm.filter.annotationScope == .unannotated`；点击关闭两个弹窗并执行 `vm.filter = vm.filter.togglingUnannotated()`。
- **`来源 ▾` 芯片与 `CollapsedSourcesPopoverView`**：
  - `isSelected: !vm.filter.sourceIDs.isEmpty`；
  - 「全部来源」行：`isSelected: vm.filter.sourceIDs.isEmpty`；点击调用 `vm.filter = vm.filter.clearingSources()` 并关闭弹窗（保留 `annotationScope` 与 `tagIDs`）；
  - 来源行：`resolveSourcePopoverTap(currentFilter:tappedSourceID:isCommandPressed:)`：
    - `isCommandPressed == true`：在 `currentFilter.sourceIDs` 中切换 `tappedSourceID`，返回 `shouldDismissPopover = false`；
    - `isCommandPressed == false`：若 `currentFilter.sourceIDs == [tappedSourceID]` 则调用 `clearingSources()`，否则调用 `settingSources([tappedSourceID])`，均返回 `shouldDismissPopover = true`。
- **`标签 ▾` 芯片与 `CollapsedTagsPopoverView`**：
  - `isSelected: !vm.filter.tagIDs.isEmpty`；
  - `resolveTagPopoverTap(currentFilter: HighlightFilter, tappedTagID: UUID?) -> (nextFilter: HighlightFilter, shouldDismissPopover: Bool)`（与 `resolveSourcePopoverTap` 保持对称）：
    - `tappedTagID == nil`（「全部标签」行）：返回 `(currentFilter.clearingTags(), true)`（仅清空标签维度，保留 `annotationScope` 与 `sourceIDs`，并关闭弹窗）；
    - `tappedTagID == id`（标签行）：返回 `(currentFilter.togglingTag(id), false)`（直接多选/取消且**保持弹窗打开**，方便连续勾选多个标签）。
  - 「全部标签」行 `isSelected: vm.filter.tagIDs.isEmpty`；各标签行 `isSelected: vm.filter.tagIDs.contains(summary.id)`。

### 4.4 `LibraryViewModel` 状态收敛与关联动作（`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`）

1. **单源与已选来源属性**：
   - `isSingleSourceFilter`：`filter.sourceIDs.count == 1`
   - `activeSourceSummary`：当 `filter.sourceIDs.count == 1` 时返回 `sources.first(where: { $0.id == onlyID })`，否则 `nil`
   - `selectedSourceSummaries`：按 `sources`（侧边栏顺序）过滤出 `filter.sourceIDs` 中的项
   - `selectedTagSummaries`（新增）：按 `tags`（侧边栏顺序）过滤出 `filter.tagIDs` 中的项，供展开态胶囊条、收起态标题与 `headerTitle` 复用，保证顺序确定稳定。
2. **`reload()` 自动裁剪失效 ID**：
   - 计算 `existingSourceIDs = Set(fetchedSources.map(\.id))` 与 `existingTagIDs = Set(fetchedTags.map(\.id))`；
   - `prunedFilter = HighlightFilter(annotationScope: filter.annotationScope, sourceIDs: filter.sourceIDs.intersection(existingSourceIDs), tagIDs: filter.tagIDs.intersection(existingTagIDs))`；
   - 若 `prunedFilter != filter`，更新 `filter = prunedFilter`（保留其余有效维度，避免整个筛选退回 `.all`）。
3. **`mergeSources(from:into:)` 与 `deleteSources(ids:)`**：
   - `mergeSources`：若 `!filter.sourceIDs.isDisjoint(with: movingIDs)`，更新为 `filter.settingSources(filter.sourceIDs.subtracting(movingIDs).union([targetSourceID]))`（保留 `annotationScope` 与 `tagIDs`）；
   - `deleteSources`：若 `!filter.sourceIDs.isDisjoint(with: ids)`，更新为 `filter.settingSources(filter.sourceIDs.subtracting(ids))`（保留 `annotationScope` 与 `tagIDs`）。
4. **Inspector「前往来源」与 `focusHighlight(id:)`**：
   - `focusHighlight(id:)` 仍设置 `searchQuery = ""` 与 `filter = .source(detail.source.id)`（主动清除 `annotationScope` 与 `tagIDs`，确保目标高亮在其完整来源上下文中立即可见）。
   - `canGoToSource(sourceID:)` 改为：
     ```swift
     public func canGoToSource(sourceID: UUID) -> Bool {
         let hasActiveSearchQuery = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
         let isPureSingleTargetSource = (filter == .source(sourceID))
         return !(isPureSingleTargetSource && !hasActiveSearchQuery)
     }
     ```
     当处于「该来源 + 某标签」或「该来源 + 未批注」时，点击「前往来源」依然可用，一键切到纯单源完整上下文。
5. **工具栏导出（`MainWindowContentView.toolbarExportMode(for:)`）**：
   - 保持按 `activeSourceSummary`（单源）/ `selectedSourceSummaries`（多源）/ `.all`（全库）判定，无需改变 `ExportService`。

---

## 5. UI 展示与空态设计

### 5.1 展开态顶栏：可逐项关闭的筛选胶囊条（`MainWindowView.swift` & `SageArchiveComponents.swift`）

- **当 `vm.filter.isAll`（无筛选）**：保持现有 `activeFilterStatusPill` 渲染 `[ ☰ 全部高亮  <count> ]`。
- **当 `vm.filter.hasActiveFilters`（至少一个维度激活）**：
  - 左侧渲染 `activeFilterChipsBar`：
    - 内层为横向 `ScrollView(.horizontal, showsIndicators: false)`，按固定顺序展示胶囊：
      1. **批注胶囊**（当 `annotationScope == .unannotated`）：图标 `note.text` + 文案 `L10n.Sidebar.unannotated` + `×` 按钮 → `vm.filter = vm.filter.clearingAnnotationScope()`
      2. **来源胶囊**（当 `!sourceIDs.isEmpty`）：
         - 单选（1 个来源）：图标 `summary.source.kind.sidebarSymbolName`（找不到时 `folder`）+ 来源标题（找不到时 `L10n.MainWindow.sourceHeaderFallback`，`maxWidth: 180` 尾部截断）+ `×` 按钮
         - 多选（≥ 2 个来源）：图标 `folder` + `L10n.MainWindow.selectedSourcesHeader(count)` + `×` 按钮
         - 点击 `×` → `vm.filter = vm.filter.clearingSources()`
      3. **标签胶囊**（遍历 `vm.selectedTagSummaries`；若有未匹配到摘要的 ID 则按 `uuidString` 排序以 `L10n.MainWindow.tagHeaderFallback` 兜底）：每个标签一个胶囊 `#tag.name` + `×` 按钮 → `vm.filter = vm.filter.togglingTag(tagID)`
    - 胶囊视觉样式（抽为可复用的 `SageActiveFilterChip`）：
      - 批注/来源胶囊：`surfaceContainerLowest` 底色 + `outlineVariant` 1pt 描边 + `primary` 图标 + `onSurface` 文字 + `onSurfaceVariant` `×`；
      - 标签胶囊：`surfaceVariant` 底色 + `primary.opacity(0.28)` 1pt 描边 + `primary` 文字与 `×`，与侧边栏标签视觉呼应；
      - 每个 `×` 按钮提供本地化无障碍标签（如 `Remove filter: #AI` / `移除筛选：#AI`）。
    - 胶囊滚动区右侧紧跟：
      - 当前匹配总数 `Text("\(vm.highlights.count)")`（`.monoSm`、`tabularNums: true`）；
      - 当展示的激活胶囊总数 ≥ 2 时，显示紧凑「清除」按钮（`L10n.MainWindow.clearAllFilters`），点击执行 `vm.filter = .all`。

### 5.2 收起态顶栏标题规则（`MainWindowView.swift`）

- `collapsedSourcesChipTitle(for:language:)`：
  - 0 个来源：`L10n.Sidebar.sourcesSection(...).localizedCapitalized`
  - 1 个来源：该来源标题（找不到时回退 `L10n.MainWindow.sourceHeaderFallback`）
  - ≥ 2 个来源：`L10n.MainWindow.selectedSourcesHeader(count, language: language)`
- `collapsedTagsChipTitle(for:language:)`：
  - 0 个标签：`L10n.Sidebar.tagsSection(...).localizedCapitalized`
  - 1 个标签：若在 `vm.selectedTagSummaries` 中找到则 `#\(tag.name)`，否则 `L10n.MainWindow.tagHeaderFallback`
  - ≥ 2 个标签：若在 `vm.selectedTagSummaries` 中找到首项，展示 `#\(first.tag.name) +\(count - 1)`；否则回退 `L10n.MainWindow.selectedTagsHeader(count, language: language)`

### 5.3 列表副标题组合格式（`LibraryViewModel.headerTitle(language:)`）

按 `[批注, 来源, 标签]` 收集非空片段并用 `" · "` 拼接：
- 无任何片段 → `L10n.Sidebar.allHighlights(language: language)`
- 批注片段（当 `annotationScope == .unannotated`）→ `L10n.Sidebar.unannotated(language: language)`
- 来源片段（当 `!sourceIDs.isEmpty`）：
  - 1 个来源 → 标题（找不到时 `sourceHeaderFallback`）
  - ≥ 2 个来源 → `L10n.MainWindow.selectedSourcesHeader(count, language: language)`
- 标签片段（当 `!tagIDs.isEmpty`）：
  - 1 个标签 → `#\(tag.name)`（找不到时 `tagHeaderFallback`）
  - ≥ 2 个标签 → `#\(first.tag.name) +\(count - 1)`（找不到时 `selectedTagsHeader(count)`）

> 单维度激活时，输出与重构前完全一致；多维度同时激活时，输出如 `未批注 · Attention Is All You Need.pdf · #AI +1`。

### 5.4 列表与看板空态（`HighlightListView.swift`、`BoardGridView.swift`）

将两处的空态判定统一从二态（`hasQuery` vs 空库）升级为三态：

1. **`hasQuery` 为真（存在非空搜索词）**：
   - 沿用现有搜索无结果图标、标题与描述；
   - 显示「清除搜索」按钮；若此时同时满足 `vm.filter.hasActiveFilters`，在旁并排提供「清除筛选条件」按钮（`vm.filter = .all`）。
2. **`hasQuery` 为假，且 `vm.filter.hasActiveFilters` 为真（组合/单项筛选无结果）**：
   - 图标：`line.3.horizontal.decrease.circle`（中性次要色）；
   - 标题：`L10n.HighlightList.emptyFilteredTitle(language: language)`；
   - 描述：`L10n.HighlightList.emptyFilteredDescription(language: language)`；
   - 操作按钮：「清除筛选条件」（`L10n.HighlightList.clearFiltersButton(language: language)`），点击重置 `vm.filter = .all`（看板模式保留旁边的「返回列表模式」按钮）。
3. **`hasQuery` 为假，且 `vm.filter.isAll`（全库为空）**：
   - 完全保留现有首次捕获快捷键引导空态。

---

## 6. 多语言新增 Key（`Sources/AppLocalization`）

同步更新 `L10n.swift` 及三份 `Localizable.strings`（`en` / `zh-Hans` / `zh-Hant`）：

| Key | `en` | `zh-Hans` | `zh-Hant` |
| --- | --- | --- | --- |
| `main_window.header.selected_tags_one` | `%d Selected Tag` | `已选 %d 个标签` | `已選 %d 個標籤` |
| `main_window.header.selected_tags_other` | `%d Selected Tags` | `已选 %d 个标签` | `已選 %d 個標籤` |
| `main_window.filter.clear_all` | `Clear` | `清除` | `清除` |
| `main_window.filter.remove_accessibility` | `Remove filter %@` | `移除筛选 %@` | `移除篩選 %@` |
| `highlight_list.empty.filtered_title` | `No Matching Highlights` | `没有符合筛选条件的高亮` | `沒有符合篩選條件的高亮` |
| `highlight_list.empty.filtered_description` | `Try removing a source, tag, or unannotated filter to see more highlights.` | `尝试移除部分来源、标签或未批注筛选条件以查看更多高亮。` | `請嘗試移除部分來源、標籤或未批註篩選條件以檢視更多高亮。` |
| `highlight_list.empty.clear_filters` | `Clear Filters` | `清除筛选条件` | `清除篩選條件` |

---

## 7. 测试与验证策略

1. **`StorageTests`**：
   - `HighlightFilter` 纯函数变换单测（`togglingUnannotated`、`clearingAnnotationScope`、`settingSources`、`clearingSources`、`togglingTag`、`clearingTags`、`isAll` / `hasActiveFilters`、空集合等价语义）。
   - `SQLiteHighlightRepository.fetchHighlights` 组合查询单测：
     - 单源 + 单标签、多源（OR）+ 单标签、单源 + 多标签（AND 交集，验证仅含其中一个标签的高亮不会被返回）；
     - 未批注 + 单/多源 + 多标签三维度交集；
     - 三维度交集再叠加关键词搜索（FTS5 与 LIKE 路径）。
2. **`JustHighlightsUITests`**：
   - **侧边栏交互（`SidebarRedesignTests` & `SidebarMultiSelectTests`）**：
     - 已有标签或未批注时单击/`⌘`-点击/`⇧`-点击来源，验证标签与未批注均保留；
     - 单选来源时再次普通单击取消来源筛选（保留标签与未批注）；
     - 连续单击多个标签实现多选 AND 叠加与再次单击移除；
     - 点击「未批注」切换开关保留来源与标签；点击「全部高亮」清空全部三维度。
   - **收起态弹窗与展开态顶栏（`MainWindowLayoutAlignmentTests`）**：
     - `resolveSourcePopoverTap` 与 `resolveTagPopoverTap` 保持其他维度不变；标签弹窗点击标签不关闭弹窗、「全部标签」只清空标签且关闭弹窗、「全部来源」只清空来源且关闭弹窗；
     - `collapsedTagsChipTitle` 单标签、多标签（`#Tag +N`）与回退标题；
     - 展开态 `ActiveFilterChips` 逐项移除与一键清除；
     - `headerTitle` 单维度兼容与多维度 ` · ` 拼接。
   - **边界收敛与联动（`LibraryViewModelAndBoardTests` & `InspectorGoToSourceTests`）**：
     - `reload()` 删除外部来源或孤立标签时，仅裁剪失效维度并保留其他维度；
     - `mergeSources` / `deleteSources` 仅收敛 `sourceIDs`，保留 `annotationScope` 与 `tagIDs`；
     - `canGoToSource` 在「同来源 + 标签」或「同来源 + 未批注」时仍返回 `true`，`focusHighlight` 跳回纯单源；
     - 筛选交集为空时的三态空态判定（搜索 / 筛选 / 全库空）。
   - **本地化完整性（`AppLocalizationTests` & `AppLocalizationIntegrationTests`）**：
     - 验证新增 key 在 `en` / `zh-Hans` / `zh-Hant` 完整一致且格式符匹配。
3. **最终构建验证**：
   - `swift test` 全部通过；
   - `./scripts/bundle-app.sh` 打包通过，供真机端到端验证。
