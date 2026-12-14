# Sidebar Multi-Select Sources Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 2 → Task 3, isolated worktree `.worktrees/feat-sidebar-multi-select-sources` on branch `feat/sidebar-multi-select-sources`, dual independent subagents per Task using `Model: inherit`, pause after each Task for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Enable native multi-selection (`⌘` / `⇧`) of `SOURCES` in the left sidebar (`SidebarView`) so users can jointly browse/search/organize highlights across multiple sources in the middle pane and batch-delete, batch-merge (picking one kept target among the selected sources), or batch-export selected sources as separate `.md` files.

**Architecture:** `HighlightFilter` adds `.sources(Set<UUID>)` with a canonical `forSources(_:)` factory while keeping `.source(UUID)` intact for backward compatibility; `SQLiteHighlightRepository` and `ExportService` add single-transaction batch source mutations and subset folder export. `SidebarSelectionResolver` encapsulates pure, deterministic normalization so only `SOURCES` allows multi-selection while `全部高亮`, `无批注`, and `TAGS` remain mutually exclusive single selections. `LibraryViewModel`, `SidebarView`, and `MainWindowView` wire multi-source state, `.contextMenu(forSelectionType:)`, `MergeMultipleSourcesSheet`, snapshot-protected delete confirmation, and `Export MD` toolbar routing on top of the existing v1.6.0 clickable export toast pipeline.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSOpenPanel`, `NSSavePanel`), GRDB (SQLite + FTS5), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-14-sidebar-multi-select-sources-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Backward compatibility:** Preserve `HighlightFilter.source(UUID)`, `HighlightRepository.mergeSources(from: UUID, into: UUID)`, `HighlightRepository.deleteSource(id: UUID)`, `ExportService.exportAllSources(from:to:exportedAt:)`, and single-source context menu / alert copy unchanged.
- **Exact UI copy & visual rules:**
  - Multi-source header title: `"已选 \(count) 个来源"`
  - Multi-source context menu items: `"合并所选来源…"`, `"导出所选来源为 Markdown"`, `"删除所选来源"` (destructive)
  - Batch merge sheet title: `"合并所选来源"`; subtitle when target selected: `"选择要保留的目标来源，其余 \(movingSources.count) 个来源中的 \(movingHighlightCount) 条高亮将迁移至目标来源并删除原来源。"` (fallback when nil: `"请选择要保留的目标来源，其余来源中的高亮将迁移至目标来源并删除原来源。"`); matches `MergeSourceSheet` sizing (`width: 440`, bordered list `height: 200`).
  - Batch delete alert title: `"删除所选来源"`; message: `"确定要删除所选的 \(sources.count) 个来源及其包含的 \(totalHighlights) 条高亮吗？此操作无法撤销。"`
  - Single delete alert title: `"删除来源"`; message: `"确定要删除「\(summary.source.title)」及其包含的 \(summary.highlightCount) 条高亮吗？此操作无法撤销。"`
  - Multi-source export folder picker: title `"导出所选来源为 Markdown"`, message `"请选择用于保存 \(sources.count) 个 Markdown 文件的文件夹"`, prompt `"导出到此处"`.
  - Toolbar `Export MD` tooltip: single source `"导出当前来源为 Markdown"`, multiple sources `"导出所选来源为 Markdown"`, other views `"导出全部来源为 Markdown"`.
  - Batch export toast notifications reuse v1.6.0 clickable `LibraryBannerNotice` (`"当前没有可导出的来源"` error on 0; `"已导出 1 个 Markdown 文件"` / `"点击打开文件"` / `.file` / 3.5s on 1; `"已导出 \(count) 个 Markdown 文件"` / `"点击打开文件夹"` / `.directory` / 3.5s on ≥2).
- **Non-goals (do not add):** No `TAGS` multi-select, no cross-section intersection filters, no `⌘Z` undo for source deletion/merge, no single-file combined Markdown export, no keyboard Delete/Backspace shortcut in sidebar.

## Review Focus

1. **Atomic rollback on partial missing source during multi-source merge:** Passing `{existingA, missingB}` into `mergeSources(from:into:target)` must throw `StorageError.sourceNotFound(missingB)` and leave `existingA` and its highlights completely untouched (no partial migration). → Pinned in **Task 1** (`batchMergeSourcesMovesHighlightsUpdatesFTSAndValidatesInputs`).
2. **Cross-section `⌘`/`⇧` sidebar selection convergence & non-source stability:** Selecting from `.all` into `SOURCES` via `⌘`/`⇧` must strip `.all`/`unannotated` and keep only the selected sources; `⌘`-clicking a non-source item while multiple sources are selected must switch cleanly to that non-source item; `⇧`-selecting across non-source rows must not randomly jump to an arbitrary tag. → Pinned in **Task 2** (`sidebarSelectionResolverNormalizesSingleMultiAndCrossSectionSelections`).
3. **Default merge target tie-breaking order:** `defaultMergeTargetID(for:)` must pick the source with the highest `highlightCount`, and on equal counts must pick the **earlier** item in sidebar order (most recently updated), NOT the last item as Swift's `Array.max(by:)` would. → Pinned in **Task 2** (`defaultMergeTargetPrefersHighestCountAndEarlierOrderOnTie`).
4. **External deletion pruning & post-merge/post-delete filter convergence:** When viewing `.sources({A, B, C})`, externally deleting B must shrink `filter` to `.sources({A, C})`, deleting C must collapse it to `.source(A)`, deleting A must fall back to `.all`; merging `{A, B, C}` into `A` must converge `filter` to `.source(A)` and clear `sourceFileStatuses` only for `{B, C}`. → Pinned in **Task 2** (`multiSourceReloadPrunesDeletedSourcesAndBatchActionsConvergeFilter`).
5. **Context menu & toolbar export routing under multi-select:** Right-clicking a non-source item must yield no source context menu; right-clicking an unselected single source while `{A, B}` is active must route to that single source only; toolbar `Export MD` must route single-source → `.single`, multi-source → `.multiple`, and all other filters → `.all` with matching tooltips. → Pinned in **Task 2** (`contextMenuSourceIDsFiltersNonSourceItems`) and **Task 3** (`mainWindowExportModeAndHelpTextMatchActiveFilter`).

---

## File Structure

```text
Sources/
├── Storage/
│   ├── HighlightRepository.swift                  # Modify: add HighlightFilter.sources(Set<UUID>), forSources(_:), selectedSourceIDs; add batch mergeSources/deleteSources protocol requirements
│   ├── SQLiteHighlightRepository.swift            # Modify: support .sources query in fetchHighlights; implement transactional batch mergeSources(from:into:) and deleteSources(ids:); delegate single-source methods
│   └── ExportService.swift                        # Modify: add exportSources(_:from:to:exportedAt:) sharing exportSummaries helper with exportAllSources
└── JustHighlightsUI/
    ├── ViewModels/
    │   ├── SidebarSelectionResolver.swift         # Create: SidebarSelectionItem & pure SidebarSelectionResolver helpers (items, resolve, contextMenuSourceIDs, defaultMergeTargetID)
    │   └── LibraryViewModel.swift                 # Modify: selectedSourceSummaries, multi-source currentHeaderTitle & reload pruning, batch mergeSources/deleteSources/exportSources, LibraryExportPanels.exportSources
    └── Views/
        ├── SidebarView.swift                      # Modify: multi-selection List binding, SidebarSelectionItem tags, list-level contextMenu(forSelectionType:), MergeMultipleSourcesSheet, unified snapshot delete alert
        └── MainWindowView.swift                   # Modify: Export MD toolbar routing & tooltip for single / multiple / all sources via testable helper
