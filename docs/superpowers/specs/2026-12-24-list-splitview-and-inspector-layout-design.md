# JustHighlights 列表视图分栏宽度与右侧详情栏自适应布局设计规格

- **日期**：2026-12-24
- **状态**：已确认设计，待用户规格复核
- **目标范围**：
  1. 解除列表视图中栏（`HighlightListView`）在 `HSplitView` 中的 `maxWidth: 560` 硬上限，使小屏与大屏下默认分配均衡且分割线可自由向左右双向拖动；
  2. 移除右侧详情栏（`HighlightInspectorView`）正文区 `maxWidth: 640` 宽度限制，使其横向铺满右栏并与顶栏操作条对齐；
  3. 重构右侧详情栏纵向布局：来源元数据卡片始终固定沉底可见，上方剩余视口高度由「捕获摘录 : 批注 : 标签」严格按 `5 : 3 : 2` 分配，并以当前三区块总高度（`372pt`）作为保底最小高度。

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
3. **右侧栏纵向来源沉底 + 5:3:2 比例自适应**：
   - 来源元数据卡片始终固定在右侧视口底部可见，不随正文滚动消失，也不在底部留下大片空白；
   - 来源卡片上方剩余空间由「捕获摘录 : 批注 : 标签」严格按 `5 : 3 : 2` 分配；
   - 保底总高度采用当前三区块总高度（`372pt`）：当视口剩余高度大于保底值时，三区块同步放大并严格保持 `5 : 3 : 2` 填满视口；当视口高度较小（如 `600pt` 最小窗口）时，三区块保持 `372pt`（`5 : 3 : 2`）并在上半区滚动，来源卡片依然固定在底部完整可见。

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
- 上半区滚动内容与底部来源卡片容器均采用：
  - `.padding(.horizontal, SageSpacing.section)`（`32pt`）
  - `.frame(maxWidth: .infinity, alignment: .leading)`
- 与 `actionToolbar(for:)`（同样为 `.padding(.horizontal, SageSpacing.section)`）共享完全一致的左右边距，确保卡片右缘与删除图标按钮右缘垂直对齐。

### 4.2 整体纵向架构（来源卡片固定沉底）

将 `detailInspector(_ detail:)` 组织为四层 `VStack(spacing: 0)`：

```text
┌──────────────────────────────────────────────────────────┐
│ actionToolbar (56pt, horizontal padding 32pt)            │
├──────────────────────────────────────────────────────────┤ ← hairline (1pt)
│ GeometryReader (maxWidth: .infinity, maxHeight: .infinity)│
│  └─ ScrollView (顶部紧贴 hairline，尺寸 = upperProxy)      │
│      └─ VStack(alignment: .leading, spacing: 32pt)       │
│          ├─ quoteSection  (height = layout.quoteHeight)  │ ← 5/10
│          ├─ noteSection   (height = layout.noteHeight)   │ ← 3/10
│          └─ tagsSection   (height = layout.tagsHeight)   │ ← 2/10
│         padding: top 32pt, bottom 16pt, horizontal 32pt  │
├ ─ ─ ─ ─ ─ ─ ─ ─ ─ (无额外分隔线，总视觉间距 16+16=32pt) ─ ─┤
│ sourceMetadataFooter (固定在视口底部，始终可见)             │
│  └─ sourceMetadataCard (intrinsic height, full width)    │
│     padding: top 16pt, bottom 32pt, horizontal 32pt      │
└──────────────────────────────────────────────────────────┘
```

设计要点：

1. **零估算、零布局回环**：`sourceMetadataFooter` 作为 `GeometryReader` 的直接兄弟节点位于外层 `VStack` 底部。无论当前来源是纯应用（约 `58pt`）、普通网页/PDF（约 `108pt`）还是 PDF 文件缺失警告态（约 `175pt`），SwiftUI 都会先给 `sourceMetadataFooter` 分配其真实固有高度，再将精确剩余视口高度交给 `GeometryReader`。
2. **始终沉底可见**：即使窗口缩小至 `600pt` 最小高度，来源卡片仍固定停留在右栏底部可见区域内，不会被挤出视口，也不会在滚动摘录/批注/标签时移出视野。
3. **视觉间距统一**：上半区 `ScrollView` 底部内边距 `SageSpacing.gutterLG`（`16pt`）+ 底部 `sourceMetadataFooter` 顶部内边距 `SageSpacing.gutterLG`（`16pt`）= `32pt == SageSpacing.section`，与「摘录 → 批注」「批注 → 标签」的 `32pt` 节间距完全一致。
4. **顶栏对齐测试兼容**：上半区 `ScrollView` 位于 `GeometryReader` 顶部 `y = 0` 处、紧贴 `inspectorDivider` 下方，完全满足既有 `MainWindowLayoutAlignmentTests` 对最顶部 `NSScrollView` 顶边与 `inspectorDividerFrame.maxY` 对齐的断言。

