# Inspector "Go to Source" & Local File "打开文件" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1, isolated worktree `.worktrees/feat-inspector-go-to-source` on branch `feat/inspector-go-to-source`, dual independent subagents per Task using `Model: inherit`, pause after Task 1 for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repurpose the inspector toolbar's `"Open Source"` button into an in-app `"Go to Source"` navigation button that jumps to the selected highlight's single source group (with synchronized sidebar scrolling), and replace `"Reveal in Finder"` in the inspector's source metadata card with `"打开文件"` to preserve direct local PDF opening.

**Architecture:** Reuse `LibraryViewModel.focusHighlight(id:)` for all single-source navigation paths, extending it with `SidebarScrollRequest` + `consumeSidebarScrollRequest(id:)` so `SidebarView` scrolls the target source row into view via `ScrollViewReader`, and add `canGoToSource(sourceID:)` to drive the `"Go to Source"` button's disabled state. In `HighlightInspectorView`, route `"Go to Source"` through `flushPendingEdits()` then `vm.focusHighlight(id: detail.id)` (via a testable static helper), remove the unused `canOpenSource(_:)` / `openSource(_:)` helpers, and replace the local-file `"Reveal in Finder"` link button with `"打开文件"` wired to `vm.openLocalFile(for:)`.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSHostingView`, `NSWindow`, `NSWorkspace`), GRDB (SQLite), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-15-inspector-go-to-source-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy, icon & disabled semantics:**
  - Inspector top toolbar button: `Label("Go to Source", systemImage: "arrow.right.circle")`, `.font(.system(size: 12))`, `.buttonStyle(.bordered)`, `.controlSize(.small)`, `.help("跳转到所属来源分组")`.
  - Disabled condition: disabled **only** when `filter.selectedSourceIDs == [detail.source.id]` AND `searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`.
  - Inspector local file row (`else if hasPath` branch): `Button("打开文件")` (`.buttonStyle(.link)`, `.font(.system(size: 10.5))`) calling `vm.openLocalFile(for: latestSource.id)` after `flushPendingEdits()`. No `"Reveal in Finder"` button remains in `HighlightInspectorView`.
  - Preserve `"打开链接"` on web URL rows, `"重新定位…"` on `.missing` local files, and `"关联文件…"` on PDFs without a path.
- **Non-goals & invariants:**
  - Keep `LibraryViewModel.openLocalFile(for:)` and `LibraryViewModel.revealLocalFileInFinder(for:)` public methods intact (do not break existing API or `PDFFileTrackingUITests`).
  - Do not modify database schema, `Storage`, `CaptureCoordinator`, or force `columnVisibility` changes.
  - Do not modify multi-selection or empty-selection inspector views.

## Review Focus