Tests/
├── CaptureCoordinatorTests/
│   └── CaptureCoordinatorTests.swift              # Modify: forward batch mergeSources/deleteSources on FailingSaveRepository
├── StorageTests/
│   ├── StorageCRUDTests.swift                     # Modify: tests for .sources fetch, batch deleteSources (including >500 chunking), batch mergeSources (including FTS5 & rollback)
│   └── StorageMergeAndExportTests.swift           # Modify: tests for ExportService.exportSources subset export, deduplication, empty set
└── JustHighlightsUITests/
    ├── LibraryViewModelAndBoardTests.swift        # Modify: forward batch mergeSources/deleteSources on FailingDeleteRepository & FailingFetchHighlightRepository
    └── SidebarMultiSelectTests.swift              # Create: tests for SidebarSelectionResolver, LibraryViewModel multi-source state/actions/export notices, and MainWindowView export routing
```

---

### Task 1: Storage & Export layer multi-source support

**Files:**
- Modify: `Sources/Storage/HighlightRepository.swift:28-33,87-88`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift:75-91,626-663`
- Modify: `Sources/Storage/ExportService.swift:31-67`
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:142-156` (minimal `.sources` case in `currentHeaderTitle` so the workspace compiles cleanly before Task 2)
- Modify: `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift` (`FailingSaveRepository`)
- Modify: `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift` (`FailingDeleteRepository`, `FailingFetchHighlightRepository`)
- Test: `Tests/StorageTests/StorageCRUDTests.swift`
- Test: `Tests/StorageTests/StorageMergeAndExportTests.swift`

**Interfaces:**
- Produces:
  - `HighlightFilter.sources(Set<UUID>)`
  - `HighlightFilter.forSources(_ ids: Set<UUID>) -> HighlightFilter` (`public static`)
  - `HighlightFilter.selectedSourceIDs: Set<UUID>` (`public var`)
  - `HighlightRepository.mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws`
  - `HighlightRepository.deleteSources(ids: Set<UUID>) throws`
  - `ExportService.exportSources(_ sourceIDs: Set<UUID>, from repo: any HighlightRepository, to directoryURL: URL, exportedAt: Date = Date()) throws -> [URL]` (`public static`)

- [ ] **Step 1: Write failing storage & export unit tests**

In `Tests/StorageTests/StorageCRUDTests.swift`, add tests:
1. `fetchHighlightsSupportsMultiSourceFilterAndEmptySources`:
   - Save highlights across 3 sources `A`, `B`, `C` with distinct quotes and timestamps.
   - Assert `HighlightFilter.forSources([]) == .all`, `HighlightFilter.forSources([aID]) == .source(aID)`, `HighlightFilter.forSources([aID, bID]) == .sources([aID, bID])`, and `selectedSourceIDs` matches for all cases.
   - Assert `repo.fetchHighlights(filter: .sources([aID, bID]), searchQuery: "")` returns only A and B highlights ordered by `created_at DESC, id DESC`.
   - Assert `repo.fetchHighlights(filter: .sources([aID, bID]), searchQuery: "<keyword in A and C>")` returns only the matching highlight from A (excluding C).
   - Assert `repo.fetchHighlights(filter: .sources([]), searchQuery: "")` returns `[]`.
2. `batchDeleteSourcesTransactionsFTSAndOrphanTags`:
   - Save highlights across `A` (tags `["onlyA", "shared"]`), `B` (tags `["onlyB"]`), `C` (tags `["shared"]`).
   - Call `try repo.deleteSources(ids: [aID, bID, UUID()])` (includes nonexistent ID).
   - Assert `sources` contains only `C`, `highlights` contains only `C`'s highlights, `tags` contains only `"shared"` (`"onlyA"` and `"onlyB"` pruned), FTS search for A/B quote returns `[]`, FTS search for C quote still matches, and `try repo.deleteSources(ids: [])` succeeds as no-op.
3. `batchDeleteSourcesChunksOver500IDs`:
   - Insert 505 distinct sources (each with 1 highlight) and call `try repo.deleteSources(ids: Set(first503IDs))`.
   - Assert exactly 2 sources and 2 highlights remain and FTS search still finds the remaining 2 while excluding deleted ones.
4. `batchMergeSourcesMovesHighlightsUpdatesFTSAndValidatesInputs`:
   - Save highlights across `A` ("Alpha Source", quote "alphaQuote"), `B` ("Beta Source", quote "betaQuote"), `C` ("Gamma Source", quote "gammaQuote").
   - Verify atomic rollback: calling `try repo.mergeSources(from: [aID, missingID], into: cID)` throws `StorageError.sourceNotFound(missingID)`, and afterwards `A` still exists with its highlight unchanged.
   - Verify missing target throws `StorageError.sourceNotFound(missingID)` even when `from` equals `[missingID]`.
   - Verify self-only merge `try repo.mergeSources(from: [cID], into: cID)` is a no-op.
   - Call `try repo.mergeSources(from: [aID, bID, cID], into: cID)` (includes target in `from`).
   - Assert `sources` contains only `C` with `highlightCount == 3`, all 3 highlights belong to `C`, and FTS search for `"Gamma Source"` returns all 3 highlights while `"Alpha Source"` / `"Beta Source"` return `[]`.

In `Tests/StorageTests/StorageMergeAndExportTests.swift`, add test:
5. `exportSourcesWritesOnlySelectedSubsetWithSafeDeduplicatedFileNames`:
   - Save 3 sources: two sharing identical title `"Same Title"` (`A`, `B`) and one `"Excluded Title"` (`C`).
   - Call `ExportService.exportSources([], from: repo, to: emptyDir)` → returns `[]` and does not create `emptyDir`.
   - Call `ExportService.exportSources([aID, bID, UUID()], from: repo, to: outDir)` → returns 2 distinct `.md` URLs inside `outDir` (deduplicated filenames), neither file contains `"Excluded Title"` content, and both A and B quotes appear across the 2 files.

- [ ] **Step 2: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter "StorageCRUDTests|StorageMergeAndExportTests"
```
Expected: Compile FAIL because `.sources`, `forSources`, `deleteSources(ids:)`, `mergeSources(from: Set<UUID>, into:)`, and `ExportService.exportSources` do not exist yet.

