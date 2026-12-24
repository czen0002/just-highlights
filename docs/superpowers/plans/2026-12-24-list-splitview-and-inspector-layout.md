# List SplitView & Adaptive Inspector Layout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the `560pt` middle-column ceiling in list view's `HSplitView` so both small and large screens default to a balanced 50/50 bidirectional split, and upgrade `HighlightInspectorView` to full-width horizontal alignment with a unified single-`ScrollView` vertical layout (`5:3:2` Quote/Note/Tags allocation with a `400pt` floor, bottom-aligned source card when viewport height is sufficient, and seamless whole-page scrolling when compact).

**Architecture:** Task 1 lifts `HighlightListView`'s `maxWidth` from `560` to `.infinity` in `MainWindowView.swift` while preserving `MainWindowLayout` minimums (`320pt` list, `420pt` inspector, `1000pt` minimum window width). Task 2 replaces `HighlightInspectorView`'s fixed `640pt` column and static editor caps with a `GeometryReader`-backed single `ScrollView`, live `sourceMetadataCard` height measurement, a pure `resolvedVerticalSectionLayout(availableViewportHeight:sourceCardHeight:)` allocator (`400pt` floor, strict `5:3:2` weights, `isCompactWholePageScroll` detection), and internal scrolling for Quote, Note, and Tags.

**Tech Stack:** Swift 6 / SwiftPM, SwiftUI / AppKit (macOS 14+), Swift Testing (`Testing`), `JustHighlightsUI`, `Storage`, `CoreModel`, `AppLocalization`.

**Spec:** [docs/superpowers/specs/2026-12-24-list-splitview-and-inspector-layout-design.md](../specs/2026-12-24-list-splitview-and-inspector-layout-design.md)

## Global Constraints

- **Isolated worktree & serial execution**: Execute strictly serially (Task 1 → Task 2) on a dedicated feature branch inside `.worktrees/list-splitview-inspector-layout` (`feat/list-splitview-inspector-layout`); never edit implementation code directly on `main`.
- **Preserve `MainWindowLayout` invariants**: `sidebarWidth == 256`, `highlightListMinWidth == 320`, `inspectorMinWidth == 420`, `splitDividerThickness == 1`, `expandedMinimumContentWidth == 998`, `minimumWindowWidth == 1000`, `minimumWindowHeight == 600`, `paneHeaderHeight == 56`, `trafficLightClearance == 76`.
- **Single-`ScrollView` vertical architecture**: Do not split `detailInspector` into `if/else` view branches across the compact/expanded threshold (keep one `ScrollView` so `TextEditor` focus/selection survives live window resizing); measure `sourceMetadataCard` height live rather than hardcoding it.
- **Exact vertical layout constants & ratio**: `baseSectionsTotalHeight == 400`, weights `5 : 3 : 2` (`quote = 0.5`, `note = 0.3`, `tags = total - quote - note`), uniform `SageSpacing.section` (`32pt`) outer padding and inter-section spacing (`scrollVerticalChrome == 160pt`), and internal scrolling in all three sections (Quote, Note, Tags).
- **CJK top-clipping isolation & pane-header alignment**: Keep `.sageTextEditorVerticalInset(verticalInset)` directly on `quoteSection`'s `TextEditor` (before padding) and untouched (`0`) on `noteSection`'s `TextEditor`; keep the inspector's topmost `NSScrollView` flush beneath `inspectorDivider`.
- **Swift 6 strict concurrency & scope discipline**: Mark all new value types `Sendable`, keep UI test helpers `@MainActor`, and do not modify `BoardGridView`, `SidebarView`, `emptySelectionInspector`, `multiSelectionInspector`, `QuickEditHighlightSheet`, or storage/localization layers.

## Review Focus

