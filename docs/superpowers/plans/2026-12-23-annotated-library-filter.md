# Annotated Library Filter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an「已批注」(Annotated) library filter alongside「未批注」(Unannotated) that composes orthogonally with multi-source (OR), multi-tag (AND), and keyword search filters across Storage, ViewModel, expanded sidebar/topbar chips, collapsed topbar chips, and trilingual localization.

**Architecture:** Extend `AnnotationScope` with `.annotated`, add `HighlightFilter.annotated` and `togglingAnnotated()`, and upgrade `HighlightRepository.fetchCounts()` to return a `LibraryCounts` struct computed atomically in a single SQLite scan. Propagate `LibraryCounts` and `.annotated` through `LibraryViewModel`, `SidebarSelectionResolver`, `SidebarView`, and `MainWindowView` with matching `note.text` (annotated) / `note` (unannotated) SF Symbols and unified「已批注 / 未批注」trilingual copy.

**Tech Stack:** Swift 6 / SwiftPM, GRDB (`SQLite`), SwiftUI / AppKit (macOS 14+), Swift Testing (`Testing`), `AppLocalization` (`en`, `zh-Hans`, `zh-Hant`).

**Spec:** [docs/superpowers/specs/2026-12-23-annotated-library-filter-design.md](../specs/2026-12-23-annotated-library-filter-design.md)

## Global Constraints

- **Isolated worktree & serial execution**: Execute strictly serially (Task 1 → Task 2 → Task 3) on a dedicated feature branch inside `.worktrees/annotated-library-filter` (`feat/annotated-library-filter`); never edit implementation code directly on `main`.
- **No schema changes**: Do not modify SQLite tables or add migrations.
- **Exact annotation definition**: `.annotated` is strictly the complement of `.unannotated`, defined solely by `note` after trimming `' ' || char(9) || char(10) || char(13)` (`!= ''` for annotated, `= ''` for unannotated); tags do not affect annotation classification.
- **Atomic counts contract**: `HighlightRepository.fetchCounts() throws -> LibraryCounts` returns `LibraryCounts(all:annotated:unannotated:)` from one SQLite read so `annotated + unannotated == all` always holds.
- **Library ordering & SF Symbol pairing**: Both sidebar `librarySection` and collapsed topbar `collapsedFilterBar` render in exact order `全部高亮 (tray)` → `已批注 (note.text)` → `未批注 (note)` (collapsed topbar omits row icons on library chips as before, followed by `来源 ▾` → `标签 ▾`). Expanded active filter chips use `note.text` for `.annotated` and `note` for `.unannotated`.
- **Trilingual wording consistency**: Add `sidebar.annotated` (`Annotated` / `已批注` / `已批註`), unify `sidebar.unannotated` (`Unannotated` / `未批注` / `未批註`), and generalize `highlight_list.empty.filtered_description` across `en.lproj`, `zh-Hans.lproj`, and `zh-Hant.lproj`.
- **Global sidebar counts & unchanged export scope**: Counts stay global (no dynamic faceted counts), and `ExportService` / toolbar export semantics remain unchanged.

## Review Focus

1. **Whitespace-only notes (`" \t\n\r "`) count as `unannotated`, never `annotated`**: Both `fetchCounts()` and `fetchHighlights(filter: .annotated, ...)` must use identical whitespace trimming so whitespace-only notes never leak into `.annotated` and `counts.annotated + counts.unannotated == counts.all`. *(Pinned in Task 2)*
2. **Direct `.annotated ↔ .unannotated` switching preserves `sourceIDs` and `tagIDs`**: Calling `togglingAnnotated()` when `.unannotated` is active (or `togglingUnannotated()` when `.annotated` is active) must switch scope directly while preserving selected sources and tags; calling the same toggle again returns `annotationScope` to `.all`. *(Pinned in Task 2 & Task 3)*
3. **3D intersection with `.annotated` + multi-source OR + multi-tag AND + FTS5/LIKE search**: `fetchHighlights` must return only annotated highlights matching any selected source, all selected tags, and both English FTS5 and CJK `LIKE` queries, excluding unannotated highlights even when they match source, tags, and search text. *(Pinned in Task 2)*
4. **ViewModel lifecycle mutations preserve `.annotated` while `focusHighlight` resets to pure single source**: `reload()` pruning deleted sources/orphan tags, `mergeSources`, and `deleteSources` must keep `annotationScope == .annotated`; `canGoToSource(sourceID: A)` under `HighlightFilter(annotationScope: .annotated, sourceIDs: [A])` must return `true`, and `focusHighlight` must jump to `.source(A)`. *(Pinned in Task 3)*
5. **Collapsed topbar 5-chip layout remains strictly ordered and uncrushed at minimum window width (`1000pt`)**: At `1240pt` and `MainWindowView.minimumWindowWidth` (`1000pt`), `.all`, `.annotated`, `.unannotated`, `.sources`, `.tags` must stay in left-to-right order without crushing below intrinsic widths. *(Pinned in Task 3)*

