# Batch Delete Highlights & Context Menu Delete Confirmation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 2, isolated worktree `.worktrees/feat-batch-delete-highlights` on branch `feat/batch-delete-highlights`, dual independent subagents per Task using `Model: inherit`, pause after each Task for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add multi-select batch highlight deletion (`删除所选高亮`) with confirmation alerts to both the list right-click context menu and the multi-selection inspector, and add single-highlight confirmation alerts (`删除高亮`) to both the list and board right-click context menus.

**Architecture:** Add a transactional, 500-ID-chunked `deleteHighlights(ids: Set<UUID>) throws` method to `HighlightRepository` and `SQLiteHighlightRepository` (cleaning up `highlights`, `highlights_fts`, and orphan tags in one write transaction, with `deleteHighlight(id:)` delegating to it). Expose `LibraryViewModel.deleteHighlights(ids: Set<UUID>)` for single-reload / single-mutation batch deletion, and wire local snapshot-based SwiftUI confirmation alerts into `HighlightListView`, `BoardGridView`, and `HighlightInspectorView`.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), GRDB (SQLite + FTS5), SwiftUI + AppKit, Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-11-batch-delete-highlights-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy:**
  - Single-highlight menu button: `"删除高亮"` (role: `.destructive`)
  - Batch-highlight menu & inspector button: `"删除所选高亮"` (role: `.destructive`)
  - Single-highlight confirmation alert: title `"删除高亮"`, message `"确定要删除这条高亮吗？此操作无法撤销。"`, cancel `"取消"` (`.cancel`), confirm `"删除"` (`.destructive`)
  - Batch-highlight confirmation alert: title `"删除所选高亮"`, message `"确定要删除所选的 \(count) 条高亮吗？此操作无法撤销。"`, cancel `"取消"` (`.cancel`), confirm `"删除"` (`.destructive`)
  - Error banner prefix: `"删除高亮失败："`
- **Cross-source availability:** Batch deletion must work for any multi-selection (`count > 1`) across all views (single source, all highlights, unannotated, tags), regardless of whether selected highlights share the same source.
- **Preserved behaviors:** Deleting highlights must NOT delete empty sources (`deleteHighlightAndPruneEmptySource` stays exclusively for capture cancel). Merge + `⌘Z` undo, single inspector delete, and sidebar delete source remain unchanged.

## Review Focus

1. **Chunk boundary (> 500 IDs) in SQLite batch delete:** Selecting more than 500 highlights must delete all requested rows and their FTS5 rows cleanly in one transaction without hitting SQLite bind parameter limits. → Pinned in **Task 1** (`batchDeleteHighlightsChunksOver500IDs`).
2. **Orphan vs. shared tag cleanup and empty-source retention:** Batch deleting highlights must remove tags left with zero references, preserve tags still attached to surviving highlights, and retain sources whose highlight count drops to 0. → Pinned in **Task 1** (`batchDeleteHighlightsTransactionsFTSAndOrphanTags`).
3. **Empty set and unknown UUID idempotency:** Passing an empty `Set<UUID>` must be a no-op (no DB write, no `onMutation`), and passing a set containing nonexistent UUIDs alongside valid ones must delete the valid rows without throwing. → Pinned in **Task 1** (`batchDeleteHighlightsTransactionsFTSAndOrphanTags`) and **Task 2** (`batchDeleteHighlightsResetsRemovedTagFilterAndIgnoresEmptySet`).
4. **Tag filter auto-reset when all matching highlights are deleted:** Deleting all highlights under an active `.tag(tagID)` filter removes the orphan tag; `LibraryViewModel` must automatically fall back `filter` to `.all` instead of stranding the user on a dead tag filter. → Pinned in **Task 2** (`batchDeleteHighlightsResetsRemovedTagFilterAndIgnoresEmptySet`).
5. **Failure preserves selection and surfaces error banner:** If `repository.deleteHighlights(ids:)` throws, `LibraryViewModel` must set `bannerNotice` with `"删除高亮失败：..."`, must NOT invoke `onMutation`, and must leave `selectedHighlightIDs` intact. → Pinned in **Task 2** (`batchDeleteHighlightsSetsBannerNoticeOnFailure`).

---

## File Structure