- [ ] **Step 3: Implement `HighlightFilter`, `HighlightRepository`, `SQLiteHighlightRepository`, `ExportService`, and test double forwards**

1. `Sources/Storage/HighlightRepository.swift`:
   - Add `case sources(Set<UUID>)`, `public static func forSources(_ ids: Set<UUID>) -> HighlightFilter`, and `public var selectedSourceIDs: Set<UUID>` on `HighlightFilter`.
   - Add `func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws` and `func deleteSources(ids: Set<UUID>) throws` to `HighlightRepository`.
2. `Sources/Storage/SQLiteHighlightRepository.swift`:
   - In `fetchHighlights(filter:searchQuery:)`, add `case .sources(let sourceIDs):` returning `[]` when empty, using `h.source_id = ?` for 1 ID, or `h.source_id IN (?, ...)` over `sourceIDs.map(\.uuidString).sorted()` for >1 IDs.
   - Implement `public func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws` in a single `dbWriter.write` transaction: validate `targetSource` exists first, compute `movingIDs = sourceIDs.subtracting([targetSourceID])`, return early if empty, validate every ID in `movingIDs` (sorted by `uuidString`) exists before modifying anything, update `highlights.source_id` and delete `sources` in 500-item chunks, update `targetSource.updated_at`, and call `refreshFTSForSource` once. Delegate `mergeSources(from sourceID: UUID, into targetSourceID: UUID)` to `try mergeSources(from: [sourceID], into: targetSourceID)`.
   - Implement `public func deleteSources(ids: Set<UUID>) throws`: return early if empty; in a single `dbWriter.write` transaction, chunk sorted `uuidString`s by 500, execute `DELETE FROM highlights_fts WHERE highlight_id IN (SELECT id FROM highlights WHERE source_id IN (...))` and `DELETE FROM sources WHERE id IN (...)`, then call `cleanupOrphanTags(db)` once. Delegate `deleteSource(id: UUID)` to `try deleteSources(ids: [id])`.