### 4.3 5:3:2 纵向高度分配算法与保底总高度

#### 保底总高度推导（等于当前摘录 + 批注 + 标签总高度）

逐项核对当前 `HighlightInspectorView.swift` 与 `SageArchiveTheme.swift` 渲染高度：

| 区块 | 当前结构与高度计算 | 当前总高度 |
| --- | --- | --- |
| 捕获摘录 (`quoteSection`) | 标题行 + `gutterSM` (`~24pt`) + `TextEditor` (`minHeight: 96 + 2*inset`) + 纵向内边距 (`2*(18 - inset)`) = `24 + 132` | `156pt` |
| 批注 (`noteSection`) | 标题行 + `gutterSM` (`~24pt`) + `TextEditor` (`minHeight: 84`) + 纵向内边距 (`12 * 2`) = `24 + 108` | `132pt` |
| 标签 (`tagsSection`) | 标题行 + `gutterSM` (`~24pt`) + 标签/添加行 (`~24pt`) + 建议标签行 (`gutterSM 8 + top 4 + chip 24 = 36pt`) | `84pt` |
| **合计（保底总高度）** | `156 + 132 + 84` | **`372pt`** |

#### 纯函数计算契约

在 `HighlightInspectorView` 内定义可独立单测的纯值类型与静态算法：

```swift
internal struct InspectorVerticalSectionLayout: Equatable, Sendable {
    let totalSectionsHeight: CGFloat
    let quoteHeight: CGFloat
    let noteHeight: CGFloat
    let tagsHeight: CGFloat
}

internal enum InspectorVerticalLayoutMetrics {
    static let baseSectionsTotalHeight: CGFloat = 372
    static let quoteWeight: CGFloat = 5
    static let noteWeight: CGFloat = 3
    static let tagsWeight: CGFloat = 2
    static let totalWeight: CGFloat = quoteWeight + noteWeight + tagsWeight // 10

    static let upperScrollTopPadding: CGFloat = SageSpacing.section      // 32
    static let upperScrollBottomPadding: CGFloat = SageSpacing.gutterLG  // 16
    static let footerTopPadding: CGFloat = SageSpacing.gutterLG          // 16
    static let footerBottomPadding: CGFloat = SageSpacing.section        // 32
    static let sectionSpacing: CGFloat = SageSpacing.section             // 32

    static let upperScrollVerticalChrome: CGFloat =
        upperScrollTopPadding + upperScrollBottomPadding + sectionSpacing * 2 // 112
}
```

算法 `HighlightInspectorView.resolvedVerticalSectionLayout(availableScrollHeight: CGFloat) -> InspectorVerticalSectionLayout`：

1. 输入防护：若 `!availableScrollHeight.isFinite || availableScrollHeight <= 0`，按 `0` 处理。
2. 计算三区块可用净高度：
   `availableSectionsHeight = max(0, sanitizedHeight - upperScrollVerticalChrome)`
3. 与保底总高度取较大值：
   `effectiveTotal = max(baseSectionsTotalHeight, availableSectionsHeight)`
4. 严格按 `5 : 3 : 2` 分配（用减法计算 `tagsHeight` 避免浮点累积误差，保证三者和精确等于 `effectiveTotal`）：
   - `quoteHeight = effectiveTotal * (quoteWeight / totalWeight)`（`0.5`）
   - `noteHeight = effectiveTotal * (noteWeight / totalWeight)`（`0.3`）
   - `tagsHeight = effectiveTotal - quoteHeight - noteHeight`（精确 `0.2`）

#### 各窗口高度数值验证（以普通 PDF/Web 来源卡片 `~108pt` 为例）