```text
Sources/
├── Storage/
│   ├── HighlightRepository.swift                      # Modify: add deleteHighlights(ids: Set<UUID>) throws
│   └── SQLiteHighlightRepository.swift                # Modify: implement transactional chunked deleteHighlights(ids:); delegate deleteHighlight(id:)
└── JustHighlightsUI/
    ├── ViewModels/
    │   └── LibraryViewModel.swift                     # Modify: add deleteHighlights(ids: Set<UUID>); delegate deleteHighlight(id:)
    └── Views/
        ├── HighlightListView.swift                    # Modify: add batch delete context menu item; snapshot + unified confirmation alert for single & batch delete
        ├── BoardGridView.swift                        # Modify: add confirmation alert for card right-click single delete
        └── HighlightInspectorView.swift               # Modify: add destructive "删除所选高亮" button in multiSelectionInspector + outer-Group confirmation alert
Tests/
├── CaptureCoordinatorTests/
│   └── CaptureCoordinatorTests.swift                  # Modify: forward deleteHighlights(ids:) in FailingSaveRepository
├── StorageTests/
│   └── StorageCRUDTests.swift                         # Modify: add batch delete tests (cross-source/FTS/orphan tags/idempotency + >500 chunking)
└── JustHighlightsUITests/
    └── LibraryViewModelAndBoardTests.swift            # Modify: add ViewModel batch delete tests (state/mutation/selection, tag filter fallback/empty set, error banner)
```

---

### Task 1: Add transactional batch highlight deletion to `Storage`

**Files:**
- Modify: `Sources/Storage/HighlightRepository.swift:71-91`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift:214-224`
- Modify: `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift:150-157`
- Test: `Tests/StorageTests/StorageCRUDTests.swift:320-330`

**Interfaces:**
- Produces: `HighlightRepository.deleteHighlights(ids: Set<UUID>) throws` (implemented by `SQLiteHighlightRepository` and forwarded by `FailingSaveRepository`)

- [ ] **Step 1: Write failing storage tests in `Tests/StorageTests/StorageCRUDTests.swift`**

Append two tests to `StorageCRUDTests`:

```swift
    @Test("deleteHighlights removes same-source and cross-source highlights, syncs FTS5, cleans orphan tags, keeps sources, and is idempotent")
    func batchDeleteHighlightsTransactionsFTSAndOrphanTags() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let s1 = CapturedSource(
            kind: .web,
            title: "Source One",
            url: "https://one.example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://one.example.com"
        )
        let s2 = CapturedSource(
            kind: .pdf,
            title: "Source Two",
            url: nil,
            filePath: "/tmp/two.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/two.pdf"
        )

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "One alpha", source: s1, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "note 1",
            tagNames: ["orphan-a", "shared"]
        )
        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "One beta", source: s1, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: ["orphan-b"]
        )
        let h3 = try repo.saveCaptured(
            CapturedPayload(quote: "Two gamma", source: s2, capturedAt: Date(timeIntervalSince1970: 30)),
            note: "note 3",
            tagNames: ["orphan-c", "shared"]
        )
        let h4 = try repo.saveCaptured(
            CapturedPayload(quote: "Two delta", source: s2, capturedAt: Date(timeIntervalSince1970: 40)),
            note: "",
            tagNames: ["shared", "survivor"]
        )

        // Empty set is a safe no-op
        try repo.deleteHighlights(ids: [])
        #expect(try repo.fetchCounts().all == 4)

        // Delete h1, h2 (all of s1), h3 (part of s2), plus a nonexistent UUID
        try repo.deleteHighlights(ids: [h1.id, h2.id, h3.id, UUID()])

        #expect(try repo.fetchHighlight(id: h1.id) == nil)
        #expect(try repo.fetchHighlight(id: h2.id) == nil)
        #expect(try repo.fetchHighlight(id: h3.id) == nil)
        #expect(try repo.fetchHighlight(id: h4.id)?.id == h4.id)
        #expect(try repo.fetchCounts() == (all: 1, unannotated: 1))

        // Both sources stay present (s1 now has highlightCount == 0)
        let sourceSummaries = try repo.fetchSourceSummaries()
        #expect(sourceSummaries.count == 2)
        #expect(sourceSummaries.first(where: { $0.id == h1.source.id })?.highlightCount == 0)
        #expect(sourceSummaries.first(where: { $0.id == h4.source.id })?.highlightCount == 1)

        // Orphan tags removed; shared and survivor tags preserved
        let remainingTags = try repo.fetchTagSummaries()
        #expect(Set(remainingTags.map(\.tag.normalizedName)) == Set(["shared", "survivor"]))
        #expect(remainingTags.first(where: { $0.tag.normalizedName == "shared" })?.highlightCount == 1)

        // FTS5 rows cleared for deleted highlights and preserved for h4
        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == Set([h4.id.uuidString]))
    }

    @Test("deleteHighlights chunks batches larger than 500 IDs cleanly in one transaction")
    func batchDeleteHighlightsChunksOver500IDs() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let src = CapturedSource(
            kind: .app,
            title: "Bulk Source",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Bulk Source"
        )

        var savedIDs: [UUID] = []
        savedIDs.reserveCapacity(505)
        for index in 0..<505 {
            let saved = try repo.saveCaptured(
                CapturedPayload(
                    quote: "Quote \(index)",
                    source: src,
                    capturedAt: Date(timeIntervalSince1970: TimeInterval(index))
                ),
                note: "",
                tagNames: []
            )
            savedIDs.append(saved.id)
        }

        let idsToDelete = Set(savedIDs.prefix(503))
        let expectedRemaining = Set(savedIDs.suffix(2))

        try repo.deleteHighlights(ids: idsToDelete)

        let remaining = try repo.fetchHighlights(filter: .all, searchQuery: "")
        #expect(Set(remaining.map(\.id)) == expectedRemaining)

        let ftsIDs: Set<String> = try db.dbWriter.read { db in
            Set(try String.fetchAll(db, sql: "SELECT highlight_id FROM highlights_fts"))
        }
        #expect(ftsIDs == Set(expectedRemaining.map(\.uuidString)))
    }