1. **Sidebar toggle at MacBook (`1440pt`) and large (`2560pt`) widths preserves balanced ~50/50 split and bidirectional drag, while `1000pt` protects `inspectorMinWidth`**: Toggling `isSidebarCollapsed` between expanded and collapsed must scale both panes symmetrically (~50/50) and allow dragging right beyond `560pt` and left to `320pt`, without snapping a `1000pt` window wider. *(Pinned in Task 1)*
2. **Non-finite, negative, zero, and sub-threshold inputs to `resolvedVerticalSectionLayout` clamp safely**: `.nan`, `.infinity`, `-.infinity`, `-100`, `0`, and sub-threshold heights must return `totalSectionsHeight == 400`, `quoteHeight == 200`, `noteHeight == 120`, `tagsHeight == 80`, and `isCompactWholePageScroll == true`, with `quote + note + tags == totalSectionsHeight`. *(Pinned in Task 2)*
3. **Switching source-card variants (App ~58pt, Web/PDF ~108pt, Missing-PDF warning ~175pt) dynamically updates threshold and 5:3:2 allocation**: A tall Missing-PDF warning card must stay bottom-aligned in tall viewports with recalculated 5:3:2 heights above it, and cleanly trigger whole-page scrolling when viewport height drops below its higher threshold. *(Pinned in Task 2)*
4. **Overflowing tags inside the `20%` `tagsSection` stay bounded via internal `ScrollView`**: Even with many assigned tags and suggestion chips at compact height (`tagsHeight == 80pt`), `tagsSection`'s rendered frame must remain `~80pt` (tolerance `<= 2pt`) without overflowing into `sourceMetadataCard` or distorting the `5:3:2` ratio. *(Pinned in Task 2)*
5. **CJK top-clipping protection, inspector Go-to-Source/Open-File interactivity, and 56pt header alignment remain green**: `CJKQuoteTopClippingTests`, `InspectorGoToSourceTests`, and `MainWindowLayoutAlignmentTests` must all pass alongside the new layout tests. *(Pinned in Task 2)*

## File Structure

- `Sources/JustHighlightsUI/Views/MainWindowView.swift` — Lift `HighlightListView` `maxWidth` from `560` to `.infinity` inside `workspaceContent`'s `HSplitView`.
- `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift` — Define `InspectorVerticalSectionLayout`, `InspectorVerticalLayoutMetrics`, `InspectorLayoutRegionID`, `InspectorLayoutRegionFramesKey`, and `resolvedVerticalSectionLayout(availableViewportHeight:sourceCardHeight:)`; refactor `detailInspector`, `quoteSection`, `noteSection`, `tagsSection`, and `sourceMetadataCard` to full-width fill and single-`ScrollView` 5:3:2 adaptive layout with live source-card height measurement.
- `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift` — Dedicated regression suite for Task 1 (`HSplitView` width distribution & bidirectional drag across `1000pt`/`1440pt`/`2560pt` and sidebar toggle) and Task 2 (pure 5:3:2/threshold tests + hosted `NSWindow` wide/tall, compact whole-page scroll, overflowing tags, and Missing-PDF source card geometry tests).

---

### Task 1: Unlock List View `HSplitView` Middle Column Width

