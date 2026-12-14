# Quick Note "保存并查看" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1, isolated worktree `.worktrees/feat-quick-note-save-and-view` on branch `feat/quick-note-save-and-view`, dual independent subagents per Task using `Model: inherit`, pause after Task 1 for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `"保存并查看"` button and `⇧⌘↩` shortcut to the Quick Note panel (`QuickNotePanelController`, covering both capture-with-note `⌥⇧N` and silent-toast annotate entry points) that saves/updates the highlight, closes the panel, and opens/focuses the newly saved highlight in the main window via the existing `AppState.openAndFocusHighlight(id:)` pipeline.

**Architecture:** Introduce `QuickNoteSaveMode` (`.saveOnly` / `.saveAndOpen`) in `QuickNotePanelController` so both buttons and keyboard shortcuts (`⌘↩` / `⇧⌘↩`) funnel through a single idempotent `commitSave(mode:)` path, plus an internal pure shortcut resolver `QuickNotePanelController.resolveKeyAction(...)` for headless testing. Update `AppState.openQuickNote(for:)` and `AppState.openQuickNote(forPendingCapture:)` to forward `openAfterSave: mode == .saveAndOpen`, calling `openAndFocusHighlight(id:)` whenever highlight persistence succeeds (including partial `renameSource` failures where the highlight itself was persisted, and never when highlight persistence fails).

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSPanel`, `NSHostingView`), GRDB (SQLite), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-14-quick-note-save-and-view-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy & layout:**
  - Panel size: `460 × 280` (`QuickNotePanelController.panelSize` and `QuickNoteContentView` `.frame(width: 460, height: 280)`).
  - Footer shortcut hint: `"Esc 取消 · ⌘↩ 保存 · ⇧⌘↩ 查看"` (`11pt`, `.tertiary`).
  - Footer buttons left-to-right: `"取消"` (`.bordered`), `"保存并查看"` (`.bordered`, `.help("保存并在主窗口查看该高亮 (⇧⌘↩)")`), `"保存"` (`.borderedProminent`), all `.controlSize(.small)`.
- **Shortcut semantics:**
  - `Esc` (`keyCode == 53`, empty flags, `!hasMarkedText`) → cancel.
  - `⌘↩` (`keyCode == 36 || keyCode == 76`, `flags == .command`) → save only (`makeFirstResponder(nil)` first).
  - `⇧⌘↩` (`keyCode == 36 || keyCode == 76`, `flags == [.command, .shift]`) → save and open (`makeFirstResponder(nil)` first).
- **Non-goals & invariants:**
  - Do not modify `MainWindowView`, `LibraryViewModel`, `HighlightListView`, `Storage`, or `CaptureCoordinator`.
  - Plain `"保存"` (`⌘↩`) and `"取消"` (`Esc` / close button) must never set `pendingHighlightFocus` or invoke `onOpenMainWindow`.
  - Headless unit tests (`NSApp == nil`) must run safely without instantiating `NSPanel`.

## Review Focus

1. **Shortcut modifier disambiguation & IME marked-text guard:** `⇧⌘↩` (36 & 76, `[.command, .shift]`) resolves to `.saveAndOpen`, `⌘↩` (36 & 76, `.command`) resolves to `.saveOnly`, other combos (`⌥⌘↩`, `⌃⌘↩`, plain `↩`) return `nil`, and `Esc` returns `nil` while `hasMarkedText == true`. → Pinned in **Task 1** (`resolveKeyActionMatchesShortcutsAndGuardsIMEMarkedText`).
2. **Idempotent single-fire & post-cancel lock:** Repeating `performSaveAndOpenAction()` or calling it after `dismiss()` / `windowWillClose` must save/open at most once (zero times after cancel). → Pinned in **Task 1** (`captureWithNoteSaveAndOpenPersistsFocusesAndIsIdempotent`, `cancelAndPlainSaveNeverQueueFocusOrOpenWindow`).
3. **Persistence failure vs partial source-rename failure on both entry points:** When `saveCaptured` or `updateHighlight` fails, `pendingHighlightFocus` stays `nil` and `onOpenMainWindow` is not called; when highlight persistence succeeds but `renameSource` fails, `libraryRevision` refreshes, error toast appears, and `openAndFocusHighlight(id:)` still fires for the persisted highlight. → Pinned in **Task 1** (`saveFailureDoesNotOpenMainWindow`, `renameFailureAfterPersistStillOpensAndFocusesSavedHighlight`).
4. **Both Quick Note entry points & re-triggered pending capture:** Both `openQuickNote(forPendingCapture:)` and `openQuickNote(for:)` (from silent toast annotate) must commit edited title, note, tags, and pending `tagInput` then focus; re-triggering capture-with-note discards the older draft and focuses only the latest one. → Pinned in **Task 1** (`silentToastAnnotateSaveAndOpenUpdatesAndFocuses`, `retriggeringWithNoteThenSaveAndOpenFocusesOnlyLatestDraft`).
5. **End-to-end handoff into `LibraryViewModel.focusHighlight(id:)`:** Consuming `AppState.pendingHighlightFocus` from board mode with active search, a different source filter, and collapsed inspector must switch to `.list`, `.source(saved.source.id)`, clear search, expand inspector, select `[saved.id]`, and set `scrollRequest` for `saved.id`. → Pinned in **Task 1** (`saveAndOpenFocusRequestIntegratesWithLibraryViewModelFocus`).

---

## File Structure

```text
Sources/
└── JustHighlightsUI/
    ├── Panels/
    │   └── QuickNotePanelController.swift          # Modify: QuickNoteSaveMode, QuickNoteKeyAction + resolveKeyAction, ⇧⌘↩ shortcut, commitSave(mode:), performSaveAndOpenAction(), 460×280 panel & "保存并查看" button
    └── AppState.swift                              # Modify: forward QuickNoteSaveMode in openQuickNote(for:) and openQuickNote(forPendingCapture:); call openAndFocusHighlight(id:) on persisted save/update + isolated renameSource error handling in saveQuickNote