| 窗口总高度 | 上半区视口高度 (`upperProxy`) | `effectiveTotal` | 摘录 (`50%`) | 批注 (`30%`) | 标签 (`20%`) | 上半区行为 |
| --- | --- | --- | --- | --- | --- | --- |
| `600pt`（最小窗口） | `~330pt` | `372.0pt`（保底） | `186.0pt` | `111.6pt` | `74.4pt` | 上半区可平滑滚动，来源卡片固定沉底可见 |
| `780pt`（默认窗口） | `~510pt` | `398.0pt` | `199.0pt` | `119.4pt` | `79.6pt` | 刚好铺满无需外层滚动，来源卡片沉底 |
| `900pt`（MacBook 屏幕） | `~630pt` | `518.0pt` | `259.0pt` | `155.4pt` | `103.6pt` | 等比放大铺满无下部留白 |
| `1400pt`（外接大屏） | `~1130pt` | `1018.0pt` | `509.0pt` | `305.4pt` | `203.6pt` | 等比放大铺满无下部留白 |

> 当 PDF 进入「文件缺失」警告态（卡片增高约 `67pt`）时，`upperProxy.size.height` 自动减少 `67pt`，三区块按 `5:3:2` 实时重算，不遮挡缺失警告与「重新定位」操作按钮。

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
4. **`sourceMetadataFooter(for:)`**：
   - 包裹 `sourceMetadataCard(for: detail)`，设置 `.padding(.horizontal, SageSpacing.section)`、`.padding(.top, InspectorVerticalLayoutMetrics.footerTopPadding)`、`.padding(.bottom, InspectorVerticalLayoutMetrics.footerBottomPadding)`、`.frame(maxWidth: .infinity, alignment: .leading)` 与 `.background(SageColors.surface)`。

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
2. **5:3:2 分配算法单元测试**：
   - 覆盖 `NaN`、`-infinity`、`0`、负值、紧凑高度（`< 484pt`，锁定保底 `372pt` → `186 / 111.6 / 74.4`）、精确临界点（`484pt`）、默认窗口高度（`510pt`）、大屏高度（`1130pt`），断言严格满足 `5:3:2` 且三者之和等于 `totalSectionsHeight`。
3. **右侧详情栏托管 `NSWindow` 几何测试**：
   - **宽且高窗口**（如 `1100 × 1100`）：
     - 四区块宽度均铺满右栏（`width ≈ 1100 - 64 = 1036pt`，显著大于旧 `640pt` 上限），左右边缘与顶栏对齐；
     - 摘录、批注、标签实测渲染高度均高于保底值，且严格满足 `5 : 3 : 2`（容差 `≤ 2pt`）；
     - 来源卡片底边停靠在窗口底部上方 `32pt`（`SageSpacing.section`）处且完全在视口内可见。
   - **紧凑矮窗口**（如 `700 × 600` 或 `MainWindowContentView` `1000 × 600`）：
     - 来源卡片依然完整停靠在窗口底部可见（`maxY <= windowHeight`）；
     - 上半区摘录、批注、标签保持保底高度 `186 / 111.6 / 74.4`（容差 `≤ 2pt`）不被压扁。
   - **PDF 缺失警告态**：来源卡片增高后仍完整停靠在窗口底部可见，且上方三区块按剩余高度重新保持 `5 : 3 : 2`。
4. **全量回归与打包验证**：
   - `swift test` 全套测试（重点确认 `MainWindowLayoutAlignmentTests`、`CJKQuoteTopClippingTests`、`InspectorGoToSourceTests` 全部通过）。
   - `./scripts/bundle-app.sh` 构建验证成功。

---

## 6. 全局约束

- **Swift 6 严格并发**：所有新增数据结构标注 `Sendable`，UI 测试与 AppKit 宿主辅助函数标注 `@MainActor`。
- **禁止破坏既有尺寸不变量**：`MainWindowLayout.sidebarWidth == 256`、`highlightListMinWidth == 320`、`inspectorMinWidth == 420`、`expandedMinimumContentWidth == 998`、`minimumWindowWidth == 1000`、`minimumWindowHeight == 600`、`paneHeaderHeight == 56`。
- **CJK 顶部防裁剪隔离不回归**：仅 `quoteSection` 的 `TextEditor` 应用 `SageTextStyle.quoteLg.cjkTopOverflowInset`，`noteSection` 的 `TextEditor` 保持 `textContainerInset.height == 0`。
- **多语言与主题兼容**：复用既有 `SageColors`、`SageSpacing`、`SageRadius`、`SageBorder` 与 `L10n`，不硬编码颜色或文案。