**Files:**
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:728-745`
- Create: `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift`

**Interfaces:**
- Consumes: Existing `MainWindowContentView`, `MainWindowLayout`, `MainWindowSession`, `AppState`, `LibraryViewModel`.
- Produces:
  - `MainWindowContentView.workspaceContent` hosting `HighlightListView(vm: vm)` with `minWidth: MainWindowLayout.highlightListMinWidth`, `idealWidth: 420`, `maxWidth: .infinity`, `maxHeight: .infinity`.
  - Reusable test suite scaffold `ListSplitViewAndInspectorLayoutTests` in `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift` (extended in Task 2).

- [ ] **Step 1: Write the failing `HSplitView` width & bidirectional drag regression tests**

Create `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift` with `@Suite("List SplitView & Inspector Adaptive Layout", .serialized)` (`@MainActor`) and hosted `NSWindow` helpers (`makeHostedWindow`, `relayout`, `locateMasterDetailSplitView`, `makeAppStateAndDetail`, stub capture dependencies). Add two tests:

1. `largeScreenSplitViewDefaultsBalancedAndSupportsBidirectionalDrag()` — hosts `MainWindowContentView` at `2560 × 780` (expanded sidebar) and asserts:
   - Initial list pane width is balanced (~50% of `splitView.bounds.width`, `abs(listWidth - inspectorWidth) <= 4`) and strictly `> 560` (specifically `> 1000`).
   - Dragging divider right via `splitView.setPosition(1600, ofDividerAt: 0)` expands `arrangedSubviews[0].bounds.width` to `>= 1580` while `arrangedSubviews[1].bounds.width >= MainWindowLayout.inspectorMinWidth`.
   - Dragging divider right past maximum (`splitView.setPosition(splitView.bounds.width - 100, ofDividerAt: 0)`) clamps right pane to `>= MainWindowLayout.inspectorMinWidth` (`420`).
   - Dragging divider left via `splitView.setPosition(200, ofDividerAt: 0)` clamps list pane to `>= MainWindowLayout.highlightListMinWidth` (`320`) and `<= 330`.
   - Toggling `session.vm.toggleSidebar()` to collapsed widens the split view and keeps both panes balanced (~50/50, `abs(listWidth - inspectorWidth) <= 4`, both `> 1200`) and still draggable right beyond `1700`.

2. `macBookAndMinimumWidthSplitViewSupportBidirectionalDragAndSidebarToggle()` — hosts `MainWindowContentView` at `1440 × 780` and `1000 × 600` and asserts:
   - At `1440 × 780` expanded: initial list pane is balanced (`abs(listWidth - inspectorWidth) <= 4`, `> 560`), dragging right to `720` widens list pane to `>= 700` (keeping inspector `>= 420`), and dragging left to `360` shrinks list pane to `<= 380` (keeping list `>= 320`); toggling sidebar collapsed keeps panes balanced (~50/50, `> 700` each).
   - At `1000 × 600` expanded: list pane `>= 320`, inspector `>= 420`, and toggling sidebar collapsed/expanded keeps `window.contentLayoutRect.width <= MainWindowView.minimumWindowWidth + 1` while collapsed panes balance at `~500 / ~500`.

- [ ] **Step 2: Run the new tests to verify RED failure**

Run: `swift test --filter ListSplitViewAndInspectorLayoutTests`
Expected: FAIL because `HighlightListView` is clamped at `maxWidth: 560` (initial width at `2560pt` is `560pt`, rightward drag stays stuck at `560pt`).

- [ ] **Step 3: Remove the `560pt` `maxWidth` ceiling in `Sources/JustHighlightsUI/Views/MainWindowView.swift`**

In `MainWindowContentView.workspaceContent` (`Sources/JustHighlightsUI/Views/MainWindowView.swift:728-745`), change `HighlightListView(vm: vm)`'s `maxWidth: 560` to `maxWidth: .infinity`, leaving `minWidth: MainWindowLayout.highlightListMinWidth`, `idealWidth: 420`, `maxHeight: .infinity`, and `HighlightInspectorView(vm: vm)`'s `.frame(minWidth: MainWindowLayout.inspectorMinWidth, maxWidth: .infinity, maxHeight: .infinity)` unchanged.

- [ ] **Step 4: Run targeted and full tests to verify GREEN**

Run: `swift test --filter ListSplitViewAndInspectorLayoutTests && swift test --filter MainWindowLayoutAlignmentTests && swift test`
Expected: PASS across all tests.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/JustHighlightsUI/Views/MainWindowView.swift Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift
git commit -m "fix(ui): remove 560pt maxWidth cap on list view HSplitView column"
```

---

### Task 2: Full-Width Inspector & Unified Single-`ScrollView` 5:3:2 Vertical Layout