1. **Whitespace-only vs active search query & single-element `.sources` filter normalization:** `canGoToSource(sourceID:)` treats `"   \n "` as empty (disabled when already on target source), treats `"keyword"` as active (enabled and cleared on click), and handles `.sources([targetID])` identically to `.source(targetID)` while keeping `.sources([targetID, otherID])` enabled. → Pinned in **Task 1** (`canGoToSourceCoversAllFilterAndSearchCombinations`).
2. **Focus from multi-select sources, unannotated, and filtered single-source + sidebar scroll request isolation:** `focusHighlight(id:)` emits both `scrollRequest` and `sidebarScrollRequest`, `consumeSidebarScrollRequest(id:)` only clears matching request IDs, and missing/failing fetches leave `filter`, `searchQuery`, `selectedHighlightIDs`, `scrollRequest`, and `sidebarScrollRequest` untouched. → Pinned in **Task 1** (`focusHighlightEmitsAndConsumesSidebarScrollRequestAcrossFilters`, `focusHighlightFailureLeavesSidebarScrollRequestUnchanged`).
3. **Flush pending edits before jumping (`.unannotated` note-save & failing source metadata save):** Saving a pending note while in `.unannotated` (removing the highlight from `.unannotated` during flush) still jumps to the highlight's unique source with the highlight selected; when `flushPendingEdits()` returns `false` (e.g., duplicate canonical key), jump aborts without changing `filter`. → Pinned in **Task 1** (`performGoToSourceFlushesPendingNoteFromUnannotatedAndAbortsOnFlushFailure`).
4. **Hosted `HighlightInspectorView` button labels, disabled state, and action wiring:** Rendered inspector toolbar displays `"Go to Source"` (no `"Open Source"`), updates `isEnabled` dynamically with `canGoToSource(sourceID:)`, and jumps on click; rendered local-file row displays `"打开文件"` (no `"Reveal in Finder"`) and invokes `onOpenURL` (never `onRevealFile`) while web sources retain `"打开链接"`. → Pinned in **Task 1** (`inspectorToolbarGoToSourceButtonStateAndClickBehavior`, `inspectorLocalFileRowReplacesRevealWithOpenFileWhileKeepingWebOpenLink`).
5. **Hosted `SidebarView` consumes `sidebarScrollRequest` on appear and change safely:** Hosting `SidebarView(vm: vm)` consumes a pre-existing `sidebarScrollRequest` on appear and subsequent requests on change, including safely consuming requests whose `sourceID` is no longer in `vm.sources`. → Pinned in **Task 1** (`sidebarViewConsumesPendingSidebarScrollRequestOnAppearAndChange`).

---

## File Structure

```text
Sources/
└── JustHighlightsUI/
    ├── ViewModels/
    │   └── LibraryViewModel.swift              # Modify: SidebarScrollRequest, sidebarScrollRequest, consumeSidebarScrollRequest(id:), canGoToSource(sourceID:), emit sidebarScrollRequest in focusHighlight(id:)
    └── Views/
        ├── HighlightInspectorView.swift        # Modify: replace "Open Source" with "Go to Source" + performGoToSource helper; remove canOpenSource/openSource; replace "Reveal in Finder" with "打开文件"
        └── SidebarView.swift                   # Modify: wrap List in ScrollViewReader, attach .id(SidebarSelectionItem.source(summary.id)), consume vm.sidebarScrollRequest
Tests/
└── JustHighlightsUITests/
    └── InspectorGoToSourceTests.swift          # Create: unit & hosted AppKit view tests covering all spec requirements and 5 Review Focus items
```

---

### Task 1: Add `"Go to Source"` navigation, `SidebarView` scroll sync, and local file `"打开文件"` button

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:19-30,95-105,128-149,282-320`
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift:170-216,474-486,800-838`
- Modify: `Sources/JustHighlightsUI/Views/SidebarView.swift:31-95,155-165`
- Create: `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`

**Interfaces:**
- Produces (`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`):
  - `public struct SidebarScrollRequest: Equatable, Sendable { public let id: UUID; public let sourceID: UUID; public init(id: UUID = UUID(), sourceID: UUID) }`
  - `@Published public private(set) var sidebarScrollRequest: SidebarScrollRequest?`
  - `public func consumeSidebarScrollRequest(id requestID: UUID)`
  - `public func canGoToSource(sourceID: UUID) -> Bool`
- Produces (`Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`):
  - `internal static func performGoToSource(highlightID: UUID, flushPendingEdits: () -> Bool, focusHighlight: (UUID) -> Bool) -> Bool`
