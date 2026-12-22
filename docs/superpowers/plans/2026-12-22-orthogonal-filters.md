# Orthogonal Filters (Annotation Scope × Sources × Tags) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Refactor `HighlightFilter` from a mutually exclusive enum into a 3-dimensional orthogonal filter (`AnnotationScope` × `sourceIDs` × `tagIDs`) with multi-tag AND intersection, orthogonal sidebar/collapsed-topbar interactions, dismissible expanded active filter chips, and 3-state empty views across List and Board modes.

**Architecture:** Evolve `HighlightFilter` in `Storage` into an immutable struct with backward-compatible static factories (`.all`, `.unannotated`, `.source(_:)`, `.sources(_:)`, `.tag(_:)`) and orthogonal pure transform helpers, then compose independent SQL `AND` predicates in `SQLiteHighlightRepository`. Update `LibraryViewModel`, `SidebarSelectionResolver`, and `SidebarView` so every dimension preserves the other two across clicks, reloads, merges, and deletions, and finish with the expanded dismissible filter chips bar, multi-tag collapsed popover, and 3-state empty views in `JustHighlightsUI`.

**Tech Stack:** Swift 6 / SwiftPM, GRDB (`SQLite`), SwiftUI / AppKit (macOS 14+), Swift Testing (`Testing`), `AppLocalization` (`en`, `zh-Hans`, `zh-Hant`).

**Spec:** [docs/superpowers/specs/2026-12-22-orthogonal-filters-design.md](../specs/2026-12-22-orthogonal-filters-design.md)

## Global Constraints

- **Isolated worktree & serial execution**: All tasks execute strictly serially (Task 1 → Task 2 → Task 3 → Task 4) on a dedicated feature branch inside `.worktrees/orthogonal-filters` (`feat/orthogonal-filters`); never edit directly on `main`.
- **No schema changes**: Do not modify SQLite tables or add migrations; use existing `highlights`, `sources`, `tags`, `highlight_tags`, and `highlights_fts`.
- **Three orthogonal dimensions**: `AnnotationScope` (`.all` / `.unannotated`, extensible to `.annotated`), `sourceIDs: Set<UUID>` (OR within sources), `tagIDs: Set<UUID>` (AND within tags), combined via `AND` across dimensions and with `searchQuery`.
- **Global sidebar counts**: Keep sidebar and collapsed popover counts global (`vm.counts`, `summary.highlightCount`); do not add dynamic faceted counts.
- **Export scope unchanged**: `ExportService` and toolbar export continue exporting by `activeSourceSummary` / `selectedSourceSummaries` / `.all`.
- **Expanded multi-source chip**: Aggregate `>= 2` selected sources into a single `[folder + selectedSourcesHeader + ×]` chip with no dropdown menu; render each selected tag as its own dismissible `#tag ×` chip; show trailing `Clear` button only when `>= 2` active chips are shown.
- **Trilingual parity**: Every new `L10n` key must exist with identical format specifiers across `en.lproj`, `zh-Hans.lproj`, and `zh-Hant.lproj`.

## Review Focus

1. **Orphan tag / external deletion pruning preserves sibling dimensions**: When `reload()` prunes a deleted source ID or an auto-cleaned orphan tag ID, `filter` must drop only the vanished ID(s) and keep the remaining active dimensions (`annotationScope`, remaining `sourceIDs`, remaining `tagIDs`) instead of resetting to `.all` or leaving ghost IDs. *(Pinned in Task 3)*
2. **Multi-tag AND excludes partial-tag matches under multi-source OR + unannotated + search**: Selecting `#AI` + `#paper` must return only highlights carrying both tags (never highlights with only one), even when combined with multiple sources (`source_id IN (...)`), `.unannotated`, and FTS5/CJK `LIKE` search. *(Pinned in Task 2)*
3. **Source merge & batch delete preserve `annotationScope` and `tagIDs`**: Merging or deleting sources while `.unannotated` and tags are active must update only `filter.sourceIDs` and leave `annotationScope` and `tagIDs` intact. *(Pinned in Task 3)*
4. **Inspector `canGoToSource` stays enabled for single-source + tag or unannotated**: Viewing a highlight under `HighlightFilter(annotationScope: .unannotated, sourceIDs: [A])` or `HighlightFilter(sourceIDs: [A], tagIDs: [T])` must report `canGoToSource(sourceID: A) == true`, and `focusHighlight` must navigate cleanly to pure `.source(A)`. *(Pinned in Task 3)*
5. **Empty state distinguishes search, active filters, and truly empty library independently**: Combined filter returning 0 highlights must show the filtered empty state with `Clear Filters` (never first-capture shortcut onboarding); when both `searchQuery` and `filter.hasActiveFilters` are active, clearing search preserves `filter` and clearing filters preserves `searchQuery`. *(Pinned in Task 4)*