```

- [ ] **Step 2: Run the new storage tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter batchDeleteHighlights`
Expected: FAIL to compile because `SQLiteHighlightRepository` has no member `deleteHighlights(ids:)`.

- [ ] **Step 3: Implement `deleteHighlights(ids: Set<UUID>) throws` in `Storage` and update `FailingSaveRepository`**

1. In `Sources/Storage/HighlightRepository.swift`:
   - Add `func deleteHighlights(ids: Set<UUID>) throws` right after `func deleteHighlight(id: UUID) throws`.
2. In `Sources/Storage/SQLiteHighlightRepository.swift`:
   - Delegate `public func deleteHighlight(id: UUID) throws` to `try deleteHighlights(ids: [id])`.
   - Implement `public func deleteHighlights(ids: Set<UUID>) throws`:
     - `guard !ids.isEmpty else { return }`
     - Convert `ids` to `let rawIDs = ids.map(\.uuidString)` and run a single `try dbWriter.write { db in ... }`.
     - Iterate `rawIDs` in chunks of `chunkSize = 500` (matching `fetchTagsByHighlightID`), executing:
       - `DELETE FROM highlights WHERE id IN (\(placeholders))`
       - `DELETE FROM highlights_fts WHERE highlight_id IN (\(placeholders))`
     - After the chunk loop, call `try cleanupOrphanTags(db)` once.
3. In `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`:
   - Add `func deleteHighlights(ids: Set<UUID>) throws { try inner.deleteHighlights(ids: ids) }` to `FailingSaveRepository` right after `deleteHighlight(id:)`.

- [ ] **Step 4: Run full test suite to verify Task 1 passes with 0 project warnings (GREEN)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete`
Expected: All tests PASS (including both new `StorageCRUDTests` tests) with 0 Swift compiler warnings in `Sources/` and `Tests/`.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/Storage/HighlightRepository.swift \
  Sources/Storage/SQLiteHighlightRepository.swift \
  Tests/StorageTests/StorageCRUDTests.swift \
  Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift
git commit -m "feat(storage): add transactional batch deleteHighlights(ids:)"
```

---

### Task 2: Add batch delete in `LibraryViewModel` and confirmation alerts across List, Board, and Inspector views

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:262-272`
- Modify: `Sources/JustHighlightsUI/Views/HighlightListView.swift:5-50`
- Modify: `Sources/JustHighlightsUI/Views/BoardGridView.swift:5-86`
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift:20-108`
- Test: `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift:495-504`

**Interfaces:**
- Consumes: `HighlightRepository.deleteHighlights(ids: Set<UUID>) throws` (from Task 1)
- Produces: `LibraryViewModel.deleteHighlights(ids: Set<UUID>)` (`@MainActor`, `public`)