**Files:**
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift:225-510`
- Modify: `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift`

**Interfaces:**
- Consumes: `SageSpacing.section` (`32`), `SageTextStyle.quoteLg.cjkTopOverflowInset`, `.sageTextEditorVerticalInset(_:)`, existing `ListSplitViewAndInspectorLayoutTests` helpers from Task 1.
- Produces:
  - `internal struct InspectorVerticalSectionLayout: Equatable, Sendable` with properties `totalSectionsHeight`, `quoteHeight`, `noteHeight`, `tagsHeight: CGFloat` and `isCompactWholePageScroll: Bool`.
  - `internal enum InspectorVerticalLayoutMetrics` with `baseSectionsTotalHeight: CGFloat = 400`, `quoteWeight: CGFloat = 5`, `noteWeight: CGFloat = 3`, `tagsWeight: CGFloat = 2`, `totalWeight: CGFloat = 10`, `verticalPadding: CGFloat = SageSpacing.section`, `sectionSpacing: CGFloat = SageSpacing.section`, `scrollVerticalChrome: CGFloat = 160`.
  - `internal static func HighlightInspectorView.resolvedVerticalSectionLayout(availableViewportHeight: CGFloat, sourceCardHeight: CGFloat) -> InspectorVerticalSectionLayout`.
  - `internal enum InspectorLayoutRegionID: Hashable, Sendable` (`.quoteSection`, `.noteSection`, `.tagsSection`, `.sourceMetadataCard`) and `internal struct InspectorLayoutRegionFramesKey: PreferenceKey` (`defaultValue: [InspectorLayoutRegionID: CGRect] = [:]`).

- [ ] **Step 1: Write the failing unit & hosted `NSWindow` inspector layout tests**

Extend `Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift` with 4 tests:

1. `resolvedVerticalSectionLayoutComputesStrict532AndWholePageScrollThreshold()` — pure unit test asserting:
   - Non-finite/zero/negative inputs (`.nan`, `.infinity`, `-.infinity`, `-100`, `0`) for either `availableViewportHeight` or `sourceCardHeight` return `totalSectionsHeight == 400`, `quoteHeight == 200`, `noteHeight == 120`, `tagsHeight == 80`, `isCompactWholePageScroll == true`.
   - Compact viewport (`availableViewportHeight: 486, sourceCardHeight: 108`) returns `400 / 200 / 120 / 80` and `isCompactWholePageScroll == true`.
   - Exact threshold (`availableViewportHeight: 668, sourceCardHeight: 108`) returns `400 / 200 / 120 / 80` and `isCompactWholePageScroll == false`.
   - Expanded heights (`786` with `108` → `total == 518`, `259 / 155.4 / 103.6`; `1286` with `108` → `total == 1018`, `509 / 305.4 / 203.6`) satisfy `isCompactWholePageScroll == false`, `quote + note + tags == totalSectionsHeight`, and exact `5:3:2` ratios.
   - Source-card height variants (`58pt` App vs `108pt` Web/PDF vs `175pt` Missing-PDF) shift the exact `isCompactWholePageScroll` boundary (`618pt` vs `668pt` vs `735pt`) accordingly.

2. `inspectorWideAndTallViewportFillsWidthAllocates532AndAlignsSourceCardToBottom()` — hosts `HighlightInspectorView` (with `InspectorLayoutRegionFramesKey` observer) at `1100 × 1100` for a normal Web/PDF highlight and asserts:
   - All 4 region frames (`.quoteSection`, `.noteSection`, `.tagsSection`, `.sourceMetadataCard`) span full width (`abs(frame.width - (1100 - SageSpacing.section * 2)) <= 3`, strictly `> 900`, well above old `640pt` cap) with identical `minX` and `maxX` (tolerance `<= 2`).
   - Rendered heights exceed base values (`quote > 250`, `note > 150`, `tags > 100`) and strictly satisfy `5 : 3 : 2` (`abs(quote / total - 0.5) <= 0.01`, `abs(note / total - 0.3) <= 0.01`, `abs(tags / total - 0.2) <= 0.01`).
   - `sourceMetadataCard` rests cleanly at the bottom of the viewport (`abs((1100 - sourceFrame.maxY) - SageSpacing.section) <= 3`).

3. `inspectorCompactViewportDegradesToWholePageScrollWhileHolding400ptBase532AndBoundingOverflowTags()` — creates a highlight with 12 tags + 8 suggestion tags, hosts `HighlightInspectorView` at compact `700 × 520` (and also tests inside `MainWindowContentView` at `1000 × 600`), and asserts:
   - Quote, Note, and Tags rendered heights hold their `400pt` base 5:3:2 values (`abs(quote - 200) <= 2`, `abs(note - 120) <= 2`, `abs(tags - 80) <= 2`), proving overflowing tags stay bounded inside the `80pt` internal scroll band rather than expanding `tagsSection`.
   - `sourceMetadataCard` sits directly beneath `tagsSection` (`abs((sourceFrame.minY - tagsFrame.maxY) - SageSpacing.section) <= 3`) inside the same outer `ScrollView`, and the outer `NSScrollView` document height exceeds its clip view height (whole-page scroll active).

4. `inspectorMissingPDFWarningDynamicallyRecomputes532AndBottomAlignment()` — creates a PDF highlight pointing to a nonexistent local file (triggering the taller `.missing` warning card) and hosts `HighlightInspectorView` first at `900 × 1100` (tall) and then resizes to `900 × 700` (compact for the taller warning card):
   - At `900 × 1100`: `sourceMetadataCard` is taller than a normal PDF card (`> 140pt`), remains aligned to the bottom (`abs((1100 - sourceFrame.maxY) - SageSpacing.section) <= 3`), and Quote/Note/Tags recalculate to exact `5 : 3 : 2` above it.
   - At `900 × 700`: `availableSectionsHeight < 400`, so Quote/Note/Tags clamp to `200 / 120 / 80` and outer `ScrollView` activates whole-page scrolling.

- [ ] **Step 2: Run the new tests to verify RED failure**

Run: `swift test --filter ListSplitViewAndInspectorLayoutTests`
Expected: FAIL to compile (`InspectorVerticalSectionLayout`, `InspectorLayoutRegionID`, `InspectorLayoutRegionFramesKey`, `resolvedVerticalSectionLayout` not yet defined).

- [ ] **Step 3: Implement full-width & unified single-`ScrollView` 5:3:2 layout in `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`**

1. Add `InspectorVerticalSectionLayout`, `InspectorVerticalLayoutMetrics`, `InspectorLayoutRegionID`, `InspectorLayoutRegionFramesKey`, private `InspectorSourceCardHeightKey`, and `@State private var measuredSourceCardHeight: CGFloat = 0`.
2. Implement `internal static func resolvedVerticalSectionLayout(availableViewportHeight: CGFloat, sourceCardHeight: CGFloat) -> InspectorVerticalSectionLayout` following the exact 5-step algorithm in Spec Section 4.3 (sanitizing non-finite/non-positive inputs to `0`, computing `availableSectionsHeight`, `isCompactWholePageScroll`, `effectiveTotal = max(400, availableSectionsHeight)`, and `tagsHeight = effectiveTotal - quoteHeight - noteHeight`).
3. Refactor `detailInspector(_ detail:)` to keep `actionToolbar` + hairline divider at top, followed by `GeometryReader` filling `.frame(maxWidth: .infinity, maxHeight: .infinity)` containing one `ScrollView` sized to `bodyProxy.size` with `.padding(SageSpacing.section)` and `.frame(maxWidth: .infinity, alignment: .leading)` (no `maxWidth: 640`). Update `measuredSourceCardHeight` via `.onPreferenceChange(InspectorSourceCardHeightKey.self)` when `abs(measuredSourceCardHeight - newHeight) > 0.5`.
4. Update `quoteSection(for:sectionHeight:)`, `noteSection(for:sectionHeight:)`, `tagsSection(for:sectionHeight:)`, and `sourceMetadataCard(for:)`:
   - `quoteSection`: `.frame(height: sectionHeight, alignment: .top)`, `.reportInspectorLayoutRegionFrame(.quoteSection)`; `TextEditor` uses `.frame(maxWidth: .infinity, maxHeight: .infinity)` (no `240` cap) with `.sageTextEditorVerticalInset(verticalInset)` directly on `TextEditor`.
   - `noteSection`: `.frame(height: sectionHeight, alignment: .top)`, `.reportInspectorLayoutRegionFrame(.noteSection)`; `TextEditor` and its `ZStack(alignment: .topLeading)` use `.frame(maxWidth: .infinity, maxHeight: .infinity)` (no `180` cap), without `.sageTextEditorVerticalInset`.
   - `tagsSection`: `.frame(height: sectionHeight, alignment: .top)`, `.reportInspectorLayoutRegionFrame(.tagsSection)`; keep `SageSectionHeader` fixed at top and wrap the tag chips + suggestions `VStack` in `ScrollView(.vertical, showsIndicators: true)` with `.scrollBounceBehavior(.basedOnSize)` and `.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)`.
   - `sourceMetadataCard`: `.frame(maxWidth: .infinity, alignment: .leading)`, attach live height reporting (`InspectorSourceCardHeightKey`) and `.reportInspectorLayoutRegionFrame(.sourceMetadataCard)`.

- [ ] **Step 4: Run targeted tests, regression suites, full `swift test`, and app bundle script**

Run:
```bash
swift test --filter ListSplitViewAndInspectorLayoutTests
swift test --filter "MainWindowLayoutAlignmentTests|CJKQuoteTopClippingTests|InspectorGoToSourceTests"
swift test
./scripts/bundle-app.sh
```
Expected: All tests PASS and `./scripts/bundle-app.sh` exits 0 cleanly.

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/JustHighlightsUI/Views/HighlightInspectorView.swift Tests/JustHighlightsUITests/ListSplitViewAndInspectorLayoutTests.swift
git commit -m "feat(ui): make inspector full-width with 5:3:2 adaptive vertical layout"
```