## File Structure

- `Sources/AppLocalization/L10n.swift` & `Sources/AppLocalization/Resources/{en,zh-Hans,zh-Hant}.lproj/Localizable.strings` — 7 new localized keys for multi-tag fallback header, filter chip clear/remove actions, and filtered empty state.
- `Sources/Storage/HighlightRepository.swift` — `AnnotationScope` enum and `HighlightFilter` orthogonal struct + static factories + pure transform helpers.
- `Sources/Storage/SQLiteHighlightRepository.swift` — Independent `AND`-composed SQL clauses for `annotationScope`, `sourceIDs`, `tagIDs` (per-tag `EXISTS`), and `searchQuery`.
- `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift` — `selectedTagSummaries`, multi-dimension `headerTitle(language:)`, orthogonal `reload()` pruning, orthogonal `mergeSources`/`deleteSources` convergence, pure-single-source `canGoToSource(sourceID:)`.
- `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift` — Multi-dimensional `items(for:)`, removal of legacy mutually exclusive `resolve(previous:next:)`.
- `Sources/JustHighlightsUI/Views/SidebarView.swift` — Orthogonal `SidebarSourceClickResolver` (plain re-click on sole selected source clears sources; preserves `annotationScope` & `tagIDs`), direct multi-tag toggle on `SageTagChip`, toggleable `Unannotated`, reset-all `All Highlights`.
- `Sources/JustHighlightsUI/Theme/SageArchiveComponents.swift` — Reusable `SageActiveFilterChip` component matching Sage Archive tokens.
- `Sources/JustHighlightsUI/Views/MainWindowView.swift` — Expanded `activeFilterChipsBar` (dismissible chips + count + `Clear` when `>= 2` chips), collapsed topbar independent active chips, multi-tag `collapsedTagsChipTitle`, orthogonal `resolveSourcePopoverTap` & `resolveTagPopoverTap` (tags stay open on tap; `All Sources` / `All Tags` clear only their own dimension).
- `Sources/JustHighlightsUI/Views/HighlightListView.swift` & `Sources/JustHighlightsUI/Views/BoardGridView.swift` — 3-state empty view helper (`emptyLibrary` / `emptyFiltered` / `emptySearch`) with independent `Clear Search` and `Clear Filters` actions.

---

### Task 1: Add Trilingual Localization Keys and `L10n` Helpers

**Files:**
- Modify: `Sources/AppLocalization/L10n.swift:344-366,576-595`
- Modify: `Sources/AppLocalization/Resources/en.lproj/Localizable.strings`
- Modify: `Sources/AppLocalization/Resources/zh-Hans.lproj/Localizable.strings`
- Modify: `Sources/AppLocalization/Resources/zh-Hant.lproj/Localizable.strings`
- Test: `Tests/AppLocalizationTests/AppLocalizationTests.swift`

**Interfaces:**
- Consumes: Existing `AppLocalization.string(_:language:)` and `AppLocalization.formatted(_:language:_:)`.
- Produces:
  - `L10n.MainWindow.selectedTagsHeader(_ count: Int, language: ResolvedLanguage? = nil) -> String`
  - `L10n.MainWindow.clearAllFilters(language: ResolvedLanguage? = nil) -> String`
  - `L10n.MainWindow.removeFilterAccessibility(_ label: String, language: ResolvedLanguage? = nil) -> String`
  - `L10n.HighlightList.emptyFilteredTitle(language: ResolvedLanguage? = nil) -> String`
  - `L10n.HighlightList.emptyFilteredDescription(language: ResolvedLanguage? = nil) -> String`
  - `L10n.HighlightList.clearFiltersButton(language: ResolvedLanguage? = nil) -> String`

- [ ] **Step 1: Write the failing localization tests**

