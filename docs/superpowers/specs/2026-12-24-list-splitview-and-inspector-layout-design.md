# JustHighlights 列表视图分栏宽度与右侧详情栏自适应布局设计规格

- **日期**：2026-12-24
- **状态**：已确认设计，待用户规格复核
- **目标范围**：
  1. 解除列表视图中栏（`HighlightListView`）在 `HSplitView` 中的 `maxWidth: 560` 硬上限，使小屏与大屏下默认分配均衡且分割线可自由向左右双向拖动；
  2. 移除右侧详情栏（`HighlightInspectorView`）正文区 `maxWidth: 640` 宽度限制，使其横向铺满右栏并与顶栏操作条对齐；
  3. 重构右侧详情栏纵向布局：运行时实时测量右侧视口可用高度与来源元数据卡片真实高度；当高度充裕（`>= 400pt + 来源卡片 + 间距`）时，来源卡片稳居视口底部、上方剩余空间由「捕获摘录 : 批注 : 标签」按严格 `5 : 3 : 2` 撑满；当高度不足时，三区块保持 `400pt`（`200 / 120 / 80`）并与来源卡片一起无缝退化为整页一体滚动。

---

## 1. 背景与目标

### 1.1 现状问题

1. **中栏被 `maxWidth: 560` 锁死，大屏比例失衡且无法向右拖动**：
   - 在 `Sources/JustHighlightsUI/Views/MainWindowView.swift` 中，`HSplitView` 左侧的 `HighlightListView` 设置了 `.frame(minWidth: 320, idealWidth: 420, maxWidth: 560, maxHeight: .infinity)`，右侧的 `HighlightInspectorView` 设置了 `.frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)`。
   - macOS 原生 `HSplitView` 默认按 `50% / 50%` 分配两栏宽度并按 `[minWidth, maxWidth]` 截断：
     - 在 MacBook 小屏（`1440pt` 窗口，工作区 `1184pt`）上，`50%`（`591.5pt`）超过 `560pt`，中栏直接顶满上限（`560pt / 623pt`），分割线只能向左拖、无法向右拖；
     - 在外接大屏（如 `2560pt` 窗口，工作区 `2304pt`）上，中栏仍被锁死在 `560pt`（仅占工作区 `24%`），右栏占据 `1743pt`（`76%`），且用户完全无法向右拖动分割线加宽中栏。
2. **右侧栏大屏横向留白过大且与顶栏操作条错位**：
   - 在 `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift` 中，`detailInspector` 正文容器限制了 `.frame(maxWidth: 640, alignment: .leading)` 且靠左对齐。大屏下右栏卡片在 `640pt` 处戛然而止，与顶栏右端的删除按钮视觉割裂，右侧形成大面积空白。
3. **右侧栏大屏下部留白过大**：
   - 现状 `ScrollView` 中，`quoteSection`（`minHeight: 96 + inset*2`）与 `noteSection`（`minHeight: 84`）在滚动容器内收缩为最小高度，加上 `tagsSection` 与 `sourceMetadataCard` 总高不足 `500pt`。在 `1400pt` 高的大屏窗口中，右侧栏下方超过 `60%` 为纯空白区域，而摘录与批注编辑框依然局促。

### 1.2 核心目标

1. **分栏宽度均衡且双向可拖**：列表视图 `HSplitView` 在各尺寸屏幕下默认约 `50% / 50%` 均衡分布，分割线可自由向左缩至中栏最小宽（`320pt`）、向右扩至右栏最小宽（`420pt`）。
2. **右侧栏横向全宽对齐**：详情页四个区块均铺满右栏可用宽度（水平内边距 `SageSpacing.section = 32pt`），左右边缘与顶栏 `actionToolbar` 按钮组对齐。
3. **右侧栏纵向双态自适应（宽裕沉底 + 矮窗整页滚动）**：
   - 运行时实时判定右栏正文视口高度是否小于「基础保底 `400pt` + 当前来源卡片真实高度 + 固定纵向间距（`160pt`）」：
     - **高度充裕态**（`availableSectionsHeight >= 400pt`）：来源元数据卡片精确停靠在视口底部，上方剩余空间由「捕获摘录 : 批注 : 标签」按严格 `5 : 3 : 2` 铺满，无底部留白、无需外层滚动；
     - **矮窗口紧凑态**（`availableSectionsHeight < 400pt`，例如 `600pt` 最小窗口或缺失文件警告态）：三区块维持基础保底总高度 `400pt`（`200 / 120 / 80`），并与来源元数据卡片共同在单一 `ScrollView` 内**整页一体滚动**，避免固定底栏挤占矮窗口阅读视野。

