# JustHighlights 左侧栏「已批注」资料库筛选设计规格

- **日期**：2026-12-23
- **状态**：已确认设计，待用户规格复核
- **目标范围**：在现有三维度正交组合筛选（`AnnotationScope × Sources × Tags`）基础上，新增「已批注（Annotated）」资料库筛选项；支持与多来源（OR）、多标签（AND）以及关键词搜索做全维度交集叠加；同步更新侧边栏顺序与图标配对、展开态活跃筛选胶囊条、收起态顶栏独立胶囊、计数结构体契约及三语本地化（并将「无批注 / 無批註」统一为「未批注 / 未批註」）。

---

## 1. 背景与目标

前序版本（见 `docs/superpowers/specs/2026-12-22-orthogonal-filters-design.md`）已将 `HighlightFilter` 演进为「批注范围（`AnnotationScope`）× 来源（`sourceIDs`）× 标签（`tagIDs`）」三维度正交结构，并在 `AnnotationScope` 中预留了 `.annotated` 扩展点。目前批注范围仅支持 `.all` 与 `.unannotated`（「无批注」），用户无法快速聚焦查看已有批注的高亮，也无法在指定来源与标签交集内进一步筛选「已批注」条目。

### 核心目标

1. **新增「已批注」资料库入口并支持三维度交集**：
   - 在左侧栏「资料库」区域新增「已批注」，排列顺序确定为 **`全部高亮 → 已批注 → 未批注`**。
   - 「已批注」与「未批注」在 `AnnotationScope` 维度内互斥直切，且均与来源（多选 OR）、标签（多选 AND）、关键词搜索（FTS5 / LIKE）保持正交 AND 交集叠加。
2. **明确且单一权威的计数与判定口径**：
   - 「已批注」严格定义为**批注正文 `note` 去除首尾空白字符后非空**（与「未批注」严格互补，不包含标签维度）：
     - 已批注：`TRIM(h.note, ' ' || char(9) || char(10) || char(13)) != ''`
     - 未批注：`TRIM(h.note, ' ' || char(9) || char(10) || char(13)) = ''`
   - 引入 `LibraryCounts` 结构体，由 SQLite 单条查询原子返回 `all`、`annotated`、`unannotated` 三个计数（恒满足 `annotated + unannotated == all`）。
3. **展开态、收起态与文案全面一致**：
   - 展开态顶栏活跃筛选胶囊条支持展示并逐项移除「已批注」胶囊。
   - 收起态顶栏新增独立「已批注」胶囊，顺序与侧边栏保持一致：`全部高亮` / `已批注` / `未批注` / `来源 ▾` / `标签 ▾`。
   - 图标采用语义直观的配对：`全部高亮`（`tray`）、`已批注`（`note.text`）、`未批注`（`note`）。
   - 三语文案补齐 `sidebar.annotated`，将原有中文 `sidebar.unannotated` 从「无批注 / 無批註」统一为「未批注 / 未批註」，并将筛选空态提示文案泛化为「批注筛选条件」。

---

## 2. 非目标

- 不将「是否打标签」计入「已批注」判定（标签由独立的 `tagIDs` 维度负责筛选）。
- 不修改数据库表结构（Schema）或新增迁移脚本。
- 不实现侧边栏动态分面计数（Faceted Counts）；侧边栏及收起态胶囊旁数字仍显示全库总数。
- 不改动 Markdown 导出粒度的业务定义。

---

## 3. 数据模型与 SQLite 查询层（`Sources/Storage`）

### 3.1 `LibraryCounts`、`AnnotationScope` 与 `HighlightFilter`（`Sources/Storage/HighlightRepository.swift`）

1. **新增 `LibraryCounts` 结构体**：

```swift
public struct LibraryCounts: Equatable, Hashable, Sendable {
    public var all: Int
    public var annotated: Int
    public var unannotated: Int

    public static let zero = LibraryCounts(all: 0, annotated: 0, unannotated: 0)

    public init(all: Int, annotated: Int, unannotated: Int) {
        self.all = all
        self.annotated = annotated
        self.unannotated = unannotated
    }
}
```

- `HighlightRepository.fetchCounts()` 协议签名更新为：
  ```swift
  func fetchCounts() throws -> LibraryCounts
  ```

2. **扩展 `AnnotationScope` 与 `HighlightFilter`**：

```swift
public enum AnnotationScope: Hashable, Sendable {
    case all
    case annotated
    case unannotated
}
```

- 新增静态构造器：
  - `public static let annotated = HighlightFilter(annotationScope: .annotated)`