3. `Sources/Storage/ExportService.swift`:
   - Extract `private static func exportSummaries(_ summaries: [SourceSummary], from repo: any HighlightRepository, to directoryURL: URL, exportedAt: Date) throws -> [URL]`.
   - Implement `public static func exportSources(_ sourceIDs: Set<UUID>, from repo: any HighlightRepository, to directoryURL: URL, exportedAt: Date = Date()) throws -> [URL]`: return `[]` if `sourceIDs.isEmpty`; filter `try repo.fetchSourceSummaries()` by `sourceIDs.contains($0.id)`; return `[]` if filtered is empty; otherwise create `directoryURL` and delegate to `exportSummaries`.
   - Keep `exportAllSources` creating `directoryURL` first (preserving existing empty-export behavior) and delegating to `exportSummaries`.
4. `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
   - Add `case .sources(let sourceIDs): return "已选 \(sourceIDs.count) 个来源"` to `currentHeaderTitle` so the module compiles cleanly (refined with `selectedSourceSummaries` in Task 2).
5. Forward `mergeSources(from: Set<UUID>, into:)` and `deleteSources(ids:)` in `FailingSaveRepository` (`Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`), `FailingDeleteRepository`, and `FailingFetchHighlightRepository` (`Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`).

- [ ] **Step 4: Run full test suite to verify PASS & 0 warnings (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All tests PASS with 0 compiler warnings in project targets.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/Storage/HighlightRepository.swift Sources/Storage/SQLiteHighlightRepository.swift Sources/Storage/ExportService.swift Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift Tests/StorageTests/StorageCRUDTests.swift Tests/StorageTests/StorageMergeAndExportTests.swift
git commit -m "feat(storage): support multi-source filter, batch source mutations, and subset export"
```