---

## 2. 非目标

- 不修改 `MainWindowLayout` 最小尺寸约束（`sidebarWidth = 256`、`highlightListMinWidth = 320`、`inspectorMinWidth = 420`、`expandedMinimumContentWidth = 998`、`minimumWindowWidth = 1000`、`minimumWindowHeight = 600`）。
- 不修改看板视图（`BoardGridView`）、左侧栏（`SidebarView`）、快捷编辑弹窗（`QuickEditHighlightSheet`）或浮动面板。
- 不修改右侧栏空选择态（`emptySelectionInspector`）和多选态（`multiSelectionInspector`）布局。
- 不持久化分割线位置到 `UserDefaults`（维持 macOS 原生 `HSplitView` 会话内行为）。
- 不改动数据模型、自动保存防抖逻辑、标签增删逻辑、CJK 顶部防裁剪机制或本地化文案。

---

## 3. 列表视图 `HSplitView` 宽度策略（`Sources/JustHighlightsUI/Views/MainWindowView.swift`）

### 3.1 布局变更

在 `MainWindowContentView.workspaceContent` 中移除 `HighlightListView` 的 `maxWidth: 560` 硬上限，改为 `.infinity`：

```swift
HSplitView {
    HighlightListView(vm: vm)
        .frame(
            minWidth: MainWindowLayout.highlightListMinWidth,
            idealWidth: 420,
            maxWidth: .infinity,
            maxHeight: .infinity
        )
    HighlightInspectorView(vm: vm)
        .frame(
            minWidth: MainWindowLayout.inspectorMinWidth,
            maxWidth: .infinity,
            maxHeight: .infinity
        )
}
.frame(maxWidth: .infinity, maxHeight: .infinity)
```

### 3.2 各窗口宽度实测行为矩阵（侧栏展开 `256pt` + `1pt` 分割线）

| 窗口宽度 | `HSplitView` 宽度 | 默认中栏 / 右栏宽度 | 中栏可拖动范围 |
| --- | --- | --- | --- |
| `1000pt`（最小宽度） | `743pt` | `322pt (43%)` / `420pt (57%)` | `320pt ~ 322pt`（右栏守住 `420pt` 下限） |
| `1240pt`（默认窗口） | `983pt` | `491pt (50%)` / `491pt (50%)` | `320pt ~ 562pt`（左右均可拖动） |
| `1440pt`（MacBook 小屏） | `1183pt` | `591pt (50%)` / `591pt (50%)` | `320pt ~ 762pt`（左右均可拖动） |
| `2560pt`（外接大屏） | `2303pt` | `1151pt (50%)` / `1151pt (50%)` | `320pt ~ 1882pt`（左右均可拖动） |

- 侧栏收起后，工作区增加 `257pt`，两栏仍维持均衡比例与完整双向拖动能力。
- 在 `1000pt` 最小窗口下展开侧栏时，仍满足 `expandedMinimumContentWidth (998) <= minimumWindowWidth (1000)`，不会向外撑宽窗口。

---

## 4. 右侧详情栏布局设计（`Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`）

### 4.1 横向铺满规则

- 移除 `detailInspector(_ detail:)` 内的 `.frame(maxWidth: 640, alignment: .leading)` 限制。
- 滚动正文容器（包含摘录、批注、标签与来源卡片四区块）采用：
  - `.padding(SageSpacing.section)`（四边 `32pt`）
  - `.frame(maxWidth: .infinity, alignment: .leading)`