- 新增正交纯函数（保留 `sourceIDs` 与 `tagIDs`）：
  - `public func togglingAnnotated() -> HighlightFilter`：
    - 当 `annotationScope == .annotated` 时切换为 `.all`；
    - 当 `annotationScope == .all` 或 `.unannotated` 时切换为 `.annotated`。
  - 既有 `togglingUnannotated() -> HighlightFilter` 保持对称语义：
    - 当 `annotationScope == .unannotated` 时切换为 `.all`；
    - 当 `annotationScope == .all` 或 `.annotated` 时切换为 `.unannotated`。
  - 既有 `clearingAnnotationScope()`、`isAll`（`annotationScope == .all && sourceIDs.isEmpty && tagIDs.isEmpty`）、`hasActiveFilters`（`!isAll`）天然适配 `.annotated`。

### 3.2 SQLite 查询与计数（`Sources/Storage/SQLiteHighlightRepository.swift`）

1. **`fetchHighlights(filter:searchQuery:)`**：
   - 抽取统一常量或辅助 SQL 表达式确保过滤条件与计数口径一致：
     - 空白裁剪表达式：`TRIM(h.note, ' ' || char(9) || char(10) || char(13))`
   - `switch filter.annotationScope`：
     - `.all`：不追加子句；
     - `.annotated`：追加 `TRIM(h.note, ' ' || char(9) || char(10) || char(13)) != ''`；
     - `.unannotated`：追加 `TRIM(h.note, ' ' || char(9) || char(10) || char(13)) = ''`。
   - 其余来源（`IN (...)`）、标签（逐项 `EXISTS` 实现 AND）、搜索（FTS5 / LIKE）子句继续以 `AND` 叠加，排序保持 `ORDER BY h.created_at DESC, h.id DESC`。

2. **`fetchCounts() throws -> LibraryCounts`**：
   - 在单次 `dbWriter.read` 查询中原子统计三项计数：
     ```sql
     SELECT
         COUNT(*) AS all_count,
         COALESCE(
             SUM(CASE WHEN TRIM(note, ' ' || char(9) || char(10) || char(13)) != '' THEN 1 ELSE 0 END),
             0
         ) AS annotated_count,
         COALESCE(
             SUM(CASE WHEN TRIM(note, ' ' || char(9) || char(10) || char(13)) = '' THEN 1 ELSE 0 END),
             0
         ) AS unannotated_count
     FROM highlights
     ```
   - 若无返回行则返回 `.zero`；否则返回 `LibraryCounts(all: allCount, annotated: annotatedCount, unannotated: unannotatedCount)`。

---

## 4. 状态管理与 ViewModel 层（`Sources/JustHighlightsUI/ViewModels`）

### 4.1 `LibraryViewModel`（`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`）

- `@Published public private(set) var counts: LibraryCounts = .zero`。
- `headerTitle(language:)`:
  - `switch filter.annotationScope`：
    - `.all`：不追加批注片段；
    - `.annotated`：追加 `L10n.Sidebar.annotated(language: language)`；
    - `.unannotated`：追加 `L10n.Sidebar.unannotated(language: language)`。
  - 多维度拼接顺序保持 `[批注, 来源, 标签]`，以 `" · "` 连接（例如 `已批注 · Attention Is All You Need.pdf · #AI +1`）。
- 以下既有行为天然兼容 `.annotated`，需通过单元测试锁死：
  - `reload()` 裁剪已删除的来源/标签 ID 时原样保留 `filter.annotationScope`（包括 `.annotated`）；
  - `mergeSources(from:into:)` 与 `deleteSources(ids:)` 仅更新 `sourceIDs`，原样保留 `.annotated` 与 `tagIDs`；
  - `canGoToSource(sourceID:)` 判断 `filter == .source(sourceID)`，在「已批注 + 同来源」下仍返回 `true`，`focusHighlight(id:)` 仍切回纯单源 `.source(detail.source.id)`。

### 4.2 `SidebarSelectionResolver`（`Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`）

- `SidebarSelectionItem` 新增 `case annotated`。
- `items(for filter: HighlightFilter)`：
  - 当 `filter.isAll` 返回 `[.all]`；
  - 否则根据 `switch filter.annotationScope` 插入 `.annotated` 或 `.unannotated`，并继续加入所有 `.source(id)` 与 `.tag(id)`。
- `contextMenuSourceIDs(for:)` 保持既有语义：仅当集合非空且全部为 `.source(id)` 时返回来源集合；含 `.annotated` 时返回空集合。

---

## 5. UI 展示、图标与交互（`Sources/JustHighlightsUI/Views`）

### 5.1 图标规范