## File Structure

- `Sources/AppLocalization/L10n.swift` & `Sources/AppLocalization/Resources/{en,zh-Hans,zh-Hant}.lproj/Localizable.strings` — Add `sidebar.annotated` (`L10n.Sidebar.annotated`), unify `sidebar.unannotated` (`未批注`/`未批註`), and generalize `highlight_list.empty.filtered_description`.
- `Sources/Storage/HighlightRepository.swift` — Add `LibraryCounts`, extend `AnnotationScope` with `.annotated`, add `HighlightFilter.annotated` and `togglingAnnotated()`, update `HighlightRepository.fetchCounts()` return type.
- `Sources/Storage/SQLiteHighlightRepository.swift` — Share SQL note-trimming expression across `.annotated`/`.unannotated` filtering in `fetchHighlights` and atomic 3-column `fetchCounts()`.
- `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift` — Adopt `LibraryCounts` on `counts` (Task 2 compile-time alignment) and support `.annotated` in `headerTitle(language:)` (Task 3).
- `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift` — Add `SidebarSelectionItem.annotated` and resolve `.annotated` in `items(for:)`.
- `Sources/JustHighlightsUI/Views/SidebarView.swift` — Add「已批注」row (`note.text`) between「全部高亮」and「未批注」, update「未批注」icon to `note`.
- `Sources/JustHighlightsUI/Views/MainWindowView.swift` — Support `.annotated` in `expandedActiveFilterChips` (`note.text`, `.unannotated` updated to `note`), add `CollapsedTopbarChipID.annotated`, and add independent「已批注」chip to `collapsedFilterBar`.
- Test suites: `Tests/AppLocalizationTests/AppLocalizationTests.swift`, `Tests/StorageTests/StorageCRUDTests.swift`, `Tests/StorageTests/StorageSearchTests.swift`, `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`, `Tests/JustHighlightsUITests/{AppLocalizationIntegrationTests,InspectorGoToSourceTests,LibraryViewModelAndBoardTests,MainWindowLayoutAlignmentTests,QuickNoteCancelTests,QuickNoteSaveAndViewTests,SidebarMultiSelectTests,SidebarRedesignTests}.swift`.

---

### Task 1: Add `sidebar.annotated` and Unify Annotation Copy in `AppLocalization`

**Files:**
- Modify: `Sources/AppLocalization/L10n.swift:414-421`
- Modify: `Sources/AppLocalization/Resources/en.lproj/Localizable.strings:110-112,158-160`
- Modify: `Sources/AppLocalization/Resources/zh-Hans.lproj/Localizable.strings:110-112,158-160`
- Modify: `Sources/AppLocalization/Resources/zh-Hant.lproj/Localizable.strings:110-112,158-160`
- Test: `Tests/AppLocalizationTests/AppLocalizationTests.swift:133-137,465-478`

**Interfaces:**
- Consumes: Existing `AppLocalization.string(_:language:)`.
- Produces:
  - `L10n.Sidebar.annotated(language: ResolvedLanguage? = nil) -> String`
  - Updated `L10n.Sidebar.unannotated(language:)` (`"Unannotated"` / `"未批注"` / `"未批註"`)
  - Updated `L10n.HighlightList.emptyFilteredDescription(language:)` (`"Try removing a source, tag, or annotation filter to see more highlights."` / `"尝试移除部分来源、标签或批注筛选条件以查看更多高亮。"` / `"請嘗試移除部分來源、標籤或批註篩選條件以檢視更多高亮。"`)