- 与 `actionToolbar(for:)`（同样为 `.padding(.horizontal, SageSpacing.section)`）共享完全一致的左右边距，确保卡片右缘与删除图标按钮右缘垂直对齐。

### 4.2 整体纵向架构（单一 `ScrollView` 实现双态无缝切换）

将 `detailInspector(_ detail:)` 组织为三层 `VStack(spacing: 0)`，正文采用**单一 `ScrollView`** 包裹全部四个区块：

```text
┌──────────────────────────────────────────────────────────┐
│ actionToolbar (56pt, horizontal padding 32pt)            │
├──────────────────────────────────────────────────────────┤ ← hairline (1pt)
│ GeometryReader (bodyProxy: 占满右栏剩余全部视口高度)       │
│  └─ ScrollView (顶部紧贴 hairline，尺寸 = bodyProxy)       │
│      └─ VStack(alignment: .leading, spacing: 32pt)       │
│          ├─ quoteSection       (height = layout.quoteHeight) │ ← 5/10
│          ├─ noteSection        (height = layout.noteHeight)  │ ← 3/10
│          ├─ tagsSection        (height = layout.tagsHeight)  │ ← 2/10
│          └─ sourceMetadataCard (固有高度，实时测量上报)        │
│         padding: all edges SageSpacing.section (32pt)    │
└──────────────────────────────────────────────────────────┘
```

设计要点：

1. **实时动态判定且零写死来源卡片高度**：
   - `sourceMetadataCard` 按来源类型与文件状态保留固有高度（纯应用约 `58pt`、普通网页/PDF 约 `108pt`、PDF 文件缺失警告态约 `175pt`），通过内部 `PreferenceKey` 将其真实渲染高度实时回传到 `@State private var measuredSourceCardHeight: CGFloat`（带 `> 0.5pt` 变化阈值防抖，避免亚像素抖动）。
   - 因 `sourceMetadataCard` 的固有高度仅取决于右栏宽度与来源数据，完全独立于上方三区块的高度，不存在布局反馈振荡环路。
2. **单一视图树无缝切换两种状态（不丢失输入焦点）**：
   - **当视口高度充裕**（`viewportHeight >= 400 + 160 + sourceCardHeight`）：`effectiveTotal = viewportHeight - 160 - sourceCardHeight`，四个区块加间距总高**精确等于 `viewportHeight`**。此时无需外层滚动，`sourceMetadataCard` 自然贴齐视口底部（距底边 `32pt`），上方三区块严格按 `5 : 3 : 2` 铺满无留白。
   - **当视口高度不足**（`viewportHeight < 400 + 160 + sourceCardHeight`）：`effectiveTotal` 锁定在 `400pt`（`200 / 120 / 80`），四区块加间距总高大于 `viewportHeight`，同一个 `ScrollView` 自动退化为**整页一体滚动**。用户在拖拽窗口跨过临界高度时，SwiftUI 不发生 `if/else` 视图重建，`TextEditor` 的焦点与光标位置完全保留。
3. **视觉间距完全统一**：
   - 四区块外围统一 `.padding(SageSpacing.section)`（`32pt`），任意相邻区块间距统一 `SageSpacing.section`（`32pt`）。
4. **顶栏对齐测试兼容**：
   - 外层 `ScrollView` 位于 `GeometryReader` 顶部 `y = 0`、紧贴 `inspectorDivider` 下方，完全满足既有 `MainWindowLayoutAlignmentTests` 对最顶部 `NSScrollView` 顶边与 `inspectorDividerFrame.maxY` 对齐的断言。

### 4.3 5:3:2 纵向高度分配算法与基础保底总高度

#### 基础保底总高度（`400pt`）

基础保底总高度确定为 **`400pt`**，按 `5 : 3 : 2` 在保底态下得到整洁的整数高度：

| 区块 | 权重 | 保底高度（`total = 400pt`） |
| --- | --- | --- |
| 捕获摘录 (`quoteSection`) | `5`（`50%`） | `200.0pt` |
| 批注 (`noteSection`) | `3`（`30%`） | `120.0pt` |
| 标签 (`tagsSection`) | `2`（`20%`） | `80.0pt` |
| **合计（基础保底总高度）** | **`10`** | **`400.0pt`** |