| 资料库项 | SF Symbol | 视觉含义 |
| --- | --- | --- |
| 全部高亮 | `tray` | 收件箱 / 全库 |
| 已批注 | `note.text` | 带文字线条的便签（已有批注正文） |
| 未批注 | `note` | 空白便签（尚未填写批注） |

该图标配对在侧边栏导航行与展开态顶栏活跃筛选胶囊中保持完全一致。

### 5.2 侧边栏「资料库」区域（`Sources/JustHighlightsUI/Views/SidebarView.swift`）

在 `librarySection` 中按固定顺序渲染三行 `SidebarNavRow`：

| 顺序 | 标题 | 图标 | 计数 | 高亮判断 | 点击行为 | 保留维度 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `L10n.Sidebar.allHighlights` | `tray` | `vm.counts.all` | `vm.filter.isAll` | `vm.filter = .all`; `anchorSourceID = nil` | 无（清空全部） |
| 2 | `L10n.Sidebar.annotated` | `note.text` | `vm.counts.annotated` | `vm.filter.annotationScope == .annotated` | `vm.filter = vm.filter.togglingAnnotated()` | 保留 `sourceIDs`、`tagIDs`、`anchorSourceID` |
| 3 | `L10n.Sidebar.unannotated` | `note` | `vm.counts.unannotated` | `vm.filter.annotationScope == .unannotated` | `vm.filter = vm.filter.togglingUnannotated()` | 保留 `sourceIDs`、`tagIDs`、`anchorSourceID` |

- `SidebarSourceClickResolver` 对来源的普通单击、`⌘`-单击、`⇧`-连选均通过 `current.settingSources(...)` / `current.clearingSources()` 变换，天然保留 `.annotated`。
- 标签芯片单击调用 `vm.filter.togglingTag(id)`，天然保留 `.annotated`。

### 5.3 展开态顶栏活跃筛选胶囊条（`Sources/JustHighlightsUI/Views/MainWindowView.swift`）

- `expandedActiveFilterChips(for:language:)` 中的批注胶囊改为 `switch vm.filter.annotationScope`：
  - `.all`：不生成批注胶囊；
  - `.annotated`：生成
    ```swift
    ExpandedActiveFilterChipItem(
        id: "annotation.annotated",
        title: L10n.Sidebar.annotated(language: language),
        systemImage: "note.text",
        style: .standard,
        maxTitleWidth: nil,
        action: .clearAnnotationScope
    )
    ```
  - `.unannotated`：生成 `id: "annotation.unannotated"`、`title: L10n.Sidebar.unannotated(language: language)`、`systemImage: "note"`、`style: .standard`、`maxTitleWidth: nil`、`action: .clearAnnotationScope`。
- 点击批注胶囊上的 `×` 均触发 `.clearAnnotationScope` → `filter.clearingAnnotationScope()`，保留已选来源与标签。
- 胶囊总数 ≥ 2 时照常显示「清除」按钮，一键重置 `vm.filter = .all`。

### 5.4 收起态顶栏快捷筛选条（`Sources/JustHighlightsUI/Views/MainWindowView.swift`）

- `CollapsedTopbarChipID` 新增 `case annotated`。
- `collapsedFilterBar` 内 `HStack` 按顺序渲染 5 个胶囊：
  1. `全部高亮`（`.all`）
  2. `已批注`（`.annotated`）：
     - `title: L10n.Sidebar.annotated(language: language)`
     - `count: vm.counts.annotated`
     - `isSelected: vm.filter.annotationScope == .annotated`
     - 点击时关闭来源/标签弹窗并执行 `vm.filter = vm.filter.togglingAnnotated()`
     - 使用 `.fixedSize(horizontal: true, vertical: false)` 与 `.reportCollapsedChipFrame(.annotated)`
  3. `未批注`（`.unannotated`）：保持独立切换与 `.fixedSize(horizontal: true, vertical: false)`
  4. `来源 ▾`（`.sources`）
  5. `标签 ▾`（`.tags`）
- 得益于外层横向 `ScrollView(.horizontal, showsIndicators: false)`，在最小窗口宽度 `1000pt` 下 5 个胶囊均保持完整可读宽度而不发生压缩截断。

### 5.5 列表与看板空态（`HighlightListView.swift`、`BoardGridView.swift`）

- 现有 `LibraryEmptyStateKind.resolve(searchQuery:filter:)` 基于 `filter.hasActiveFilters` 判定，当 `filter.annotationScope == .annotated` 且交集结果为空时自动进入 `.emptyFiltered`，展示「清除筛选条件」按钮，无需改动逻辑分支。
- 仅需将空态描述文案中的「未批注筛选条件」泛化为「批注筛选条件」，准确覆盖「已批注」与「未批注」两种状态。