- Consumes (existing):
  - `LibraryViewModel.focusHighlight(id: UUID) -> Bool`
  - `LibraryViewModel.openLocalFile(for sourceID: UUID)`
  - `HighlightFilter.selectedSourceIDs`
  - `SidebarSelectionItem.source(UUID)`

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`**

Create `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift` (`@Suite("Inspector Go to Source & Open File", .serialized)`, `@MainActor`) using isolated temporary SQLite databases (mirroring `LibraryViewModelAndBoardTests.swift` and `MainWindowLayoutAlignmentTests.swift`) covering:

1. `canGoToSourceCoversAllFilterAndSearchCombinations()`:
   - Seed two sources `sourceA`, `sourceB` and one tagged highlight `tagID`.
   - Assert `vm.canGoToSource(sourceID: sourceA.id)` is:
     - `true` for `.all`, `.unannotated`, `.tag(tagID)`, `.sources([sourceA.id, sourceB.id])`, `.source(sourceB.id)`.
     - `true` for `.source(sourceA.id)` with `searchQuery = "swift"`.
     - `false` for `.source(sourceA.id)` with `searchQuery = ""`.
     - `false` for `.source(sourceA.id)` with `searchQuery = "   \n\t "`.
     - `false` for `.sources([sourceA.id])` with `searchQuery = ""`.
2. `focusHighlightEmitsAndConsumesSidebarScrollRequestAcrossFilters()`:
   - Seed `sourceA` (unannotated highlight `hA1`, annotated highlight `hA2`) and `sourceB` (`hB1`).
   - From `.unannotated`, call `vm.focusHighlight(id: hA1.id)`: assert returns `true`, `filter == .source(sourceA.id)`, `searchQuery == ""`, `selectedHighlightIDs == [hA1.id]`, `scrollRequest?.highlightID == hA1.id`, `sidebarScrollRequest?.sourceID == sourceA.id`.
   - From `.sources([sourceA.id, sourceB.id])` with `searchQuery = "A1"`, call `vm.focusHighlight(id: hA1.id)`: assert returns `true`, `filter == .source(sourceA.id)`, `searchQuery == ""`, `selectedHighlightIDs == [hA1.id]`, and `sidebarScrollRequest?.sourceID == sourceA.id` with a fresh request `id`.
   - From `.source(sourceA.id)` with `searchQuery = "A1"`, call `vm.focusHighlight(id: hA1.id)`: assert `searchQuery == ""`, `highlights.count == 2`, `selectedHighlightIDs == [hA1.id]`, `sidebarScrollRequest?.sourceID == sourceA.id`.
   - Verify `consumeSidebarScrollRequest(id: UUID())` does NOT clear the active request, while `consumeSidebarScrollRequest(id: activeID)` sets `sidebarScrollRequest == nil`.
3. `focusHighlightFailureLeavesSidebarScrollRequestUnchanged()`:
   - Capture an existing `sidebarScrollRequest` (or `nil`) and `filter = .unannotated`, `searchQuery = "keep"`.
   - Call `vm.focusHighlight(id: UUID())` → assert returns `false`, `filter`, `searchQuery`, `selectedHighlightIDs`, `scrollRequest`, and `sidebarScrollRequest` are all unchanged.
   - Repeat with a repository stub whose `fetchHighlight(id:)` throws → assert returns `false` and `sidebarScrollRequest` is unchanged.
4. `performGoToSourceFlushesPendingNoteFromUnannotatedAndAbortsOnFlushFailure()`:
   - Seed unannotated highlight `h` in `sourceA`; set `vm.filter = .unannotated`, `vm.reload()`, `vm.selectedHighlightIDs = [h.id]`.
   - Call `HighlightInspectorView.performGoToSource(highlightID: h.id, flushPendingEdits: { vm.updateHighlight(id: h.id, quote: h.highlight.quote, note: "Added note", tagNames: []); return true }, focusHighlight: { vm.focusHighlight(id: $0) })`:
     - Notice `updateHighlight` removes `h` from `.unannotated` during flush; assert `performGoToSource` returns `true`, `vm.filter == .source(sourceA.id)`, `vm.selectedHighlightIDs == [h.id]`, `vm.primarySelectedHighlight?.highlight.note == "Added note"`, and `vm.sidebarScrollRequest?.sourceID == sourceA.id`.
   - Reset `vm.filter = .all`, `vm.reload()`, consume scroll requests; call `performGoToSource` with `flushPendingEdits: { false }`:
     - Assert returns `false`, `focusHighlight` is never called, `vm.filter == .all`, and `vm.sidebarScrollRequest == nil`.
5. `inspectorToolbarGoToSourceButtonStateAndClickBehavior()`:
   - Seed `sourceA` (`hA1`, `hA2`) and `sourceB` (`hB1`); set `vm.filter = .sources([sourceA.id, sourceB.id])`, `vm.searchQuery = "A1"`, `vm.reload()`, `vm.selectedHighlightIDs = [hA1.id]`.
   - Host `HighlightInspectorView(vm: vm)` in an offscreen `NSWindow` (`NSHostingView`) and pump the run loop.
   - Locate rendered buttons by title/accessibility title:
     - Assert `"Go to Source"` button exists, `"Open Source"` button does NOT exist, and `"Go to Source"` is enabled (`isEnabled == true`).
     - Trigger `"Go to Source"` click and pump the run loop.
     - Assert `vm.filter == .source(sourceA.id)`, `vm.searchQuery == ""`, `vm.selectedHighlightIDs == [hA1.id]`, `vm.scrollRequest?.highlightID == hA1.id`, `vm.sidebarScrollRequest?.sourceID == sourceA.id`, and `"Go to Source"` is now disabled (`isEnabled == false`).
     - Set `vm.searchQuery = "A1"` and pump the run loop → assert `"Go to Source"` becomes enabled (`isEnabled == true`) again.
6. `inspectorLocalFileRowReplacesRevealWithOpenFileWhileKeepingWebOpenLink()`:
   - Create a real temp PDF file on disk and seed a `.pdf` highlight pointing to it, plus a `.web` highlight with `https://example.com/article`.
   - Create `LibraryViewModel` injecting `onOpenURL` and `onRevealFile` recorders; select the PDF highlight and host `HighlightInspectorView(vm: vm)` in an offscreen `NSWindow`.
   - Assert a button/link titled `"打开文件"` exists in the hosted view hierarchy and NO button/link titled `"Reveal in Finder"` exists.
   - Trigger `"打开文件"` and pump the run loop → assert `openedURLs == [pdfURL]` and `revealedURLs.isEmpty`.
   - Select the web highlight and pump the run loop → assert `"打开链接"` exists.