#### 纯函数计算契约

在 `HighlightInspectorView` 内定义可独立单测的纯值类型与静态算法：

```swift
internal struct InspectorVerticalSectionLayout: Equatable, Sendable {
    let totalSectionsHeight: CGFloat
    let quoteHeight: CGFloat
    let noteHeight: CGFloat
    let tagsHeight: CGFloat
    /// `true` 表示当前视口高度不足以在免滚状态下容纳 `400pt + 来源卡片 + 固定间距`，
    /// 正文自动退化为整页一体滚动。
    let isCompactWholePageScroll: Bool
}

internal enum InspectorVerticalLayoutMetrics {
    static let baseSectionsTotalHeight: CGFloat = 400
    static let quoteWeight: CGFloat = 5
    static let noteWeight: CGFloat = 3
    static let tagsWeight: CGFloat = 2
    static let totalWeight: CGFloat = quoteWeight + noteWeight + tagsWeight // 10

    static let verticalPadding: CGFloat = SageSpacing.section   // top 32 + bottom 32
    static let sectionSpacing: CGFloat = SageSpacing.section    // 3 处间隔 × 32 = 96

    /// 单一 ScrollView 内除「三区块 + 来源卡片」之外的固定纵向开销：`32 + 32 + 3 * 32 = 160pt`
    static let scrollVerticalChrome: CGFloat = verticalPadding * 2 + sectionSpacing * 3 // 160
}
```

算法 `HighlightInspectorView.resolvedVerticalSectionLayout(availableViewportHeight: CGFloat, sourceCardHeight: CGFloat) -> InspectorVerticalSectionLayout`：

1. 输入防护：对 `availableViewportHeight` 与 `sourceCardHeight` 分别处理——若 `!value.isFinite || value <= 0`，按 `0` 处理。
2. 计算三区块可用净高度：
   `availableSectionsHeight = max(0, sanitizedViewportHeight - scrollVerticalChrome - sanitizedSourceCardHeight)`
3. 实时判定是否进入整页一体滚动模式：
   `isCompactWholePageScroll = availableSectionsHeight < baseSectionsTotalHeight`
4. 计算实际分配总高度：
   `effectiveTotal = max(baseSectionsTotalHeight, availableSectionsHeight)`
5. 严格按 `5 : 3 : 2` 分配（用减法计算 `tagsHeight` 避免浮点累积误差，保证三者和精确等于 `effectiveTotal`）：
   - `quoteHeight = effectiveTotal * (quoteWeight / totalWeight)`（`0.5`）
   - `noteHeight = effectiveTotal * (noteWeight / totalWeight)`（`0.3`）
   - `tagsHeight = effectiveTotal - quoteHeight - noteHeight`（精确 `0.2`）

#### 各窗口高度数值验证（以普通 PDF/Web 来源卡片固有高度 `~108pt` 为例，阈值视口高 `400 + 160 + 108 = 668pt`，对应主窗高 `~782pt`）

| 窗口总高度 | 右栏正文视口高 (`bodyProxy`) | 判定模式 (`isCompactWholePageScroll`) | `effectiveTotal` | 摘录 (`50%`) | 批注 (`30%`) | 标签 (`20%`) | 视觉行为 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `600pt`（最小窗口） | `486pt` | `true`（矮窗紧凑） | `400.0pt` | `200.0pt` | `120.0pt` | `80.0pt` | 整页一体滚动（总内容高 `~668pt`） |
| `780pt`（默认窗口） | `666pt` | `true`（仅差 `2pt`） | `400.0pt` | `200.0pt` | `120.0pt` | `80.0pt` | 几乎刚好一屏（仅 `~2pt` 余量） |
| `900pt`（MacBook 屏幕） | `786pt` | `false`（高度充裕） | `518.0pt` | `259.0pt` | `155.4pt` | `103.6pt` | 无滚动，来源卡片精确沉底，无下部留白 |
| `1400pt`（外接大屏） | `1286pt` | `false`（高度充裕） | `1018.0pt` | `509.0pt` | `305.4pt` | `203.6pt` | 无滚动，来源卡片精确沉底，无下部留白 |