Add a `@Test` in `Tests/AppLocalizationTests/AppLocalizationTests.swift` asserting exact trilingual values and pluralization for all 6 new `L10n` methods:
```swift
@Test("L10n exposes orthogonal filter and filtered empty-state strings across all languages")
func l10nExposesOrthogonalFilterStringsAcrossAllLanguages() {
    #expect(L10n.MainWindow.selectedTagsHeader(1, language: .en) == "1 Selected Tag")
    #expect(L10n.MainWindow.selectedTagsHeader(2, language: .en) == "2 Selected Tags")
    #expect(L10n.MainWindow.selectedTagsHeader(2, language: .zhHans) == "已选 2 个标签")
    #expect(L10n.MainWindow.selectedTagsHeader(2, language: .zhHant) == "已選 2 個標籤")

    #expect(L10n.MainWindow.clearAllFilters(language: .en) == "Clear")
    #expect(L10n.MainWindow.clearAllFilters(language: .zhHans) == "清除")
    #expect(L10n.MainWindow.clearAllFilters(language: .zhHant) == "清除")

    #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .en) == "Remove filter #AI")
    #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .zhHans) == "移除筛选 #AI")
    #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .zhHant) == "移除篩選 #AI")

    #expect(L10n.HighlightList.emptyFilteredTitle(language: .en) == "No Matching Highlights")
    #expect(L10n.HighlightList.emptyFilteredTitle(language: .zhHans) == "没有符合筛选条件的高亮")
    #expect(L10n.HighlightList.emptyFilteredTitle(language: .zhHant) == "沒有符合篩選條件的高亮")

    #expect(L10n.HighlightList.emptyFilteredDescription(language: .en) == "Try removing a source, tag, or unannotated filter to see more highlights.")
    #expect(L10n.HighlightList.emptyFilteredDescription(language: .zhHans) == "尝试移除部分来源、标签或未批注筛选条件以查看更多高亮。")
    #expect(L10n.HighlightList.emptyFilteredDescription(language: .zhHant) == "請嘗試移除部分來源、標籤或未批註篩選條件以檢視更多高亮。")

    #expect(L10n.HighlightList.clearFiltersButton(language: .en) == "Clear Filters")
    #expect(L10n.HighlightList.clearFiltersButton(language: .zhHans) == "清除筛选条件")
    #expect(L10n.HighlightList.clearFiltersButton(language: .zhHant) == "清除篩選條件")
}
```

- [ ] **Step 2: Run `AppLocalizationTests` to verify it fails**

Run: `swift test --filter AppLocalizationTests`
Expected: FAIL to compile (`selectedTagsHeader`, `clearAllFilters`, `removeFilterAccessibility`, `emptyFilteredTitle`, `emptyFilteredDescription`, `clearFiltersButton` not found).

- [ ] **Step 3: Add the 7 `.strings` keys across all 3 locales and the 6 `L10n` methods**

Add keys from Spec Section 6 to `en.lproj/Localizable.strings`, `zh-Hans.lproj/Localizable.strings`, and `zh-Hant.lproj/Localizable.strings`:
- `main_window.header.selected_tags_one` / `main_window.header.selected_tags_other`
- `main_window.filter.clear_all`
- `main_window.filter.remove_accessibility`
- `highlight_list.empty.filtered_title`
- `highlight_list.empty.filtered_description`
- `highlight_list.empty.clear_filters`

Implement the 6 static methods in `Sources/AppLocalization/L10n.swift` (`L10n.MainWindow` and `L10n.HighlightList`) matching the exact signatures in the Interfaces block.

- [ ] **Step 4: Run `AppLocalizationTests` to verify parity and spot checks pass**

Run: `swift test --filter AppLocalizationTests`
Expected: PASS (including `allLanguagesHaveIdenticalNonEmptyKeysAndMatchingFormatSpecifiers`).

- [ ] **Step 5: Commit**

```bash
git add Sources/AppLocalization/L10n.swift \
  Sources/AppLocalization/Resources/en.lproj/Localizable.strings \
  Sources/AppLocalization/Resources/zh-Hans.lproj/Localizable.strings \
  Sources/AppLocalization/Resources/zh-Hant.lproj/Localizable.strings \
  Tests/AppLocalizationTests/AppLocalizationTests.swift
git commit -m "feat(l10n): add orthogonal filter and filtered empty-state strings"
```

---

### Task 2: Refactor `HighlightFilter` to 3D Orthogonal Struct and SQLite Composed Queries