---

### Task 2: `SidebarSelectionResolver` & `LibraryViewModel` multi-source state and batch actions

**Files:**
- Create: `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:128-157,232-240,577-660,816-847`
- Create: `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`

**Interfaces:**
- Consumes (from Task 1):
  - `HighlightFilter.sources(Set<UUID>)`, `HighlightFilter.forSources(_:)`, `HighlightFilter.selectedSourceIDs`
  - `HighlightRepository.mergeSources(from: Set<UUID>, into: UUID)`
  - `HighlightRepository.deleteSources(ids: Set<UUID>)`
  - `ExportService.exportSources(_:from:to:exportedAt:)`
- Produces:
  - `public enum SidebarSelectionItem: Hashable, Sendable` (`.all`, `.unannotated`, `.source(UUID)`, `.tag(UUID)`, `public var sourceID: UUID?`)
  - `public enum SidebarSelectionResolver`:
    - `public static func items(for filter: HighlightFilter) -> Set<SidebarSelectionItem>`
    - `public static func resolve(previous: Set<SidebarSelectionItem>, next: Set<SidebarSelectionItem>) -> HighlightFilter`
    - `public static func contextMenuSourceIDs(for items: Set<SidebarSelectionItem>) -> Set<UUID>`
    - `public static func defaultMergeTargetID(for sources: [SourceSummary]) -> UUID?`
  - `LibraryViewModel.selectedSourceSummaries: [SourceSummary]` (`public var`)
  - `LibraryViewModel.mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID)` (`public func`)
  - `LibraryViewModel.deleteSources(ids: Set<UUID>)` (`public func`)
  - `LibraryViewModel.exportSources(_ sourceIDs: Set<UUID>, to directoryURL: URL)` (`public func`)
  - `LibraryExportPanels.exportSources(_ sources: [SourceSummary], using vm: LibraryViewModel)` (`static func`)

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`**

Create `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift` with `@Suite("Sidebar Multi-Select Sources") @MainActor`:
1. `sidebarSelectionResolverMapsFilterToItemsAndHandlesEmptySources`:
   - Verify `items(for:)` for `.all`, `.unannotated`, `.source(a)`, `.sources([a, b])`, `.sources([])` (maps to `[.all]`), `.tag(t)`.
2. `sidebarSelectionResolverNormalizesSingleMultiAndCrossSectionSelections`:
   - Empty `next` (`[]`) → `.all`.
   - Single source `[.source(a)]` → `.source(a)`.
   - Multi-source `previous: [.source(a)]`, `next: [.source(a), .source(b)]` → `.sources([a, b])`.
   - Deselecting one of two `previous: [.source(a), .source(b)]`, `next: [.source(b)]` → `.source(b)`.
   - From `.all` Cmd-clicking source A (`previous: [.all]`, `next: [.all, .source(a)]`) → `.source(a)`.
   - From `.all` Shift-clicking through `unannotated` to sources A, B (`previous: [.all]`, `next: [.all, .unannotated, .source(a), .source(b)]`) → `.sources([a, b])`.
   - From multiple sources Cmd-clicking `unannotated` (`previous: [.source(a), .source(b)]`, `next: [.source(a), .source(b), .unannotated]`) → `.unannotated`.
   - From multiple sources Cmd-clicking `#tag` (`previous: [.source(a), .source(b)]`, `next: [.source(a), .source(b), .tag(t)]`) → `.tag(t)`.
   - From `.all` Shift-selecting multiple non-sources (`previous: [.all]`, `next: [.all, .unannotated, .tag(t1), .tag(t2)]`) → stays `.all` (no random tag jump).
   - From `.all` Cmd-clicking `#tag` (`previous: [.all]`, `next: [.all, .tag(t1)]`) → `.tag(t1)`.