---

## 6. 三语本地化变更（`Sources/AppLocalization`）

同步更新 `Sources/AppLocalization/L10n.swift` 及三份 `Localizable.strings`（`en` / `zh-Hans` / `zh-Hant`）：

### 6.1 `L10n.Sidebar` 新增访问器

```swift
public static func annotated(language: ResolvedLanguage? = nil) -> String {
    AppLocalization.string("sidebar.annotated", language: language)
}
```

### 6.2 `Localizable.strings` 新增与修改明细

| Key | 变更类型 | `en` | `zh-Hans` | `zh-Hant` |
| --- | --- | --- | --- | --- |
| `sidebar.annotated` | 新增 | `Annotated` | `已批注` | `已批註` |
| `sidebar.unannotated` | 文案统一 | `Unannotated`（不变） | `未批注`（原：`无批注`） | `未批註`（原：`無批註`） |
| `highlight_list.empty.filtered_description` | 文案泛化 | `Try removing a source, tag, or annotation filter to see more highlights.` | `尝试移除部分来源、标签或批注筛选条件以查看更多高亮。` | `請嘗試移除部分來源、標籤或批註篩選條件以檢視更多高亮。` |

---

## 7. 测试与验证策略

1. **`StorageTests`**：
   - 更新测试断言以适配 `LibraryCounts`（含 `all`、`annotated`、`unannotated` 三字段验证，并验证纯空白 `note` 如 `" \t\n "` 归类为 `unannotated` 而非 `annotated`）。
   - `HighlightFilter` 纯函数单测：`.annotated`、`isAll` / `hasActiveFilters`、`togglingAnnotated()`（`.all → .annotated → .all`）、与 `togglingUnannotated()` 互斥直切（`.annotated ↔ .unannotated`）同时保留 `sourceIDs` 与 `tagIDs`、`clearingAnnotationScope()`。
   - `SQLiteHighlightRepository.fetchHighlights` 组合查询单测：
     - `.annotated` 单维过滤（排除空 note 与仅空白字符 note，保留含非空白 note）；
     - `.annotated` + 单/多来源（OR）+ 多标签（AND）三维度交集；
     - 三维度交集再叠加关键词搜索（FTS5 与 LIKE 路径，含 CJK 与英文）。
2. **`AppLocalizationTests`**：
   - 验证 `sidebar.annotated` 在三语下均存在且值正确；
   - 更新 `sidebar.unannotated` 断言为 `"未批注"` / `"未批註"`；
   - 验证更新后的 `highlight_list.empty.filtered_description` 及三语 key 集合完全对齐。
3. **`JustHighlightsUITests` & `CaptureCoordinatorTests`**：
   - 更新测试内 6 处代理 `HighlightRepository` 的 `fetchCounts() throws -> LibraryCounts` 签名。
   - **`SidebarRedesignTests` & `SidebarMultiSelectTests`**：
     - 已有 `.annotated` 时，单击 / `⌘`-点击 / `⇧`-连选来源、取消来源、切换标签均保留 `.annotated`；
     - `SidebarSelectionResolver.items(for:)` 在 `.annotated` 单维与多维组合下返回包含 `.annotated` 的集合，且 `contextMenuSourceIDs` 在包含 `.annotated` 时返回空集合。
   - **`MainWindowLayoutAlignmentTests`**：
     - `expandedActiveFilterChips` 在 `.annotated`（图标 `note.text`）与 `.unannotated`（图标 `note`）单维及三维度组合下的完整断言，以及 `.clearAnnotationScope` 清除后保留来源与标签；
     - `resolveSourcePopoverTap` / `resolveTagPopoverTap` 保留 `.annotated`；
     - 宿主窗口收起态顶栏布局测试：验证 5 个胶囊（`.all`、`.annotated`、`.unannotated`、`.sources`、`.tags`）按预期顺序排列且在最小窗口宽度 `1000pt` 下均不压缩变形；
     - `LibraryEmptyStateKind.resolve(searchQuery: "", filter: .annotated) == .emptyFiltered`。
   - **`LibraryViewModelAndBoardTests` & `InspectorGoToSourceTests`**：
     - `headerTitle(language:)` 对 `.annotated` 单维及 `.annotated + 来源 + 标签` 组合格式；
     - `reload()` 裁剪失效来源/标签、`mergeSources`、`deleteSources` 均保留 `.annotated`；
     - `canGoToSource` 在「同来源 + 已批注」下返回 `true`，`focusHighlight` 跳回纯单源。
4. **最终构建验证**：
   - `swift test` 全套通过；
   - `./scripts/bundle-app.sh` 打包通过，供真机实测验证。