**Files:**
- Modify: `Sources/Storage/HighlightRepository.swift:29-57`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift:152-241`
- Test: `Tests/StorageTests/StorageCRUDTests.swift:451-535`

**Interfaces:**
- Consumes: Existing SQLite tables (`highlights`, `sources`, `highlight_tags`, `highlights_fts`) and `SearchQueryBuilder`.
- Produces:
  - `public enum AnnotationScope: Hashable, Sendable { case all; case unannotated }`
  - `public struct HighlightFilter: Hashable, Sendable` with stored properties `annotationScope: AnnotationScope`, `sourceIDs: Set<UUID>`, `tagIDs: Set<UUID>`
  - Computed properties: `isAll: Bool`, `hasActiveFilters: Bool`, `selectedSourceIDs: Set<UUID>`, `selectedTagIDs: Set<UUID>`
  - Static factories: `.all`, `.unannotated`, `.source(_:)`, `.sources(_:)`, `.forSources(_:)`, `.tag(_:)`, `.tags(_:)`
  - Orthogonal transforms: `togglingUnannotated()`, `clearingAnnotationScope()`, `settingSources(_:)`, `clearingSources()`, `togglingTag(_:)`, `clearingTags()`
  - `SQLiteHighlightRepository.fetchHighlights(filter:searchQuery:)` supporting all 3 orthogonal dimensions + search.

- [ ] **Step 1: Write failing unit tests for `HighlightFilter` transforms and SQLite 3D orthogonal queries**

In `Tests/StorageTests/StorageCRUDTests.swift`:
1. Update the `.sources([])` assertion in `fetchHighlightsSupportsMultiSourceFilterAndEmptySources` (lines 532-534): assert `HighlightFilter.sources([]) == .all` and `fetchHighlights(filter: .sources([]), searchQuery: "")` returns all 4 highlights (`[hA2.id, hC.id, hB.id, hA1.id]`).
2. Add a new `@Test("HighlightFilter orthogonal helpers and SQLite 3D intersection queries")` that verifies:
   - Pure transforms: starting from `.all`, `togglingUnannotated()` → `.unannotated`, chaining `.settingSources([aID, bID]).togglingTag(aiID).togglingTag(paperID)` sets all 3 dimensions; `togglingTag(aiID)` removes only `aiID`; `clearingSources()` / `clearingTags()` / `clearingAnnotationScope()` clear only their own dimension; `isAll` & `hasActiveFilters` reflect state accurately.
   - SQLite queries with seeded highlights across 3 sources (`sA`, `sB`, `sC`), tags (`#AI`, `#paper`, `#swift`), annotated vs unannotated notes, and English + CJK quotes:
     - Single source + single tag (`HighlightFilter(sourceIDs: [sA], tagIDs: [aiID])`)
     - Multi-source OR + single tag (`HighlightFilter(sourceIDs: [sA, sB], tagIDs: [aiID])`)
     - Multi-tag AND (`HighlightFilter(tagIDs: [aiID, paperID])`) returns only highlights having **both** `#AI` and `#paper`, excluding highlights having only `#AI` or only `#paper` *(Review Focus #2)*
     - Full 3D intersection (`HighlightFilter(annotationScope: .unannotated, sourceIDs: [sA, sB], tagIDs: [aiID, paperID])`) excludes annotated highlights and highlights from `sC`
     - Full 3D intersection + FTS5 search query and + CJK `LIKE` search query each return only matching highlights.

- [ ] **Step 2: Run `StorageTests` to verify it fails**

Run: `swift test --filter StorageTests`
Expected: FAIL to compile (`AnnotationScope`, `togglingUnannotated`, `settingSources`, `togglingTag`, etc. do not exist).

- [ ] **Step 3: Implement `AnnotationScope`, `HighlightFilter` struct, and SQLite `fetchHighlights` composition**

1. In `Sources/Storage/HighlightRepository.swift`, replace `public enum HighlightFilter` with `AnnotationScope` and `HighlightFilter` matching Spec Section 3.1 verbatim.
2. In `Sources/Storage/SQLiteHighlightRepository.swift`, replace the `switch filter` in `fetchHighlights(filter:searchQuery:)` with three independent `if` blocks:
   - `if filter.annotationScope == .unannotated` → append whitespace-trimmed empty-note predicate
   - `if !filter.sourceIDs.isEmpty` → `h.source_id = ?` (count 1) or sorted `h.source_id IN (?, ...)` (count > 1)
   - `if !filter.tagIDs.isEmpty` → for each sorted `tagID` in `filter.tagIDs.map(\.uuidString).sorted()`, append `EXISTS (SELECT 1 FROM highlight_tags ht WHERE ht.highlight_id = h.id AND ht.tag_id = ?)`
   - Leave the `switch strategy` search block unchanged so all predicates compose with `AND`.

- [ ] **Step 4: Run `StorageTests` to verify all storage tests pass**

Run: `swift test --filter StorageTests`
Expected: PASS (all tests in `StorageTests`, including existing search, CRUD, merge, and new 3D orthogonal query tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/Storage/HighlightRepository.swift \
  Sources/Storage/SQLiteHighlightRepository.swift \
  Tests/StorageTests/StorageCRUDTests.swift
git commit -m "feat(storage): refactor HighlightFilter to 3D orthogonal struct and SQLite queries"
```

---

### Task 3: Upgrade `LibraryViewModel`, `SidebarSelectionResolver`, and `SidebarView` for Orthogonal Filtering

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:149-200,298-312,668-704`
- Modify: `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift:18-150`
- Modify: `Sources/JustHighlightsUI/Views/SidebarView.swift:21-93,360-474`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:250-310,693-698` *(minimal enum-to-struct compile bridge only so the full workspace compiles cleanly; full MainWindowView UI/popover upgrade is Task 4)*
- Test: `Tests/JustHighlightsUITests/SidebarRedesignTests.swift`
- Test: `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`
- Test: `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`
- Test: `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`

**Interfaces:**
- Consumes: `AnnotationScope`, `HighlightFilter` (Task 2), `L10n.MainWindow.selectedTagsHeader` (Task 1).
- Produces:
  - `LibraryViewModel.selectedTagSummaries: [TagSummary]` (ordered by `vm.tags`)
  - `LibraryViewModel.isSingleSourceFilter: Bool` (`filter.sourceIDs.count == 1`)
  - `LibraryViewModel.activeSourceSummary: SourceSummary?` (based on `filter.sourceIDs.count == 1`)
  - `LibraryViewModel.headerTitle(language: ResolvedLanguage?) -> String` (joins active `[annotation, source, tags]` segments with `" · "`)
  - `LibraryViewModel.canGoToSource(sourceID: UUID) -> Bool` (`!(filter == .source(sourceID) && !hasActiveSearchQuery)`)
  - `SidebarSelectionResolver.items(for filter: HighlightFilter) -> Set<SidebarSelectionItem>` (multi-dimensional; legacy `resolve(previous:next:)` removed)
  - `SidebarSourceClickResolver.nextFilter(...)` (preserves `annotationScope` & `tagIDs`; plain re-click on sole selected source clears `sourceIDs`)

- [ ] **Step 1: Write and update failing tests covering orthogonal sidebar clicks, pruning, merge/delete convergence, `canGoToSource`, and multi-dimension `headerTitle`**

1. `Tests/JustHighlightsUITests/SidebarRedesignTests.swift`:
   - Update `plainClickSelectsSingleSourceAndSetsAnchor`: assert plain click on `b` from `.unannotated`, `.tag(t)`, or `HighlightFilter(annotationScope: .unannotated, sourceIDs: [a], tagIDs: [t])` sets `sourceIDs == [b]` while **preserving** `prior.annotationScope` and `prior.tagIDs`.
   - Add assertion: plain click on `a` when `current.sourceIDs == [a]` (with `.unannotated` and `tagIDs: [t]`) clears `sourceIDs` (`sourceIDs == []`, `anchorSourceID == nil`) while preserving `.unannotated` and `[t]`.
   - Update `commandClickTogglesSourcesAndNormalizesSingleOrEmpty`: verify `Cmd`-click from `.unannotated` / `.tag(t)` preserves `annotationScope` & `tagIDs` while toggling `sourceIDs`; verify `Shift`-click & `Cmd+Shift`-click preserve `annotationScope` & `tagIDs`.
2. `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`:
   - Update `sidebarSelectionResolverMapsFilterToItemsAndHandlesEmptySources` for 3D `items(for:)` (e.g., `HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, b], tagIDs: [t])` → `[.unannotated, .source(a), .source(b), .tag(t)]`) and remove obsolete `resolve(previous:next:)` test.
   - Add tests for **Review Focus #1 & #3**:
     - `reload()` pruning when an external delete removes one source or an edit/delete causes an active tag to become orphan and disappear: asserts only the vanished ID is removed while `annotationScope` and remaining `sourceIDs`/`tagIDs` stay intact.
     - `mergeSources` and `deleteSources` while `annotationScope == .unannotated` and `tagIDs == [tagID]`: asserts `sourceIDs` converges while `annotationScope` and `tagIDs` are preserved.
   - Add test for `vm.selectedTagSummaries` ordering (matches `vm.tags`) and `vm.headerTitle(language:)` across single-dimension, multi-tag (`#AI +1` and fallback), and 3D combined (`未批注 · Alpha Guide · #AI +1`).