3. `contextMenuSourceIDsFiltersNonSourceItems`:
   - `[]` → `[]`; `[.all]` → `[]`; `[.tag(t)]` → `[]`; `[.source(a), .unannotated]` → `[]`; `[.source(a)]` → `[a]`; `[.source(a), .source(b)]` → `[a, b]`.
4. `defaultMergeTargetPrefersHighestCountAndEarlierOrderOnTie`:
   - Empty `[]` → `nil`.
   - Distinct counts `[A(2), B(5), C(3)]` → `B.id`.
   - Tied highest counts `[A(4), B(4), C(1)]` → `A.id` (earlier in sidebar order, NOT `B.id`).
5. `multiSourceFilterStateHeaderAndSearchWorkTogether`:
   - Seed 3 sources `A`, `B`, `C` with distinct quotes.
   - Set `vm.filter = .sources([aID, bID])`, call `vm.reload()`.
   - Assert `vm.isSingleSourceFilter == false`, `vm.activeSourceSummary == nil`, `vm.selectedSourceSummaries.map(\.id)` preserves `vm.sources` ordering for `{aID, bID}`, `vm.currentHeaderTitle == "已选 2 个来源"`, `vm.highlights` contains only A & B highlights.
   - Set `vm.searchQuery` matching a term shared by A and C → `vm.reload()` returns only A's highlight.
6. `multiSourceReloadPrunesDeletedSourcesAndBatchActionsConvergeFilter`:
   - Seed 3 sources `A`, `B`, `C` with local file statuses populated.
   - Select `.sources([aID, bID, cID])`; externally delete `B` via `repo.deleteSource(id: bID)` → `vm.reload()` converges `vm.filter` to `.sources([aID, cID])`; externally delete `C` → `vm.reload()` converges to `.source(aID)`; externally delete `A` → `vm.reload()` converges to `.all`.
   - Re-seed `A`, `B`, `C`; set `vm.filter = .sources([aID, bID, cID])`, refresh/populate file status; call `vm.mergeSources(from: [aID, bID, cID], into: aID)`:
     - Assert `mutationCount == 1`, `vm.filter == .source(aID)`, `vm.sourceFileStatuses[bID] == nil`, `vm.sourceFileStatuses[cID] == nil`, and `vm.highlights.count == 3` all belonging to `A`.
   - Re-seed `D`, `E`, `F`; set `vm.filter = .sources([dID, eID])`; call `vm.deleteSources(ids: [dID, eID])`:
     - Assert `mutationCount` increments by 1, `vm.filter == .all`, `vm.sourceFileStatuses[dID] == nil`, `vm.sourceFileStatuses[eID] == nil`, only `F` remains; calling `vm.deleteSources(ids: [])` does not increment `mutationCount`.
   - Also verify partial deletion of active multi-source filter (`filter = .sources([x, y, z])`, delete `{x, y}`) converges `filter` to `.source(z)`.
7. `batchSourceMutationFailuresPreserveFilterAndSetErrorBanner`:
   - Inject a failing repository stub throwing on `mergeSources(from:into:)` and `deleteSources(ids:)`.
   - Assert `vm.mergeSources(from: [aID, bID], into: aID)` preserves `vm.filter`, does not invoke `onMutation`, and sets `bannerNotice` prefixed with `"合并来源失败："`.
   - Assert `vm.deleteSources(ids: [aID, bID])` preserves `vm.filter`, does not invoke `onMutation`, and sets `bannerNotice` prefixed with `"删除来源失败："`.
8. `exportSourcesProducesClickableExportNoticesMatchingV16Contract`:
   - Seed `A`, `B`, `C`.
   - Call `vm.exportSources([aID, bID], to: multiDir)` → assert `vm.pendingNotice?.message == "已导出 2 个 Markdown 文件"`, `subtitle == "点击打开文件夹"`, `isError == false`, `autoDismissDuration == ToastPanelController.exportNoticeAutoDismissDuration`, `openTarget == .directory(multiDir)`.
   - Call `vm.exportSources([aID], to: singleDir)` → assert `vm.pendingNotice?.message == "已导出 1 个 Markdown 文件"`, `subtitle == "点击打开文件"`, `openTarget == .file(exportedFileURL)` (exact file inside `singleDir`).
   - Call `vm.exportSources([], to: emptyDir)` → assert `vm.pendingNotice?.message == "当前没有可导出的来源"`, `subtitle == nil`, `isError == true`, `openTarget == nil`, `autoDismissDuration == nil`.