- [ ] **Step 1: Write the failing localization tests**

In `Tests/AppLocalizationTests/AppLocalizationTests.swift`:
1. Update the sidebar spot check around lines 133–137 to assert both `L10n.Sidebar.annotated` and unified `L10n.Sidebar.unannotated`:
```swift
#expect(L10n.Sidebar.annotated(language: .zhHans) == "已批注")
#expect(L10n.Sidebar.annotated(language: .zhHant) == "已批註")
#expect(L10n.Sidebar.annotated(language: .en) == "Annotated")

#expect(L10n.Sidebar.unannotated(language: .zhHans) == "未批注")
#expect(L10n.Sidebar.unannotated(language: .zhHant) == "未批註")
#expect(L10n.Sidebar.unannotated(language: .en) == "Unannotated")
```
2. Update the `emptyFilteredDescription` assertions around lines 465–478 to expect the generalized trilingual strings from Spec Section 6.2.

- [ ] **Step 2: Run `AppLocalizationTests` to verify it fails**

Run: `swift test --filter AppLocalizationTests`
Expected: FAIL to compile (`Type 'L10n.Sidebar' has no member 'annotated'`) and copy mismatches on `unannotated` / `emptyFilteredDescription`.

- [ ] **Step 3: Update `L10n.swift` and all three `Localizable.strings` files**

1. In `Sources/AppLocalization/L10n.swift`, add `L10n.Sidebar.annotated(language: ResolvedLanguage? = nil) -> String` returning `AppLocalization.string("sidebar.annotated", language: language)` right before `unannotated`.
2. In `en.lproj/Localizable.strings`, `zh-Hans.lproj/Localizable.strings`, and `zh-Hant.lproj/Localizable.strings`:
   - Add `"sidebar.annotated"` (`"Annotated"` / `"已批注"` / `"已批註"`).
   - Update `"sidebar.unannotated"` in `zh-Hans` to `"未批注"` and `zh-Hant` to `"未批註"` (keep `en` `"Unannotated"`).
   - Update `"highlight_list.empty.filtered_description"` to the exact strings in Spec Section 6.2.

- [ ] **Step 4: Run `AppLocalizationTests` and full `swift test` to verify**