7. `sidebarViewConsumesPendingSidebarScrollRequestOnAppearAndChange()`:
   - Seed `sourceA` and `sourceB`, reload `vm`, call `vm.focusHighlight(id: hA1.id)` so `vm.sidebarScrollRequest?.sourceID == sourceA.id`.
   - Host `SidebarView(vm: vm)` in an offscreen `NSWindow` and pump the run loop → assert `vm.sidebarScrollRequest == nil` (consumed on appear).
   - Call `vm.focusHighlight(id: hB1.id)` and pump the run loop → assert `vm.sidebarScrollRequest == nil` (consumed on change) and `vm.filter == .source(sourceB.id)`.

- [ ] **Step 2: Run the new test suite to verify it fails (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter InspectorGoToSourceTests
```
Expected: FAIL to compile (`LibraryViewModel` has no `canGoToSource`, `sidebarScrollRequest`, or `consumeSidebarScrollRequest`; `HighlightInspectorView` has no `performGoToSource`).

- [ ] **Step 3: Add `SidebarScrollRequest`, `canGoToSource(sourceID:)`, and `focusHighlight` sidebar scroll emit in `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`**

Make the following targeted changes in `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
- Define `public struct SidebarScrollRequest: Equatable, Sendable` right below `HighlightScrollRequest` with `public let id: UUID`, `public let sourceID: UUID`, and `public init(id: UUID = UUID(), sourceID: UUID)`.
- Add `@Published public private(set) var sidebarScrollRequest: SidebarScrollRequest?` right below `scrollRequest`.
- Add `public func canGoToSource(sourceID: UUID) -> Bool`:
  - Returns `!(filter.selectedSourceIDs == [sourceID] && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)`.
- In `focusHighlight(id: UUID) -> Bool`, right after setting `scrollRequest = HighlightScrollRequest(highlightID: detail.id)`, also set `sidebarScrollRequest = SidebarScrollRequest(sourceID: detail.source.id)`.
- Add `public func consumeSidebarScrollRequest(id requestID: UUID)` mirroring `consumeScrollRequest(id:)`.

- [ ] **Step 4: Update toolbar button and local-file button in `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`**

Make the following targeted changes in `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`:
- Add testable static helper:
  ```swift
  internal static func performGoToSource(
      highlightID: UUID,
      flushPendingEdits: () -> Bool,
      focusHighlight: (UUID) -> Bool
  ) -> Bool {
      guard flushPendingEdits() else { return false }
      return focusHighlight(highlightID)
  }
  ```
- In `actionToolbar(for detail:)`:
  - Replace the `"Open Source"` button with:
    - Action: `_ = Self.performGoToSource(highlightID: detail.id, flushPendingEdits: { flushPendingEdits() }, focusHighlight: { vm.focusHighlight(id: $0) })`
    - Label: `Label("Go to Source", systemImage: "arrow.right.circle").font(.system(size: 12))`
    - Modifiers: `.buttonStyle(.bordered)`, `.controlSize(.small)`, `.help("跳转到所属来源分组")`, `.disabled(!vm.canGoToSource(sourceID: detail.source.id))`.
- In `sourceMetadataCard(for detail:)`:
  - In the `else if hasPath` branch of the local file row, replace `Button("Reveal in Finder")` (calling `vm.revealLocalFileInFinder(for:)`) with `Button("打开文件")` calling `vm.openLocalFile(for: latestSource.id)` after `guard flushPendingEdits() else { return }` and the existing non-empty `filePath` guard.
- In `// MARK: - Open Source / Finder Helpers` (rename mark to `// MARK: - Local File & URL Helpers`):
  - Delete `canOpenSource(_:)` and `openSource(_:)`. Keep `refreshLocalFileStatusIfApplicable(for:)` and `resolvedWebURL(from:)`.

- [ ] **Step 5: Wrap `SidebarView` in `ScrollViewReader` and consume `sidebarScrollRequest` in `Sources/JustHighlightsUI/Views/SidebarView.swift`**

Make the following targeted changes in `Sources/JustHighlightsUI/Views/SidebarView.swift`:
- Wrap `List(selection: selectionBinding)` in `ScrollViewReader { scrollProxy in ... }`.
- Inside `Section("SOURCES")` `ForEach(vm.sources)`, attach `.id(SidebarSelectionItem.source(summary.id))` alongside `.tag(SidebarSelectionItem.source(summary.id))`.
- On `List`, add `.onAppear { handlePendingSidebarScrollIfNeeded(using: scrollProxy) }` and `.onChange(of: vm.sidebarScrollRequest) { _, _ in handlePendingSidebarScrollIfNeeded(using: scrollProxy) }`.
- Implement `private func handlePendingSidebarScrollIfNeeded(using scrollProxy: ScrollViewProxy)` mirroring `HighlightListView.handlePendingScrollIfNeeded(using:)`: consume the request by ID, verify `vm.sources.contains(where: { $0.id == request.sourceID })`, then `DispatchQueue.main.async { scrollProxy.scrollTo(SidebarSelectionItem.source(request.sourceID), anchor: .center) }`.

- [ ] **Step 6: Run full test suite and bundle script to verify (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All test suites PASS with **0 Swift compiler warnings** in `Sources/` and `Tests/`.

Run:
```bash
./scripts/bundle-app.sh
```
Expected: Succeeds and outputs `==> Bundle ready: .../build/JustHighlights.app`.

- [ ] **Step 7: Commit**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift Sources/JustHighlightsUI/Views/HighlightInspectorView.swift Sources/JustHighlightsUI/Views/SidebarView.swift Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift
git commit -m "feat(ui): repurpose inspector Open Source to Go to Source and replace Reveal in Finder with 打开文件"
```