- [ ] **Step 2: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter "SidebarMultiSelectTests"
```
Expected: Compile FAIL because `SidebarSelectionItem`, `SidebarSelectionResolver`, `selectedSourceSummaries`, `deleteSources`, `mergeSources(from: Set<UUID>, into:)`, and `exportSources` do not exist yet.

- [ ] **Step 3: Implement `SidebarSelectionResolver.swift` and update `LibraryViewModel.swift`**

1. Create `Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift`:
   - Implement `SidebarSelectionItem` and `SidebarSelectionResolver` (`items(for:)`, `resolve(previous:next:)`, `contextMenuSourceIDs(for:)`, `defaultMergeTargetID(for:)`) following the exact deterministic rules in spec Section 4.2.
   - For non-source fallback ordering when resolving ambiguous non-source sets: `.all` > `.unannotated` > `.tag` with smallest `uuidString`.
2. Update `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
   - Add `public var selectedSourceSummaries: [SourceSummary]` (`sources.filter { filter.selectedSourceIDs.contains($0.id) }`).
   - Update `currentHeaderTitle` for `.sources(let sourceIDs)` to use `let count = selectedSourceSummaries.isEmpty ? sourceIDs.count : selectedSourceSummaries.count` → `"已选 \(count) 个来源"`.
   - Update `reload()` filter pruning to handle `case .sources(let sourceIDs):` converging via `HighlightFilter.forSources(sourceIDs.intersection(existingIDs))`.
   - Implement `public func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID)` and delegate `mergeSources(from sourceID: UUID, into targetSourceID: UUID)` to it.
   - Implement `public func deleteSources(ids: Set<UUID>)` and delegate `deleteSource(id: UUID)` to it.
   - Extract `private func applyBatchExportNotice(exportedURLs: [URL], directoryURL: URL)` shared by `exportAllSources(to:)` and new `public func exportSources(_ sourceIDs: Set<UUID>, to directoryURL: URL)`.
   - Add `LibraryExportPanels.exportSources(_ sources: [SourceSummary], using vm: LibraryViewModel)` with the exact panel title/message/prompt from Global Constraints.