> - 切换至**纯应用来源**（卡片约 `58pt`）时，阈值视口高自动降为 `618pt`（主窗高 `~732pt`），默认 `780pt` 窗口即直接进入高度充裕态并按 `5:3:2` 铺满。
> - 切换至**PDF 文件缺失警告态**（卡片约 `175pt`）时，阈值视口高自动升为 `735pt`（主窗高 `~849pt`），在矮窗下自动退化为整页一体滚动，在大屏下三区块按新剩余高度重新严格保持 `5:3:2` 并将警告卡片贴齐底部。

### 4.4 各子区内部拉伸与溢出行为

1. **`quoteSection(for:sectionHeight:)`**：
   - 外层 `VStack` 设置 `.frame(height: sectionHeight, alignment: .top)`。
   - 移除 `TextEditor` 旧的 `maxHeight: 240 + verticalInset * 2` 上限，改为 `.frame(maxWidth: .infinity, maxHeight: .infinity)`，使摘录卡片铺满该区块扣除标题后的全部高度，超长摘录在 `TextEditor` 内部滚动。
   - **保留 CJK 顶部防裁剪保护**：`.sageTextEditorVerticalInset(verticalInset)` 必须继续直接挂在 `quoteSection` 的 `TextEditor` 上（在 `.padding` 之前），确保 `CJKQuoteTopClippingTests` 全部断言（`quoteTextView.textContainerInset.height == cjkTopOverflowInset`、`firstLineTopRenderY >= 0`）在任意高度下保持成立。
2. **`noteSection(for:sectionHeight:)`**：
   - 外层 `VStack` 设置 `.frame(height: sectionHeight, alignment: .top)`。
   - 移除 `TextEditor` 旧的 `maxHeight: 180` 上限，`TextEditor` 与其外层 `ZStack(alignment: .topLeading)` 均设置 `.frame(maxWidth: .infinity, maxHeight: .infinity)`，使批注卡片铺满分配高度，超长批注在 `TextEditor` 内部滚动。
   - 占位文案（`notePlaceholder`）继续锚定在 `.topLeading`；不附加 `.sageTextEditorVerticalInset`，确保 `noteTextView.textContainerInset.height == 0` 隔离不回归。
3. **`tagsSection(for:sectionHeight:)`**：
   - 外层 `VStack` 设置 `.frame(height: sectionHeight, alignment: .top)`。
   - `SageSectionHeader("标签")` 固定在区块顶部。
   - 已选标签/添加标签输入框与建议标签列表放入 `ScrollView(.vertical, showsIndicators: true)`（配合 `.scrollBounceBehavior(.basedOnSize)`）并设置 `.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)`。
   - 标签较少时静默停靠在区块顶部，无多余滚动条；标签或建议较多超出 `20%` 分配高度时，在标签区块内垂直滚动，绝不溢出遮挡或撑破 `5:3:2` 比例。
4. **`sourceMetadataCard(for:)`**：
   - 保持按来源类型自适应固有高度，横向铺满 `.frame(maxWidth: .infinity, alignment: .leading)`，通过隐藏 `GeometryReader` + `PreferenceKey` 上报真实高度供 `resolvedVerticalSectionLayout(availableViewportHeight:sourceCardHeight:)` 实时计算。

---

## 5. 可观测性与验证策略

### 5.1 内部几何观测点

在 `HighlightInspectorView.swift` 内新增轻量级 `internal` 几何上报（参考 `HighlightListView.swift` 的 `WorkspacePaneHeaderFramesKey` 模式）：

```swift
internal enum InspectorLayoutRegionID: Hashable, Sendable {
    case quoteSection
    case noteSection
    case tagsSection
    case sourceMetadataCard
}

internal struct InspectorLayoutRegionFramesKey: PreferenceKey { ... }
```