3. `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`:
   - Add assertions for **Review Focus #4**: `canGoToSource(sourceID: sourceA.id) == true` when `vm.filter == HighlightFilter(sourceIDs: [sourceA.id], tagIDs: [tagID])` and when `vm.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [sourceA.id])`; verify `focusHighlight(id: hA.id)` resets to pure `.source(sourceA.id)` with empty `tagIDs` and `.all` annotation scope.
4. `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`:
   - Add combined multi-tag fallback (`HighlightFilter(tagIDs: [UUID(), UUID()])`) and 3D combined `headerTitle` assertions across `.en`, `.zhHans`, `.zhHant`.

- [ ] **Step 2: Run `JustHighlightsUITests` to verify failures**

Run: `swift test --filter JustHighlightsUITests`
Expected: FAIL (compile errors on old `switch filter` enum patterns in `JustHighlightsUI` + new test assertions).

- [ ] **Step 3: Implement `LibraryViewModel`, `SidebarSelectionResolver`, `SidebarView`, and minimal `MainWindowView` compile bridge**

1. `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`:
   - Update `items(for:)` to map `isAll` → `[.all]`, otherwise union active `.unannotated`, `.source(id)`, and `.tag(id)`.
   - Remove `resolve(previous:next:)`, `partition(_:)`, `filter(forNonSource:)`, and `deterministicNonSourceFilter(from:)`.
   - Keep `contextMenuSourceIDs(for:)` and `defaultMergeTargetID(for:)` unchanged.