Run: `swift test --filter AppLocalizationTests && swift test`
Expected: PASS (including `allLanguagesHaveIdenticalNonEmptyKeysAndMatchingFormatSpecifiers` and all UI localization integration tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/AppLocalization Tests/AppLocalizationTests/AppLocalizationTests.swift
git commit -m "feat(l10n): add annotated sidebar string and unify unannotated copy"
```

---

### Task 2: Add `LibraryCounts`, `AnnotationScope.annotated`, and SQLite `.annotated` Queries

**Files:**
- Modify: `Sources/Storage/HighlightRepository.swift:28-119,175-180`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift:160-172,430-452`
- Modify (compile-time `LibraryCounts` adoption): `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:98-102`
- Modify (compile-time proxy `fetchCounts()` signatures):
  - `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift:200`
  - `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift:768`
  - `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift:892,996`
  - `Tests/JustHighlightsUITests/QuickNoteCancelTests.swift:471`
  - `Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift:691`
  - `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift:676`
- Test: `Tests/StorageTests/StorageCRUDTests.swift`, `Tests/StorageTests/StorageSearchTests.swift`

**Interfaces:**
- Consumes: Existing `HighlightFilter`, `SQLiteHighlightRepository`, `SearchQueryBuilder`.
- Produces:
  - `public struct LibraryCounts: Equatable, Hashable, Sendable { public var all: Int; public var annotated: Int; public var unannotated: Int; public static let zero: LibraryCounts; public init(all: Int, annotated: Int, unannotated: Int) }`
  - `AnnotationScope.annotated`
  - `HighlightFilter.annotated`
  - `HighlightFilter.togglingAnnotated() -> HighlightFilter`
  - `HighlightRepository.fetchCounts() throws -> LibraryCounts`
  - `SQLiteHighlightRepository.fetchHighlights(filter:searchQuery:)` supporting `.annotated` alone and intersected with `sourceIDs`, `tagIDs`, and `searchQuery`

- [ ] **Step 1: Write failing tests in `StorageCRUDTests` and `StorageSearchTests`**

1. In `Tests/StorageTests/StorageCRUDTests.swift`:
   - Update existing `fetchCounts()` checks (including line 387 `LibraryCounts(all: 1, annotated: 0, unannotated: 1)`) to assert `counts.annotated` as well as `counts.all` and `counts.unannotated`.
   - Add a test covering `HighlightFilter.annotated`, `isAll` / `hasActiveFilters`, `togglingAnnotated()` (`.all → .annotated → .all`), direct mutual exclusion `.annotated ↔ .unannotated` via `togglingAnnotated()` / `togglingUnannotated()` while preserving `sourceIDs` and `tagIDs`, and `clearingAnnotationScope()`. *(Pins Review Focus #2)*
   - Add a test verifying `fetchCounts()` and `fetchHighlights(filter: .annotated, searchQuery: "")` classify empty and whitespace-only notes (`""`, `"   "`, `"\t\n\r "`) as `unannotated` (never `annotated`), preserve non-empty notes (even with leading/trailing whitespace) as `annotated`, and satisfy `counts.annotated + counts.unannotated == counts.all`. *(Pins Review Focus #1)*
   - Add a 3D intersection test for `HighlightFilter(annotationScope: .annotated, sourceIDs: [sA, sB], tagIDs: [aiTag, paperTag])` verifying:
     - returns only annotated highlights in `sA` or `sB` that have BOTH `#AI` and `#paper`;
     - excludes unannotated highlights even when they are in `sA`/`sB` and have both `#AI` and `#paper`;
     - excludes annotated highlights missing one tag or belonging to `sC`;
     - combines cleanly with FTS5 (English), LIKE (CJK / short substring), and combined queries. *(Pins Review Focus #3)*
2. In `Tests/StorageTests/StorageSearchTests.swift`:
   - Extend the filter+search test to verify `repo.fetchHighlights(filter: .annotated, searchQuery: "Swift")` (FTS5) and `repo.fetchHighlights(filter: .annotated, searchQuery: "Sw")` (LIKE) return only annotated matching highlights. *(Pins Review Focus #3)*

- [ ] **Step 2: Run `StorageTests` to verify tests fail**

Run: `swift test --filter StorageTests`
Expected: FAIL to compile (`LibraryCounts`, `.annotated`, `togglingAnnotated` not defined).

- [ ] **Step 3: Implement `LibraryCounts`, `AnnotationScope.annotated`, `HighlightFilter.togglingAnnotated()`, SQLite queries, and compile-time `fetchCounts()` signature updates**

1. In `Sources/Storage/HighlightRepository.swift`:
   - Define `public struct LibraryCounts: Equatable, Hashable, Sendable` with `all`, `annotated`, `unannotated`, `public static let zero = LibraryCounts(all: 0, annotated: 0, unannotated: 0)`, and `public init(all: Int, annotated: Int, unannotated: Int)`.
   - Add `case annotated` to `AnnotationScope`.
   - Add `public static let annotated = HighlightFilter(annotationScope: .annotated)` and `public func togglingAnnotated() -> HighlightFilter` (sets `copy.annotationScope = (annotationScope == .annotated) ? .all : .annotated`).
   - Update `HighlightRepository.fetchCounts() throws -> LibraryCounts`.
2. In `Sources/Storage/SQLiteHighlightRepository.swift`:
   - Extract a private static SQL snippet for the trimmed note expression (e.g., `trimmedNoteExpression(column:)` returning `"TRIM(\(column), ' ' || char(9) || char(10) || char(13))"`) so `fetchHighlights` and `fetchCounts` can never drift.
   - In `fetchHighlights(filter:searchQuery:)`, handle `case .annotated:` with `"\(Self.trimmedNoteExpression(column: "h.note")) != ''"`.
   - In `fetchCounts()`, return `LibraryCounts` from a single `SELECT` computing `all_count`, `annotated_count`, and `unannotated_count`, falling back to `.zero`.
3. Update `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:100` to `@Published public private(set) var counts: LibraryCounts = .zero`.
4. Update the 7 `func fetchCounts() throws -> LibraryCounts` forwarding methods across the 6 test files listed in **Files**.

- [ ] **Step 4: Run `StorageTests` and full `swift test` to verify**

Run: `swift test --filter StorageTests && swift test`
Expected: PASS across all targets.

- [ ] **Step 5: Commit**

```bash
git add Sources/Storage Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift Tests/StorageTests Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift Tests/JustHighlightsUITests
git commit -m "feat(storage): add LibraryCounts and annotated scope filtering"
```

---

### Task 3: Wire「已批注」Across Sidebar, ViewModel, Expanded/Collapsed Topbar, and UI Tests

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:185-200`
- Modify: `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift:1-38`
- Modify: `Sources/JustHighlightsUI/Views/SidebarView.swift:350-380`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:7-13,250-270,565-605`
- Test:
  - `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`
  - `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`
  - `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`
  - `Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift`
  - `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`
  - `Tests/JustHighlightsUITests/SidebarRedesignTests.swift`

**Interfaces:**
- Consumes:
  - `L10n.Sidebar.annotated(language:)` and `L10n.Sidebar.unannotated(language:)` from Task 1
  - `LibraryCounts`, `AnnotationScope.annotated`, `HighlightFilter.annotated`, `HighlightFilter.togglingAnnotated()` from Task 2
- Produces:
  - `SidebarSelectionItem.annotated` and `SidebarSelectionResolver.items(for:)` mapping `.annotated`
  - `LibraryViewModel.headerTitle(language:)` supporting `.annotated` alone and composed with sources/tags
  - `SidebarView.librarySection` rendering `全部高亮 (tray)` → `已批注 (note.text)` → `未批注 (note)`
  - `MainWindowContentView.expandedActiveFilterChips(for:language:)` producing `id: "annotation.annotated"` (`systemImage: "note.text"`) and `id: "annotation.unannotated"` (`systemImage: "note"`)
  - `CollapsedTopbarChipID.annotated` and `MainWindowContentView.collapsedFilterBar` rendering `全部高亮` → `已批注` → `未批注` → `来源 ▾` → `标签 ▾`

- [ ] **Step 1: Write failing UI and ViewModel tests**

1. `Tests/JustHighlightsUITests/SidebarRedesignTests.swift`:
   - Verify rendered sidebar strings contain `L10n.Sidebar.annotated(language: lang)` across `.en`, `.zhHans`, `.zhHant`.
   - Verify `SidebarSourceClickResolver.nextFilter` (plain click, re-click clear, `⌘`-click, `⇧`-click) preserves `annotationScope: .annotated` alongside `tagIDs`. *(Pins Review Focus #2)*
2. `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`:
   - Verify `SidebarSelectionResolver.items(for: .annotated) == [.annotated]`, `items(for: HighlightFilter(annotationScope: .annotated, sourceIDs: [a], tagIDs: [t])) == [.annotated, .source(a), .tag(t)]`, and `contextMenuSourceIDs(for: [.annotated, .source(a)]) == []`.
3. `Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift`:
   - Update existing `.unannotated` expanded chip expectations to `systemImage: "note"`.
   - Add `.annotated` expanded chip assertions: single `.annotated` chip (`id: "annotation.annotated"`, `title: L10n.Sidebar.annotated(...)`, `systemImage: "note.text"`, `action: .clearAnnotationScope`, no Clear button) and full 3D `.annotated + 2 sources + 2 tags` chip ordering + `.clearAnnotationScope` preserving sources/tags.
   - Verify `resolveSourcePopoverTap` and `resolveTagPopoverTap` preserve `annotationScope: .annotated`.
   - Verify `LibraryEmptyStateKind.resolve(searchQuery: "", filter: .annotated) == .emptyFiltered`.
   - Extend the hosted collapsed topbar layout test (lines 1110–1220) to require `frameBox.frames[.annotated]` at both `1240pt` and `MainWindowView.minimumWindowWidth` (`1000pt`), asserting strict left-to-right order (`allChip.maxX < annotatedChip.minX`, `annotatedChip.maxX < unannotatedChip.minX`, `unannotatedChip.maxX < sourcesChip.minX`) and that `compactAnnotated.width >= annotatedChip.width - 2` (uncrushed at `1000pt`). *(Pins Review Focus #5)*
4. `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift` & `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift` & `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`:
   - Verify `vm.counts` exposes `.all`, `.annotated`, `.unannotated` after `reload()`.
   - Verify `vm.headerTitle(language:)` formats `.annotated` alone and `.annotated + source(s) + tag(s)` across `.en`, `.zhHans`, `.zhHant`.
   - Verify `reload()` pruning deleted source/orphan tag, `mergeSources(from:into:)`, and `deleteSources(ids:)` all preserve `annotationScope == .annotated`. *(Pins Review Focus #4)*
   - Verify `canGoToSource(sourceID: A)` is `true` for `HighlightFilter(annotationScope: .annotated, sourceIDs: [A])`, and `focusHighlight(id:)` resets to pure `.source(A)`. *(Pins Review Focus #4)*

- [ ] **Step 2: Run `JustHighlightsUITests` to verify new tests fail**

Run: `swift test --filter JustHighlightsUITests`
Expected: FAIL (missing `SidebarSelectionItem.annotated`, `CollapsedTopbarChipID.annotated`, `headerTitle` missing `.annotated`, `expandedActiveFilterChips` missing `.annotated` and using `"note.text"` for `.unannotated`, sidebar missing `annotated`).

- [ ] **Step 3: Implement `.annotated` support in ViewModel, Resolver, SidebarView, and MainWindowView**

1. `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
   - In `headerTitle(language:)`, replace the `if filter.annotationScope == .unannotated` check with an exhaustive `switch filter.annotationScope` appending `L10n.Sidebar.annotated(language: language)` for `.annotated` and `L10n.Sidebar.unannotated(language: language)` for `.unannotated`.
2. `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`:
   - Add `case annotated` to `SidebarSelectionItem`.
   - In `items(for:)`, use an exhaustive `switch filter.annotationScope` to insert `.annotated` or `.unannotated`.
3. `Sources/JustHighlightsUI/Views/SidebarView.swift`:
   - In `librarySection`, render `SidebarNavRow` in order:
     1. `allHighlights` (`systemImage: "tray"`, `count: vm.counts.all`, `isSelected: vm.filter.isAll`)
     2. `annotated` (`systemImage: "note.text"`, `count: vm.counts.annotated`, `isSelected: vm.filter.annotationScope == .annotated`, action `vm.filter = vm.filter.togglingAnnotated()`)
     3. `unannotated` (`systemImage: "note"`, `count: vm.counts.unannotated`, `isSelected: vm.filter.annotationScope == .unannotated`, action `vm.filter = vm.filter.togglingUnannotated()`)
4. `Sources/JustHighlightsUI/Views/MainWindowView.swift`:
   - Add `case annotated` to `CollapsedTopbarChipID` (between `.all` and `.unannotated`).
   - In `expandedActiveFilterChips(for:language:)`, use an exhaustive `switch vm.filter.annotationScope`:
     - `.annotated` → `id: "annotation.annotated"`, `title: L10n.Sidebar.annotated(language: language)`, `systemImage: "note.text"`, `style: .standard`, `maxTitleWidth: nil`, `action: .clearAnnotationScope`
     - `.unannotated` → `id: "annotation.unannotated"`, `title: L10n.Sidebar.unannotated(language: language)`, `systemImage: "note"`, `style: .standard`, `maxTitleWidth: nil`, `action: .clearAnnotationScope`
   - In `collapsedFilterBar`, insert the `SageFilterChip` for `L10n.Sidebar.annotated(language: language)` with `count: vm.counts.annotated`, `isSelected: vm.filter.annotationScope == .annotated`, closing both popovers and setting `vm.filter = vm.filter.togglingAnnotated()`, modified with `.fixedSize(horizontal: true, vertical: false)` and `.reportCollapsedChipFrame(.annotated)` between `.all` and `.unannotated`.

- [ ] **Step 4: Run full test suite and app bundle build verification**

Run: `swift test && ./scripts/bundle-app.sh`
Expected: All Swift tests PASS and `.app` bundle builds cleanly.

- [ ] **Step 5: Commit**

```bash
git add Sources/JustHighlightsUI Tests/JustHighlightsUITests
git commit -m "feat(ui): add annotated library filter to sidebar and topbars"
```