在 `quoteSection`、`noteSection`、`tagsSection`、`sourceMetadataCard` 上上报各自 `.global` 坐标系 `CGRect`，使自动化 UI 测试能够精确断言渲染后的宽度、5:3:2 高度比与来源卡片底部停靠位置，避免脆弱的内部视图层级猜测。

### 5.2 自动化测试覆盖

1. **`HSplitView` 宽度与双向拖动回归测试**（托管 `NSWindow`）：
   - `2560pt` 大屏窗口：初始中栏宽度超过 `560pt`（约占分栏 `50%`），向右拖动分割线可继续加宽（受右栏 `420pt` 最小宽度约束），向左拖动可缩至 `320pt`。
   - `1440pt` MacBook 窗口：从初始位置向左右两个方向均可有效拖动分割线。
   - `1000pt` 最小窗口：中栏与右栏各自守住最小宽度，展开/收起侧栏不撑宽窗口。
2. **5:3:2 分配与双态判定算法单元测试**：
   - 覆盖 `NaN`、`-infinity`、`0`、负值、矮窗紧凑态（如 `viewport = 486, sourceCard = 108` → `isCompactWholePageScroll == true`, `total = 400`, `200 / 120 / 80`）、精确临界点（`viewport = 668, sourceCard = 108` → `isCompactWholePageScroll == false`, `total = 400`）、高屏扩展态（`viewport = 786` / `1286` → `isCompactWholePageScroll == false`, 精确 `5:3:2`）以及不同来源卡片高度（`58pt` / `108pt` / `175pt`）切换。
3. **右侧详情栏托管 `NSWindow` 几何测试**：
   - **宽且高窗口**（如 `1100 × 1100`）：
     - 四区块宽度均铺满右栏（`width ≈ 1100 - 64 = 1036pt`，显著大于旧 `640pt` 上限），左右边缘与顶栏对齐；
     - 摘录、批注、标签实测渲染高度均高于保底值，且严格满足 `5 : 3 : 2`（容差 `≤ 2pt`）；
     - 来源卡片底边精确停靠在窗口底部上方 `32pt`（`SageSpacing.section`）处，整页无多余留白。
   - **紧凑矮窗口**（如 `MainWindowContentView` `1000 × 600` 或 `HighlightInspectorView` `700 × 520`）：
     - 退化为整页一体滚动：摘录、批注、标签保持保底高度 `200 / 120 / 80`（容差 `≤ 2pt`）不被压扁；
     - 来源卡片紧随标签下方（间距 `32pt`）位于同一 `ScrollView` 内，整个内容文档高度大于视口高度，支持整页滚动查看。
   - **PDF 缺失警告态**：高屏下来源卡片增高后仍精确贴齐视口底部，且上方三区块按新剩余高度重新保持 `5 : 3 : 2`；矮窗下自动退化为整页一体滚动。
4. **全量回归与打包验证**：
   - `swift test` 全套测试（重点确认 `MainWindowLayoutAlignmentTests`、`CJKQuoteTopClippingTests`、`InspectorGoToSourceTests` 全部通过）。
   - `./scripts/bundle-app.sh` 构建验证成功。

---

## 6. 全局约束

- **Swift 6 严格并发**：所有新增数据结构标注 `Sendable`，UI 测试与 AppKit 宿主辅助函数标注 `@MainActor`。
- **禁止破坏既有尺寸不变量**：`MainWindowLayout.sidebarWidth == 256`、`highlightListMinWidth == 320`、`inspectorMinWidth == 420`、`expandedMinimumContentWidth == 998`、`minimumWindowWidth == 1000`、`minimumWindowHeight == 600`、`paneHeaderHeight == 56`。
- **CJK 顶部防裁剪隔离不回归**：仅 `quoteSection` 的 `TextEditor` 应用 `SageTextStyle.quoteLg.cjkTopOverflowInset`，`noteSection` 的 `TextEditor` 保持 `textContainerInset.height == 0`。
- **多语言与主题兼容**：复用既有 `SageColors`、`SageSpacing`、`SageRadius`、`SageBorder` 与 `L10n`，不硬编码颜色或文案。