- [ ] **Step 4: Run full test suite to verify PASS & 0 warnings (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All tests PASS with 0 compiler warnings in project targets.

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/JustHighlightsUI/ViewModels/SidebarSelectionResolver.swift Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift
git commit -m "feat(ui): add SidebarSelectionResolver and multi-source ViewModel operations"
```

---

### Task 3: `SidebarView` & `MainWindowView` multi-selection UI, batch actions, and toolbar routing

**Files:**
- Modify: `Sources/JustHighlightsUI/Views/SidebarView.swift`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:156-169`
- Modify: `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`

**Interfaces:**
- Consumes (from Task 2):
  - `SidebarSelectionItem`, `SidebarSelectionResolver` (`items(for:)`, `resolve(previous:next:)`, `contextMenuSourceIDs(for:)`, `defaultMergeTargetID(for:)`)
  - `LibraryViewModel.selectedSourceSummaries`, `mergeSources(from: Set<UUID>, into:)`, `deleteSources(ids:)`, `exportSources(_:to:)`
  - `LibraryExportPanels.exportSources(_:using:)`
- Produces:
  - `MainWindowContentView.ToolbarExportMode` (`internal enum`: `.single(SourceSummary)`, `.multiple([SourceSummary])`, `.all`)
  - `MainWindowContentView.toolbarExportMode(for vm: LibraryViewModel) -> ToolbarExportMode` (`internal static`)
  - `MainWindowContentView.toolbarExportHelpText(for mode: ToolbarExportMode) -> String` (`internal static`)
  - `SidebarView` multi-selection `List`, list-level `.contextMenu(forSelectionType: SidebarSelectionItem.self)`, `MergeMultipleSourcesSheet`, and snapshot-backed single/batch delete alert.

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`**

Append test `mainWindowExportModeAndHelpTextMatchActiveFilter` to `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`:
- Seed 2 sources `A`, `B` and load `vm`.
- When `vm.filter == .all` (and `.unannotated` / `.tag`): assert `MainWindowContentView.toolbarExportMode(for: vm) == .all` and `toolbarExportHelpText` equals `"导出全部来源为 Markdown"`.
- When `vm.filter == .source(aID)`: assert `toolbarExportMode(for: vm) == .single(summaryA)` and help text equals `"导出当前来源为 Markdown"`.
- When `vm.filter == .sources([aID, bID])`: assert `toolbarExportMode(for: vm) == .multiple(vm.selectedSourceSummaries)` (count 2) and help text equals `"导出所选来源为 Markdown"`.
- Also verify `SidebarView(vm: vm)` can be constructed cleanly under multi-source filter state without crashing.

- [ ] **Step 2: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter "mainWindowExportModeAndHelpTextMatchActiveFilter"
```
Expected: Compile FAIL because `ToolbarExportMode`, `toolbarExportMode(for:)`, and `toolbarExportHelpText(for:)` do not exist yet.

- [ ] **Step 3: Implement `SidebarView.swift` and `MainWindowView.swift` updates**

1. `Sources/JustHighlightsUI/Views/SidebarView.swift`:
   - Replace `selectionBinding` with `Binding<Set<SidebarSelectionItem>>` delegating `get`/`set` to `SidebarSelectionResolver.items(for:)` and `SidebarSelectionResolver.resolve(previous:next:)`.
   - Update all row `.tag(...)` modifiers to `SidebarSelectionItem.all`, `.unannotated`, `.source(summary.id)`, `.tag(summary.id)`.
   - Remove per-row `.contextMenu` on `SOURCES` rows; attach `.contextMenu(forSelectionType: SidebarSelectionItem.self) { items in ... }` to `List`:
     - Extract `sourceIDs = SidebarSelectionResolver.contextMenuSourceIDs(for: items)` and `summaries = vm.sources.filter { sourceIDs.contains($0.id) }`.
     - If `summaries.count == 1`, render existing `sourceContextMenu(for: summaries[0])`.
     - If `summaries.count > 1`, render `multiSourceContextMenu(for: summaries)` with `"合并所选来源…"`, `"导出所选来源为 Markdown"`, `Divider()`, and destructive `"删除所选来源"`.
     - If empty, render nothing (no menu on non-source rows or empty space).
   - Add `private struct BatchMergeContext: Identifiable { let id = UUID(); let sources: [SourceSummary] }`, `@State private var batchMergeContext: BatchMergeContext?`, `@State private var batchMergeTargetID: UUID?`, and `.sheet(item: $batchMergeContext)` presenting `MergeMultipleSourcesSheet`.
   - Replace `@State private var deletingSource: SourceSummary?` with `@State private var pendingDeleteSources: [SourceSummary] = []` and `@State private var isConfirmingDeleteSources: Bool = false`, mounting the unified delete alert with exact single/batch titles and messages from Global Constraints, invoking `vm.deleteSources(ids: Set(pendingDeleteSources.map(\.id)))`.
   - Implement `private struct MergeMultipleSourcesSheet: View` matching `MergeSourceSheet`'s layout (`width: 440`, bordered list `height: 200`, dynamic moving source/highlight count subtitle, Cancel/Merge buttons).
2. `Sources/JustHighlightsUI/Views/MainWindowView.swift`:
   - Add `internal enum ToolbarExportMode: Equatable` (`.single(SourceSummary)`, `.multiple([SourceSummary])`, `.all`), `internal static func toolbarExportMode(for vm: LibraryViewModel) -> ToolbarExportMode`, and `internal static func toolbarExportHelpText(for mode: ToolbarExportMode) -> String`.
   - Update the `Export MD` button in `headerBar` to switch on `Self.toolbarExportMode(for: vm)` and call `LibraryExportPanels.exportSource`, `LibraryExportPanels.exportSources`, or `LibraryExportPanels.exportAllSources`, using `Self.toolbarExportHelpText(for:)` for `.help(...)`.

- [ ] **Step 4: Run full test suite & app bundle build to verify PASS & 0 warnings (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
./scripts/bundle-app.sh
```
Expected: All tests PASS with 0 compiler warnings in project targets, and `./scripts/bundle-app.sh` builds `build/JustHighlights.app` cleanly.

- [ ] **Step 5: Commit Task 3**

```bash
git add Sources/JustHighlightsUI/Views/SidebarView.swift Sources/JustHighlightsUI/Views/MainWindowView.swift Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift
git commit -m "feat(ui): enable sidebar multi-select sources UI and batch actions"
```