Tests/
└── JustHighlightsUITests/
    └── QuickNoteSaveAndViewTests.swift             # Create: unit tests covering all 6 scenarios and 5 Review Focus items
```

---

### Task 1: Quick Note `"保存并查看"` button, `⇧⌘↩` shortcut, and `AppState` save-and-focus wiring

**Files:**
- Modify: `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift:5-54,124-268,296-320,441-457`
- Modify: `Sources/JustHighlightsUI/AppState.swift:247-285,407-476`
- Create: `Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift`

**Interfaces:**
- Produces (`Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`):
  - `public enum QuickNoteSaveMode: Equatable, Sendable { case saveOnly; case saveAndOpen }`
  - `internal enum QuickNoteKeyAction: Equatable, Sendable { case cancel; case saveOnly; case saveAndOpen }`
  - `QuickNotePanelController.resolveKeyAction(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags, hasMarkedText: Bool) -> QuickNoteKeyAction?` (`internal static`)
  - `QuickNotePanelController.present(for detail: HighlightDetail, availableTags: [Tag], onSave: @escaping (_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void)` (`public`)
  - `QuickNotePanelController.presentPendingCapture(_ payload: CapturedPayload, initialSourceTitle: String, availableTags: [Tag], onSave: @escaping (_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void)` (`public`)
  - `QuickNotePanelController.performSaveAction()` / `QuickNotePanelController.performSaveAndOpenAction()` (`internal`)
- Consumes (`Sources/JustHighlightsUI/AppState.swift`, existing):
  - `AppState.openAndFocusHighlight(id: UUID)`
  - `AppState.pendingHighlightFocus` / `AppState.consumePendingHighlightFocus(id:)`
  - `LibraryViewModel.focusHighlight(id: UUID) -> Bool`

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift`**

Create `Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift` with isolated stubs (mirroring `QuickNoteCancelTests.swift`, adding `shouldFailUpdate` support on the failing repository wrapper) covering:

1. `resolveKeyActionMatchesShortcutsAndGuardsIMEMarkedText()`:
   - `keyCode: 53`, flags `[]`, `hasMarkedText: false` → `.cancel`; with `hasMarkedText: true` → `nil`; with `.command` → `nil`.
   - `keyCode: 36` & `76`, flags `.command` → `.saveOnly`.
   - `keyCode: 36` & `76`, flags `[.command, .shift]` → `.saveAndOpen`.
   - `keyCode: 36`, flags `[]`, `[.command, .option]`, `[.command, .control]`, `[.command, .shift, .option]` → `nil`.
   - `keyCode: 36`, flags `[.command, .shift, .capsLock]` → `.saveAndOpen` (extra non-modifier flags like `.capsLock` are masked out by `.intersection([.command, .option, .control, .shift])`).
2. `captureWithNoteSaveAndOpenPersistsFocusesAndIsIdempotent()`:
   - Trigger `.withNote`, update draft (`sourceTitle`, `note`, `selectedTags`, uncommitted `tagInput`), call `performSaveAndOpenAction()`, then immediately call `performSaveAndOpenAction()` a second time, then `await waitForPendingCaptureCommit()`.
   - Assert `!quickNoteController.isPresented`, `libraryRevision == initial + 1`, persisted highlight has edited title/note/merged tags, `pendingHighlightFocus?.highlightID == saved.id`, and `onOpenMainWindow` count `== 1`.
3. `cancelAndPlainSaveNeverQueueFocusOrOpenWindow()`:
   - Trigger `.withNote` → `dismiss()` → `performSaveAndOpenAction()` → `await waitForPendingCaptureCommit()`: assert `pendingHighlightFocus == nil`, `openCount == 0`, DB count `== 0`.
   - Trigger `.withNote` → `windowWillClose(...)` → `performSaveAndOpenAction()` → `await waitForPendingCaptureCommit()`: assert `pendingHighlightFocus == nil`, `openCount == 0`, DB count `== 0`.
   - Trigger `.withNote` → `performSaveAction()` → `await waitForPendingCaptureCommit()`: assert DB count `== 1`, `pendingHighlightFocus == nil`, `openCount == 0`.
4. `silentToastAnnotateSaveAndOpenUpdatesAndFocuses()`:
   - Trigger `.silent`, open Quick Note via `toastController.performAnnotateAction()`, edit title/note/tags/`tagInput`, call `performSaveAndOpenAction()`.
   - Assert updated note/tags/source title persisted, `pendingHighlightFocus?.highlightID == detail.id`, `openCount == 1`.
   - Trigger a second `.silent` capture, open Quick Note via `toastController.performAnnotateAction()`, call `performSaveAction()` (plain save), assert `openCount` stays `1` and `pendingHighlightFocus` stays unchanged.
5. `retriggeringWithNoteThenSaveAndOpenFocusesOnlyLatestDraft()`:
   - Trigger `.withNote` for `"First draft"`, update note, then trigger `.withNote` for `"Second draft"`, update note, call `performSaveAndOpenAction()` + `waitForPendingCaptureCommit()`.
   - Assert only `"Second draft"` is saved in DB, `pendingHighlightFocus?.highlightID == saved.id`, and `openCount == 1`.
6. `saveFailureDoesNotOpenMainWindow()`:
   - Pending capture with `shouldFailSave = true`: `performSaveAndOpenAction()` + `waitForPendingCaptureCommit()` → assert `pendingHighlightFocus == nil`, `openCount == 0`, `libraryRevision` unchanged, error notice contains `"Simulated save failure"`.
   - Silent capture then annotate with `shouldFailUpdate = true`: `performSaveAndOpenAction()` → assert `pendingHighlightFocus == nil`, `openCount == 0`, `libraryRevision` unchanged, error notice contains `"Simulated update failure"`.
7. `renameFailureAfterPersistStillOpensAndFocusesSavedHighlight()`:
   - Seed an existing source via `.silent`. Enable `shouldFailRename = true`.
   - Path A (pending capture): trigger `.withNote`, edit `sourceTitle` and `note`, call `performSaveAndOpenAction()` + `waitForPendingCaptureCommit()` → assert highlight count `== 2`, `libraryRevision` incremented, `pendingHighlightFocus?.highlightID == newest.id`, `openCount == 1`, error notice contains `"Simulated rename failure"`.
   - Path B (silent toast annotate): consume focus, open Quick Note via `openQuickNote(for: newest)`, edit `sourceTitle` and `note`, call `performSaveAndOpenAction()` → assert note updated in DB, `libraryRevision` incremented again, `pendingHighlightFocus?.highlightID == newest.id`, `openCount == 2`, error notice contains `"Simulated rename failure"`.
8. `saveAndOpenFocusRequestIntegratesWithLibraryViewModelFocus()`:
   - Seed a highlight in Source A; create `LibraryViewModel(repository:)`, set `vm.filter = .source(sourceA.id)`, `vm.searchQuery = "unrelated"`, `vm.toggleBoardMode()`, `vm.isInspectorVisible = false`.
   - Capture a new highlight from Source B with `.withNote`, edit note, call `performSaveAndOpenAction()` + `waitForPendingCaptureCommit()`.
   - Consume `appState.pendingHighlightFocus` and call `vm.focusHighlight(id: request.highlightID)`: assert returns `true`, `vm.viewMode == .list`, `vm.isInspectorVisible == true`, `vm.searchQuery == ""`, `vm.filter == .source(saved.source.id)`, `vm.selectedHighlightIDs == [saved.id]`, `vm.primarySelectedHighlight?.highlight.note == "Focused note"`, and `vm.scrollRequest?.highlightID == saved.id`.

- [ ] **Step 2: Run the new test suite to verify it fails (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter QuickNoteSaveAndViewTests
```
Expected: FAIL to compile (`QuickNotePanelController` has no `resolveKeyAction` or `performSaveAndOpenAction`).

- [ ] **Step 3: Implement `QuickNoteSaveMode`, `⇧⌘↩` shortcut, and `"保存并查看"` UI in `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`**

Make the following targeted changes in `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`:
- Define `public enum QuickNoteSaveMode: Equatable, Sendable { case saveOnly; case saveAndOpen }` and `internal enum QuickNoteKeyAction: Equatable, Sendable { case cancel; case saveOnly; case saveAndOpen }`.
- Add `internal static func resolveKeyAction(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags, hasMarkedText: Bool) -> QuickNoteKeyAction?` on `QuickNotePanelController`:
  - Mask flags with `modifierFlags.intersection([.command, .option, .control, .shift])`.
  - `keyCode == 53 && flags.isEmpty` → `hasMarkedText ? nil : .cancel`.
  - `(keyCode == 36 || keyCode == 76) && flags == .command` → `.saveOnly`.
  - `(keyCode == 36 || keyCode == 76) && flags == [.command, .shift]` → `.saveAndOpen`.
  - Otherwise `nil`.
- Update `QuickNotePanel`:
  - Add `var onSaveAndOpenShortcut: (() -> Void)?`.
  - In `performKeyEquivalent(with event:)`, delegate to `QuickNotePanelController.resolveKeyAction(...)` (reading `hasMarkedText` from `(firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false`), invoking `onCancelShortcut?()`, `makeFirstResponder(nil); onSaveShortcut?()`, or `makeFirstResponder(nil); onSaveAndOpenShortcut?()` respectively.
- Update `QuickNotePanelController`:
  - Change `panelSize` to `NSSize(width: 460, height: 280)`.
  - Update `onSaveHandler`, `present(for:availableTags:onSave:)`, `presentPendingCapture(_:initialSourceTitle:availableTags:onSave:)`, and `presentDraft(_:onSave:)` to take `(_ title: String, _ note: String, _ tags: [String], _ mode: QuickNoteSaveMode) -> Void`.
  - Bind `targetPanel.onSaveShortcut` to `commitSave(mode: .saveOnly)` and `targetPanel.onSaveAndOpenShortcut` to `commitSave(mode: .saveAndOpen)`.
  - Update `commitSave(mode: QuickNoteSaveMode)` to forward `mode` to `handler?(payload.title, payload.note, payload.tags, mode)`.
  - Keep `internal func performSaveAction()` calling `commitSave(mode: .saveOnly)` and add `internal func performSaveAndOpenAction()` calling `commitSave(mode: .saveAndOpen)`.
- Update `QuickNoteContentView`:
  - Add `let onSaveAndOpen: () -> Void` (wired from `presentDraft` to `self?.commitSave(mode: .saveAndOpen)`).
  - Change `.frame(width: 420, height: 280)` to `.frame(width: 460, height: 280)`.
  - Update `footerRow`:
    - Hint text: `Text("Esc 取消 · ⌘↩ 保存 · ⇧⌘↩ 查看")`
    - Buttons: `Button("取消", action: onCancel)` (`.bordered`), `Button("保存并查看", action: onSaveAndOpen)` (`.bordered`, `.help("保存并在主窗口查看该高亮 (⇧⌘↩)")`), `Button("保存", action: onSave)` (`.borderedProminent`), all `.controlSize(.small)`.

- [ ] **Step 4: Wire `QuickNoteSaveMode` and `openAndFocusHighlight(id:)` in `Sources/JustHighlightsUI/AppState.swift`**

Make the following targeted changes in `Sources/JustHighlightsUI/AppState.swift`:
- In `openQuickNote(for:)`: accept `title, note, tagNames, mode` and pass `openAfterSave: mode == .saveAndOpen` to `saveQuickNote(...)`.
- In `openQuickNote(forPendingCapture:)`: accept `title, note, tagNames, mode` and pass `openAfterSave: mode == .saveAndOpen` to `commitPendingQuickNote(...)`.
- In `saveQuickNote(for:newTitle:note:tagNames:openAfterSave:)`:
  - Fetch latest & call `repository.updateHighlight(...)` in the outer `do` block (if this throws, show error notice and return without refreshing or opening).
  - If `!trimmedTitle.isEmpty && trimmedTitle != latest.source.title`, wrap `try repository.renameSource(id: latest.source.id, newTitle: trimmedTitle)` in an inner `do/catch` capturing `renameError: Error?`.
  - Call `refreshLibraryState()`.
  - If `openAfterSave`, call `openAndFocusHighlight(id: latest.id)`.
  - If `let renameError`, call `toastController.showNotice(renameError.localizedDescription, isError: true)`.
- In `commitPendingQuickNote(payload:initialSourceTitle:newTitle:note:tagNames:openAfterSave:)`:
  - On success: capture `let saved = try await self.coordinator.commitPendingCapture(...)`, call `self.refreshLibraryState()`, and if `openAfterSave`, call `self.openAndFocusHighlight(id: saved.id)`.
  - On `PendingCaptureCommitError.sourceRenameFailed(let detail, _)`: call `self.refreshLibraryState()`, if `openAfterSave`, call `self.openAndFocusHighlight(id: detail.id)`, and call `self.toastController.showNotice(error.localizedDescription, isError: true)`.
  - On any other error: keep existing behavior (show error notice only; do not refresh or open).

- [ ] **Step 5: Run full test suite and bundle script to verify (GREEN)**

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

- [ ] **Step 6: Commit**

```bash
git add Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift Sources/JustHighlightsUI/AppState.swift Tests/JustHighlightsUITests/QuickNoteSaveAndViewTests.swift
git commit -m "feat(ui): add save-and-view action to quick note panel"
```