2. `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
   - Update `isSingleSourceFilter` (`filter.sourceIDs.count == 1`), `activeSourceSummary`, and add `selectedTagSummaries: [TagSummary]`.
   - Update `canGoToSource(sourceID:)` to check `filter == .source(sourceID)`.
   - Rewrite `headerTitle(language:)` to join non-empty `[annotation, source, tags]` parts with `" · "` per Spec Section 5.3.
   - Update `reload()` filter pruning to intersect `sourceIDs` with `existingSourceIDs` and `tagIDs` with `existingTagIDs`, preserving `annotationScope`.
   - Update `mergeSources(from:into:)` and `deleteSources(ids:)` to update only `sourceIDs` via `filter.settingSources(...)`.
3. `Sources/JustHighlightsUI/Views/SidebarView.swift`:
   - Rewrite `SidebarSourceClickResolver.nextFilter(...)` to transform `current.sourceIDs` directly via `current.settingSources(...)` (preserving `annotationScope` & `tagIDs`), including plain re-click on sole selected source → `current.clearingSources()` with `anchorSourceID: nil`.
   - Update `librarySection`: `All Highlights` `isSelected: vm.filter.isAll`; `Unannotated` `isSelected: vm.filter.annotationScope == .unannotated`, tap calls `vm.filter = vm.filter.togglingUnannotated()` (without clearing `anchorSourceID`).
   - Update `tagsSection`: `SageTagChip` `isSelected: vm.filter.tagIDs.contains(summary.id)`, tap calls `vm.filter = vm.filter.togglingTag(summary.id)` (without clearing `anchorSourceID`).
4. `Sources/JustHighlightsUI/Views/MainWindowView.swift` (minimal compile bridge only):
   - Replace the 3 `if case .tag` pattern matches with `filter.tagIDs` checks, and replace `SidebarSelectionResolver.resolve` calls inside `resolveSourcePopoverTap` / `resolveTagPopoverTap` with `HighlightFilter` struct accessors (keeping `resolveTagPopoverTap`'s existing `-> HighlightFilter` return signature in Task 3 so `MainWindowLayoutAlignmentTests` stays green; Task 4 upgrades `resolveTagPopoverTap` to return `(nextFilter: HighlightFilter, shouldDismissPopover: Bool)` alongside the full popover & expanded chips bar work).

- [ ] **Step 4: Run full `swift test` to verify everything compiles and passes**

Run: `swift test`
Expected: PASS across all test targets (`CoreModelTests`, `StorageTests`, `CaptureEngineTests`, `CaptureCoordinatorTests`, `AppLocalizationTests`, `JustHighlightsUITests`).

- [ ] **Step 5: Commit**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift \
  Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift \
  Sources/JustHighlightsUI/Views/SidebarView.swift \
  Sources/JustHighlightsUI/Views/MainWindowView.swift \
  Tests/JustHighlightsUITests/SidebarRedesignTests.swift \
  Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift \
  Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift \
  Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift
git commit -m "feat(ui): support orthogonal filter state and sidebar interactions"
```

---

### Task 4: Build Expanded Dismissible Filter Chips Bar, Multi-Tag Collapsed Popovers, and 3-State Empty Views