- [ ] **Step 1: Write failing ViewModel tests in `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**

Add a private `FailingDeleteRepository` test double (wrapping an inner `HighlightRepository`, throwing a `LocalizedError` on `deleteHighlights(ids:)` and `deleteHighlight(id:)`) and three tests in `LibraryViewModelAndBoardTests`:

```swift
    @Test("deleteHighlights removes cross-source selection, refreshes state, and fires onMutation once")
    func batchDeleteHighlightsUpdatesStateSelectionAndMutationOnce() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .web, title: "Site A", url: "https://a.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://a.example.com")
        let s2 = CapturedSource(kind: .pdf, title: "Doc B.pdf", url: nil, filePath: "/b.pdf", appName: "Preview", appBundleID: "preview", canonicalKey: "file:/b.pdf")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "A1", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "n1", tagNames: ["alpha"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "A2", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["alpha"])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "B1", source: s2, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: ["beta"])
        let h4 = try repo.saveCaptured(CapturedPayload(quote: "B2", source: s2, capturedAt: Date(timeIntervalSince1970: 40)), note: "n4", tagNames: ["beta"])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()
        vm.selectedHighlightIDs = [h1.id, h3.id, h4.id]

        vm.deleteHighlights(ids: [h1.id, h3.id])

        #expect(mutationCount == 1)
        #expect(vm.bannerNotice == nil)
        #expect(Set(vm.highlights.map(\.id)) == Set([h2.id, h4.id]))
        #expect(vm.selectedHighlightIDs == [h4.id])
        #expect(vm.counts == (all: 2, unannotated: 1))
        #expect(vm.sources.first(where: { $0.id == h1.source.id })?.highlightCount == 1)
        #expect(vm.sources.first(where: { $0.id == h3.source.id })?.highlightCount == 1)
    }

    @Test("deleteHighlights resets active tag filter when orphan tag is pruned and ignores empty set")
    func batchDeleteHighlightsResetsRemovedTagFilterAndIgnoresEmptySet() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Guide", url: "https://guide.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://guide.example.com")

        let h1 = try repo.saveCaptured(CapturedPayload(quote: "Tagged 1", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["ephemeral"])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Tagged 2", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["ephemeral"])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "Other", source: src, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: ["keeper"])

        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })
        vm.reload()

        // Empty set does nothing and does not notify mutation hook
        vm.deleteHighlights(ids: [])
        #expect(mutationCount == 0)
        #expect(vm.highlights.count == 3)

        let ephemeralTagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "ephemeral" })?.id)
        vm.filter = .tag(ephemeralTagID)
        vm.reload()
        #expect(Set(vm.highlights.map(\.id)) == Set([h1.id, h2.id]))

        vm.selectedHighlightIDs = [h1.id, h2.id]
        vm.deleteHighlights(ids: [h1.id, h2.id])

        #expect(mutationCount == 1)
        #expect(vm.filter == .all)
        #expect(vm.tags.map(\.tag.normalizedName) == ["keeper"])
        #expect(vm.highlights.map(\.id) == [h3.id])
        #expect(vm.selectedHighlightIDs.isEmpty)
    }

    @Test("deleteHighlights sets error banner and preserves selection when repository throws")
    func batchDeleteHighlightsSetsBannerNoticeOnFailure() throws {
        let inner = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Guide", url: "https://fail.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://fail.example.com")
        let h1 = try inner.saveCaptured(CapturedPayload(quote: "Q1", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try inner.saveCaptured(CapturedPayload(quote: "Q2", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let failingRepo = FailingDeleteRepository(inner: inner)
        var mutationCount = 0
        let vm = LibraryViewModel(repository: failingRepo, onMutation: {
            mutationCount += 1
        })
        vm.reload()
        vm.selectedHighlightIDs = [h1.id, h2.id]

        vm.deleteHighlights(ids: [h1.id, h2.id])

        #expect(mutationCount == 0)
        #expect(vm.bannerNotice?.hasPrefix("删除高亮失败：") == true)
        #expect(vm.selectedHighlightIDs == [h1.id, h2.id])
        #expect(vm.highlights.count == 2)
    }
```

- [ ] **Step 2: Run the new UI tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter batchDeleteHighlights`
Expected: FAIL to compile because `LibraryViewModel` has no member `deleteHighlights(ids:)`.

- [ ] **Step 3: Implement `LibraryViewModel.deleteHighlights(ids:)` and update all 3 SwiftUI views**

1. **`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`**:
   - Delegate `public func deleteHighlight(id: UUID)` to `deleteHighlights(ids: [id])`.
   - Implement `public func deleteHighlights(ids: Set<UUID>)`:
     - `guard !ids.isEmpty else { return }`
     - In `do`: `try repository.deleteHighlights(ids: ids)`, `selectedHighlightIDs.subtract(ids)`, `reload()`, `onMutation?()`.
     - In `catch`: `bannerNotice = "删除高亮失败：\(error.localizedDescription)"`.
2. **`Sources/JustHighlightsUI/Views/HighlightListView.swift`**:
   - Add `@State private var pendingDeleteIDs: Set<UUID> = []` and `@State private var isConfirmingDelete: Bool = false`.
   - Wrap `if vm.highlights.isEmpty { emptyStateView } else { List(...) ... }` in an outer `Group`.
   - In `.contextMenu(forSelectionType: UUID.self) { selectedIDs in ... }`:
     - Keep `Button("合并所选高亮")` and `.disabled(!vm.canMerge(ids: selectedIDs))`.
     - For `selectedIDs.count == 1, let id = selectedIDs.first`: keep `Divider()` and `Button("Copy Text")`; change `Button("删除高亮", role: .destructive)` action to snapshot `pendingDeleteIDs = [id]` and set `isConfirmingDelete = true`.
     - Add `else if selectedIDs.count > 1`: `Divider()`, then `Button("删除所选高亮", role: .destructive)` whose action sets `pendingDeleteIDs = selectedIDs` and `isConfirmingDelete = true`.
   - Attach `.alert(pendingDeleteIDs.count > 1 ? "删除所选高亮" : "删除高亮", isPresented: $isConfirmingDelete)` to the outer `Group`:
     - Actions: `Button("取消", role: .cancel) {}` and `Button("删除", role: .destructive) { let ids = pendingDeleteIDs; vm.deleteHighlights(ids: ids) }`.
     - Message: if `pendingDeleteIDs.count > 1`, `Text("确定要删除所选的 \(pendingDeleteIDs.count) 条高亮吗？此操作无法撤销。")`; else `Text("确定要删除这条高亮吗？此操作无法撤销。")`.
3. **`Sources/JustHighlightsUI/Views/BoardGridView.swift`**:
   - Add `@State private var deletingHighlightID: UUID?`.
   - In the card `.contextMenu`, change `Button("删除高亮", role: .destructive)` action from `vm.deleteHighlight(id: detail.id)` to `deletingHighlightID = detail.id`.
   - On the outer `Group` (alongside `.sheet(item: $editingHighlight)`), attach `.alert("删除高亮", isPresented: ..., presenting: deletingHighlightID)`:
     - Cancel clears `deletingHighlightID = nil`; destructive `"删除"` clears `deletingHighlightID = nil` and calls `vm.deleteHighlight(id: highlightID)`; message `Text("确定要删除这条高亮吗？此操作无法撤销。")`.
4. **`Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`**:
   - Add `@State private var pendingBatchDeleteIDs: Set<UUID>?`.
   - In `multiSelectionInspector`, below the `if vm.canMergeSelected { ... } else { ... }` block (so it renders for both same-source and cross-source multi-selections), add:
     ```swift
     Button("删除所选高亮", role: .destructive) {
         let snapshot = vm.selectedHighlightIDs
         guard snapshot.count > 1 else { return }
         pendingBatchDeleteIDs = snapshot
     }
     .buttonStyle(.bordered)
     ```
   - On the outer `Group` in `HighlightInspectorView.body` (separate from the single-delete `.alert` on `detailInspector`), attach `.alert("删除所选高亮", isPresented: ..., presenting: pendingBatchDeleteIDs)`:
     - Cancel clears `pendingBatchDeleteIDs = nil`; destructive `"删除"` clears `pendingBatchDeleteIDs = nil` and calls `vm.deleteHighlights(ids: ids)`; message `Text("确定要删除所选的 \(ids.count) 条高亮吗？此操作无法撤销。")`.

- [ ] **Step 4: Run full test suite (0 warnings) and bundle app (GREEN)**

Run:
1. `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` → Expected: all tests PASS with 0 Swift compiler warnings in `Sources/` and `Tests/`.
2. `./scripts/bundle-app.sh` → Expected: exits 0 and builds `build/JustHighlights.app`.

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift \
  Sources/JustHighlightsUI/Views/HighlightListView.swift \
  Sources/JustHighlightsUI/Views/BoardGridView.swift \
  Sources/JustHighlightsUI/Views/HighlightInspectorView.swift \
  Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift
git commit -m "feat(ui): add batch delete highlights and context menu delete confirmation"
```