**Files:**
- Modify: `Sources/JustHighlightsUI/Theme/SageArchiveComponents.swift` *(add `SageActiveFilterChip`)*
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:235-310,351-496,580-764`
- Modify: `Sources/JustHighlightsUI/Views/HighlightListView.swift:224-298`
- Modify: `Sources/JustHighlightsUI/Views/BoardGridView.swift:165-217`
- Test: `Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift`
- Test: `Tests/JustHighlightsUITests/BoardAndQuickEditViewTests.swift`

**Interfaces:**
- Consumes: `HighlightFilter` orthogonal transforms (Task 2), `LibraryViewModel.selectedTagSummaries` & `headerTitle` (Task 3), all 6 new `L10n` helpers (Task 1).
- Produces:
  - `public struct SageActiveFilterChip: View` (`title: String`, `systemImage: String?`, `style: Style` (`.standard` / `.tag`), `maxTitleWidth: CGFloat?`, `removeAccessibilityLabel: String`, `onRemove: () -> Void`)
  - `internal struct ExpandedActiveFilterChipItem: Identifiable, Equatable` & `MainWindowContentView.expandedActiveFilterChips(for:language:) -> [ExpandedActiveFilterChipItem]`
  - `MainWindowContentView.resolveSourcePopoverTap(currentFilter:tappedSourceID:isCommandPressed:) -> (nextFilter: HighlightFilter, shouldDismissPopover: Bool)` (orthogonal, preserves `annotationScope` & `tagIDs`)
  - `MainWindowContentView.resolveTagPopoverTap(currentFilter:tappedTagID:) -> (nextFilter: HighlightFilter, shouldDismissPopover: Bool)` (`nil` → `(currentFilter.clearingTags(), true)`; `id` → `(currentFilter.togglingTag(id), false)`)
  - `MainWindowContentView.collapsedTagsChipTitle(for:language:) -> String` (`Tags` / `#tag` / `#first +N` / `selectedTagsHeader`)
  - `internal enum LibraryEmptyStateKind: Equatable` (`.emptyLibrary` / `.emptyFiltered` / `.emptySearch(hasActiveFilters: Bool)`) shared by `HighlightListView` and `BoardGridView`.

- [ ] **Step 1: Write failing tests for expanded filter chips, collapsed popovers, multi-tag titles, and 3-state empty views**

1. `Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift`:
   - Update collapsed popover test (`collapsedTopbarPopovers...`) to assert:
     - `resolveSourcePopoverTap` preserves active `.unannotated` and `tagIDs` across plain select, `Cmd`-click multi-select, `Cmd`-click toggle off, and plain re-click clear;
     - `resolveTagPopoverTap(currentFilter: HighlightFilter(annotationScope: .unannotated, sourceIDs: [sA]), tappedTagID: tag1)` returns `(HighlightFilter(annotationScope: .unannotated, sourceIDs: [sA], tagIDs: [tag1]), shouldDismissPopover: false)`;
     - Tapping `tag2` adds `tag2` (`shouldDismissPopover == false`); `collapsedTagsChipTitle` returns `"#workflow +1"` (and fallback `selectedTagsHeader(2)` when IDs aren't in `vm.tags`);
     - Tapping `tag1` again removes only `tag1` (`shouldDismissPopover == false`);
     - Tapping `nil` (`All Tags`) clears only `tagIDs` (`shouldDismissPopover == true`), preserving `.unannotated` and `[sA]`.
   - Add test for `MainWindowContentView.expandedActiveFilterChips(for:language:)`:
     - `.all` → empty chips (renders standard `activeFilterStatusPill`)
     - Single source + single tag → 2 chips (`source` + `tag`), removing either clears only its dimension
     - Unannotated + 2 sources + 2 tags → 4 chips in order `[unannotated, aggregated sources ("2 Selected Sources"), #tag1, #tag2]`; shows `Clear` button (`chips.count >= 2`); removing `#tag1` leaves `[unannotated, sources, #tag2]`; removing sources chip clears only `sourceIDs` so re-selecting another source preserves `unannotated` + tags.
   - Add rendered-view test for `HighlightListView` empty states (**Review Focus #5**):
     - Truly empty library (`filter == .all`, `searchQuery == ""`) → renders `L10n.HighlightList.emptyTitle`
     - Active orthogonal filter with 0 results (`searchQuery == ""`) → renders `L10n.HighlightList.emptyFilteredTitle` and `L10n.HighlightList.clearFiltersButton` (NOT `emptyTitle`)
     - Active search + active filter with 0 results → renders `emptySearchTitle`, `clearSearchButton`, AND `clearFiltersButton`.
2. `Tests/JustHighlightsUITests/BoardAndQuickEditViewTests.swift`:
   - Extend `boardGridViewRendersLocalizedEmptyStatesAcrossLanguages` to assert the 3rd state (`emptyFiltered`: active filter with 0 results, no search query) renders `L10n.HighlightList.emptyFilteredTitle`, `L10n.HighlightList.emptyFilteredDescription`, `L10n.HighlightList.clearFiltersButton`, and `L10n.Board.returnToListButton` across `.en`, `.zhHans`, `.zhHant` *(Review Focus #5)*.

- [ ] **Step 2: Run targeted UI tests to verify failures**

Run: `swift test --filter "MainWindowLayoutAlignmentTests|BoardAndQuickEditViewTests"`
Expected: FAIL to compile (`expandedActiveFilterChips`, tuple return of `resolveTagPopoverTap`, `LibraryEmptyStateKind`).

- [ ] **Step 3: Implement `SageActiveFilterChip`, `MainWindowView` expanded/collapsed bars, and 3-state empty views**

1. `Sources/JustHighlightsUI/Theme/SageArchiveComponents.swift`:
   - Add `SageActiveFilterChip` supporting `.standard` (`surfaceContainerLowest` + `outlineVariant` border + `primary` icon) and `.tag` (`surfaceVariant` + `primary.opacity(0.28)` border + `primary` text & `×`), optional `maxTitleWidth`, hover transition (`SageMotion.stateChange`), and `accessibilityLabel(Text(verbatim: removeAccessibilityLabel))` on the `×` button.
2. `Sources/JustHighlightsUI/Views/MainWindowView.swift`:
   - Add `ExpandedActiveFilterChipItem` and static `expandedActiveFilterChips(for:language:)`.
   - In `unifiedTopCommandBar`: when `!vm.isSidebarCollapsed`, show `activeFilterStatusPill` if `vm.filter.isAll`, else show `activeFilterChipsBar` (horizontal `ScrollView` of `SageActiveFilterChip`s + `Text("\(vm.highlights.count)")` + `Clear` button when `chips.count >= 2`).
   - Update `collapsedFilterBar`: `All Highlights` `isSelected: vm.filter.isAll`; `Unannotated` `isSelected: vm.filter.annotationScope == .unannotated`, tap calls `vm.filter = vm.filter.togglingUnannotated()`; `Sources` `isSelected: !vm.filter.sourceIDs.isEmpty`; `Tags` `isSelected: !vm.filter.tagIDs.isEmpty`.
   - Update `collapsedSourcesChipTitle` (add `sourceHeaderFallback` when 1 source ID is missing from `vm.sources`) and `collapsedTagsChipTitle` (`Tags` / `#name` / `#first +N` / `selectedTagsHeader`).
   - Update `CollapsedSourcesPopoverView` "All Sources" row to call `vm.filter = vm.filter.clearingSources()`.
   - Update `resolveSourcePopoverTap` and `resolveTagPopoverTap` per Spec Section 4.3, and update `CollapsedTagsPopoverView` to use `vm.filter.tagIDs.contains(summary.id)` and respect `result.shouldDismissPopover`.
3. `Sources/JustHighlightsUI/Views/HighlightListView.swift` & `Sources/JustHighlightsUI/Views/BoardGridView.swift`:
   - Introduce shared `internal enum LibraryEmptyStateKind` resolver (`resolve(searchQuery:filter:)`):
     - Non-empty trimmed `searchQuery` → `.emptySearch(hasActiveFilters: filter.hasActiveFilters)`
     - Empty `searchQuery` && `filter.hasActiveFilters` → `.emptyFiltered`
     - Otherwise → `.emptyLibrary`
   - Render all 3 states in both `HighlightListView.emptyStateView` and `BoardGridView.emptyStateView` per Spec Section 5.4 (ensuring `Clear Search` clears only `vm.searchQuery` and `Clear Filters` resets only `vm.filter = .all`).

- [ ] **Step 4: Run full test suite and macOS app bundle build**

Run: `swift test && ./scripts/bundle-app.sh`
Expected: All unit & UI tests PASS, and `build/JustHighlights.app` bundles cleanly with exit code 0.

- [ ] **Step 5: Commit**

```bash
git add Sources/JustHighlightsUI/Theme/SageArchiveComponents.swift \
  Sources/JustHighlightsUI/Views/MainWindowView.swift \
  Sources/JustHighlightsUI/Views/HighlightListView.swift \
  Sources/JustHighlightsUI/Views/BoardGridView.swift \
  Tests/JustHighlightsUITests/MainWindowLayoutAlignmentTests.swift \
  Tests/JustHighlightsUITests/BoardAndQuickEditViewTests.swift
git commit -m "feat(ui): add dismissible active filter chips, multi-tag popovers, and filtered empty states"
```
