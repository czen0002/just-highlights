# Toast Click to Open Main Window & Focus Newly Saved Highlight Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 2, isolated worktree `.worktrees/feat-toast-click-focus-highlight` on branch `feat/toast-click-focus-highlight`, dual independent subagents per Task using `Model: inherit`, pause after each Task for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Clicking the silent quick-save top-right toast card (outside its `撤销` and `添加批注` buttons) dismisses the toast, opens or brings forward the main window, switches to the newly saved highlight's source view (clearing search, exiting board mode, expanding the right inspector), scrolls the highlight into view, and selects it.

**Architecture:** `ToastPanelController` wraps `ToastSavedView` in a `ZStack` with a full-card native `Button` beneath non-hit-testing text and above-layer `撤销` / `添加批注` buttons, storing active action closures that dismiss once before running. Clicking the card calls `AppState.openAndFocusHighlight(id:)`, which publishes a consumable `HighlightFocusRequest` and invokes `onOpenMainWindow?()`. `MainWindowContentView` consumes `pendingHighlightFocus` in both `.onAppear` and `.onChange` and delegates to `LibraryViewModel.focusHighlight(id:)`, which updates filter/mode/inspector/selection and publishes a consumable `HighlightScrollRequest` handled by `HighlightListView` via `ScrollViewReader`.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSPanel`, `NSHostingView`), GRDB (SQLite), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-13-toast-click-focus-highlight-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy:**
  - Toast card tooltip: `"点击在主窗口中查看该高亮"`
  - Existing toast buttons unchanged: `"撤销"`, `"添加批注"`
  - Focus error banner prefix: `"定位高亮失败："`
- **Behavior invariants:**
  - Clicking `ToastSavedView` outside `撤销` and `添加批注` dismisses the toast, opens/activates the main window, switches `filter` to `.source(detail.source.id)`, clears `searchQuery`, exits `.board` to `.list`, ensures `isInspectorVisible = true` (without focusing any text field), sets `selectedHighlightIDs = [detail.id]`, and scrolls `detail.id` into view.
  - `ToastNoticeView`, `⌥⇧N` (`withNote`) capture flow, `MenuBarView` copy behavior, and `Storage` schema/protocols remain unchanged.
  - Headless unit tests (`NSApp == nil`) must execute `ToastPanelController.showSaved` / `showNotice` safely without instantiating `NSPanel`.

## Review Focus

1. **Toast single-fire & stale-closure safety:** Rapid double-clicking the toast card or invoking `performOpenAction()` after `dismiss()` / `showNotice(...)` must fire `onOpen` at most once and never execute stale closures from an earlier toast. → Pinned in **Task 1** (`silentCaptureToastOpenActionDismissesQueuesFocusAndIsIdempotent`).
2. **Toast button isolation (`撤销` / `添加批注`):** Clicking `撤销` or `添加批注` must never queue `pendingHighlightFocus` or invoke `onOpenMainWindow`. → Pinned in **Task 1** (`silentCaptureToastUndoAndAnnotateDoNotQueueFocusOrOpenWindow`).
3. **Request-ID consumption race (`AppState` and `LibraryViewModel`):** Consuming an outdated request UUID after a newer request has arrived must not clear the newer `pendingHighlightFocus` or `scrollRequest`. → Pinned in **Task 1** (`openAndFocusHighlightQueuesRequestAndConsumeMatchesRequestID`) and **Task 2** (`focusHighlightScrollRequestConsumptionMatchesRequestID`).
4. **Missing highlight or DB error during `focusHighlight(id:)`:** When the highlight was deleted before clicking the toast (or `repository.fetchHighlight(id:)` throws), `focusHighlight(id:)` must return `false` and leave `filter`, `searchQuery`, `viewMode`, `isInspectorVisible`, `selectedHighlightIDs`, and `scrollRequest` untouched (and set `bannerNotice` prefixed with `"定位高亮失败："` on error). → Pinned in **Task 2** (`focusHighlightReturnsFalseWithoutMutatingStateWhenMissingOrFailing`).
5. **Local file status refresh on PDF highlight focus:** Focusing a PDF highlight must trigger `refreshLocalFileStatus(for:)` so the opened right inspector reflects actual local file status rather than `.unknown`. → Pinned in **Task 2** (`focusHighlightFromBoardAndHiddenInspectorSwitchesToSourceSelectsAndRefreshesFileStatus`).

---

## File Structure

```text
Sources/
└── JustHighlightsUI/
    ├── Panels/
    │   ├── ToastPanelController.swift              # Modify: add onOpen callback, active action slots + single-fire helpers, NSApp guard, ZStack full-card Button + ToastCardButtonStyle
    │   └── QuickNotePanelController.swift          # Modify: add guard NSApp != nil else { return } before NSPanel creation so headless tests invoking annotate remain safe
    ├── AppState.swift                              # Modify: add HighlightFocusRequest, pendingHighlightFocus, openAndFocusHighlight(id:), consumePendingHighlightFocus(id:); wire onOpen in silent capture
    ├── ViewModels/
    │   └── LibraryViewModel.swift                  # Modify: add HighlightScrollRequest, scrollRequest, consumeScrollRequest(id:), focusHighlight(id:)
    └── Views/
        ├── MainWindowView.swift                    # Modify: consume pendingHighlightFocus in .onAppear and .onChange(of: appState.pendingHighlightFocus)
        └── HighlightListView.swift                 # Modify: wrap List in ScrollViewReader, add .id(detail.id), handle vm.scrollRequest in .onAppear and .onChange
Tests/
└── JustHighlightsUITests/
    ├── AppStateToastFocusTests.swift               # Create: unit tests for AppState pending focus queue & ToastPanelController action isolation/idempotency
    └── LibraryViewModelAndBoardTests.swift         # Modify: unit tests for LibraryViewModel.focusHighlight(id:) and scrollRequest lifecycle
```

---

### Task 1: Clickable `ToastPanelController` saved card & `AppState` pending focus request

**Files:**
- Modify: `Sources/JustHighlightsUI/Panels/ToastPanelController.swift:33-261`
- Modify: `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift:127-162`
- Modify: `Sources/JustHighlightsUI/AppState.swift:15-42,175-190,211-235`
- Create: `Tests/JustHighlightsUITests/AppStateToastFocusTests.swift`

**Interfaces:**
- Produces:
  - `public struct HighlightFocusRequest: Equatable, Sendable { public let id: UUID; public let highlightID: UUID; public init(id: UUID = UUID(), highlightID: UUID) }`
  - `AppState.pendingHighlightFocus: HighlightFocusRequest?` (`@Published public private(set)`)
  - `AppState.openAndFocusHighlight(id: UUID)` (`public`)
  - `AppState.consumePendingHighlightFocus(id requestID: UUID)` (`public`)
  - `ToastPanelController.showSaved(_ detail: HighlightDetail, onOpen: @escaping () -> Void, onAnnotate: @escaping () -> Void, onUndo: @escaping () -> Void)` (`public`)
  - `ToastPanelController.performOpenAction()` / `performAnnotateAction()` / `performUndoAction()` (`internal`)

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/AppStateToastFocusTests.swift`**

Create `Tests/JustHighlightsUITests/AppStateToastFocusTests.swift` with stubs (matching `AppStateReopenTests.swift`) and three tests:

```swift
import Foundation
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("AppState Toast Focus")
@MainActor
struct AppStateToastFocusTests {
    @Test("openAndFocusHighlight queues request, invokes onOpenMainWindow, and consume matches request ID only")
    func openAndFocusHighlightQueuesRequestAndConsumeMatchesRequestID() throws {
        let (appState, _, cleanup) = try makeAppState()
        defer { cleanup() }

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        let firstID = UUID()
        let secondID = UUID()

        appState.openAndFocusHighlight(id: firstID)
        let firstRequest = try #require(appState.pendingHighlightFocus)
        #expect(firstRequest.highlightID == firstID)
        #expect(openCount == 1)

        // Newer request overwrites older pending request
        appState.openAndFocusHighlight(id: secondID)
        let secondRequest = try #require(appState.pendingHighlightFocus)
        #expect(secondRequest.highlightID == secondID)
        #expect(secondRequest.id != firstRequest.id)
        #expect(openCount == 2)

        // Consuming an outdated request ID must not clear the newer request
        appState.consumePendingHighlightFocus(id: firstRequest.id)
        #expect(appState.pendingHighlightFocus == secondRequest)

        // Consuming the matching request ID clears it
        appState.consumePendingHighlightFocus(id: secondRequest.id)
        #expect(appState.pendingHighlightFocus == nil)
    }

    @Test("silent capture toast open action dismisses toast, queues focus once, and clears stale action on notice")
    func silentCaptureToastOpenActionDismissesQueuesFocusAndIsIdempotent() throws {
        let (appState, repo, cleanup) = try makeAppState()
        defer { cleanup() }

        let src = CapturedSource(
            kind: .pdf,
            title: "Paper A.pdf",
            url: nil,
            filePath: "/tmp/paper-a.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/tmp/paper-a.pdf"
        )
        let detail = try repo.saveCaptured(
            CapturedPayload(quote: "Key finding", source: src, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        appState.handleCaptureEvent(.saved(detail, mode: .silent))
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // First click triggers open + focus
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus?.highlightID == detail.id)
        #expect(openCount == 1)

        // Rapid second click is a safe no-op
        appState.toastController.performOpenAction()
        #expect(openCount == 1)

        // A subsequent notice toast clears any previously registered saved-toast open action
        appState.handleCaptureEvent(.saved(detail, mode: .silent))
        appState.toastController.showNotice("普通提示", isError: false)
        appState.consumePendingHighlightFocus(id: try #require(appState.pendingHighlightFocus).id)
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 1)
    }

    @Test("silent capture toast undo and annotate actions do not queue focus or open main window")
    func silentCaptureToastUndoAndAnnotateDoNotQueueFocusOrOpenWindow() throws {
        let (appState, repo, cleanup) = try makeAppState()
        defer { cleanup() }

        let src = CapturedSource(
            kind: .web,
            title: "Article",
            url: "https://example.com/article",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/article"
        )
        let d1 = try repo.saveCaptured(
            CapturedPayload(quote: "First quote", source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: []
        )
        let d2 = try repo.saveCaptured(
            CapturedPayload(quote: "Second quote", source: src, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )

        var openCount = 0
        appState.onOpenMainWindow = { openCount += 1 }

        appState.handleCaptureEvent(.saved(d1, mode: .silent))
        appState.toastController.performUndoAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // Subsequent open action after undo dismissal is a no-op
        appState.toastController.performOpenAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)

        // Annotate action also does not open main window or queue focus
        appState.handleCaptureEvent(.saved(d2, mode: .silent))
        appState.toastController.performAnnotateAction()
        #expect(appState.pendingHighlightFocus == nil)
        #expect(openCount == 0)
    }
}
```
(Include a private `makeAppState()` helper returning `(AppState, SQLiteHighlightRepository, () -> Void)` and file-private stub types matching `AppStateReopenTests.swift`.)

- [ ] **Step 2: Run the new tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter AppStateToastFocusTests`
Expected: FAIL to compile (`openAndFocusHighlight`, `pendingHighlightFocus`, `consumePendingHighlightFocus`, `performOpenAction`, etc. do not exist).

- [ ] **Step 3: Implement `ToastPanelController` click handling and `AppState` pending focus request**

1. **`Sources/JustHighlightsUI/Panels/ToastPanelController.swift`**:
   - Add private action slots: `activeOpenAction: (() -> Void)?`, `activeAnnotateAction: (() -> Void)?`, `activeUndoAction: (() -> Void)?`.
   - Update `showSaved(_ detail: HighlightDetail, onOpen: @escaping () -> Void, onAnnotate: @escaping () -> Void, onUndo: @escaping () -> Void)`:
     - Store `activeOpenAction = onOpen`, `activeAnnotateAction = onAnnotate`, `activeUndoAction = onUndo` (after clearing old slots before `present`).
     - Pass `{ [weak self] in self?.performOpenAction() }`, `{ [weak self] in self?.performAnnotateAction() }`, `{ [weak self] in self?.performUndoAction() }` into `ToastSavedView`.
   - In `showNotice(_:isError:)`, clear all three active action slots before presenting.
   - In `dismiss()`, clear all three active action slots alongside `dismissTask`, `currentToken`, `isHovered`, and `panel`.
   - Add `internal func performOpenAction()`, `internal func performAnnotateAction()`, `internal func performUndoAction()`: each grabs its closure via `guard let action = ... else { return }`, calls `dismiss()`, then executes `action()`.
   - In `present(rootView:token:)`: reset `dismissTask`, `currentToken`, `isHovered`, then `guard NSApp != nil else { return }` before creating `FirstMouseHostingView` / `NonActivatingToastPanel` and scheduling auto-dismiss.
   - Update `ToastSavedView` to accept `onOpen: () -> Void` and use a `ZStack`:
     - Base layer: `Button(action: onOpen) { Color.clear }` styled with a private `ToastCardButtonStyle` rendering the 12pt-radius `.regularMaterial` background and stroke border (`0.12` default, `0.24` hovered, subtle fill/opacity press state), with `.help("点击在主窗口中查看该高亮")`.
     - Foreground layer: original `VStack(alignment: .leading, spacing: 8)` with `.padding(12)` and `.frame(width: 344, alignment: .leading)` (NO `.contentShape` on the `VStack` so non-button area hits pass through), with `.allowsHitTesting(false)` on the top quote/source `HStack`, while `Button("撤销", action: onUndo)` and `Button("添加批注", action: onAnnotate)` remain hit-testable above the card button.
     - Outer `ZStack` keeps `.frame(width: 344)` and `.onHover(perform: onHoverChanged)`.
   - **`Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`**:
     - In `present(for:availableTags:onSave:)`, add `guard NSApp != nil else { return }` right after `didFinish = false` (before `ensurePanel()`), matching `AppState.presentOnboarding()`, so headless unit tests invoking `performAnnotateAction()` never touch AppKit windows.
2. **`Sources/JustHighlightsUI/AppState.swift`**:
   - Define `public struct HighlightFocusRequest: Equatable, Sendable` with `public let id: UUID`, `public let highlightID: UUID`, `public init(id: UUID = UUID(), highlightID: UUID)`.
   - Add `@Published public private(set) var pendingHighlightFocus: HighlightFocusRequest?`.
   - Add `public func openAndFocusHighlight(id: UUID)` (sets `pendingHighlightFocus = HighlightFocusRequest(highlightID: id)` and calls `onOpenMainWindow?()`).
   - Add `public func consumePendingHighlightFocus(id requestID: UUID)` (clears `pendingHighlightFocus = nil` only when `pendingHighlightFocus?.id == requestID`).
   - In `handleCaptureEvent(.saved(let detail, mode: .silent))`, pass `onOpen: { [weak self] in self?.openAndFocusHighlight(id: detail.id) }` to `toastController.showSaved(...)`.

- [ ] **Step 4: Run full test suite to verify Task 1 passes with 0 project warnings (GREEN)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete`
Expected: All tests PASS (including all 3 tests in `AppStateToastFocusTests`) with 0 Swift compiler warnings in `Sources/` and `Tests/`.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/JustHighlightsUI/Panels/ToastPanelController.swift \
  Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift \
  Sources/JustHighlightsUI/AppState.swift \
  Tests/JustHighlightsUITests/AppStateToastFocusTests.swift
git commit -m "feat(ui): make silent save toast clickable and queue focus request in AppState"
```

---

### Task 2: Add `LibraryViewModel.focusHighlight(id:)` and wire `MainWindowView` + `HighlightListView` scrolling

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:8-60,190-235`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:44-75`
- Modify: `Sources/JustHighlightsUI/Views/HighlightListView.swift:17-65`
- Test: `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift:580-717`

**Interfaces:**
- Consumes:
  - `HighlightFocusRequest`, `AppState.pendingHighlightFocus`, `AppState.consumePendingHighlightFocus(id:)` (from Task 1)
- Produces:
  - `public struct HighlightScrollRequest: Equatable, Sendable { public let id: UUID; public let highlightID: UUID; public init(id: UUID = UUID(), highlightID: UUID) }`
  - `LibraryViewModel.scrollRequest: HighlightScrollRequest?` (`@Published public private(set)`)
  - `LibraryViewModel.consumeScrollRequest(id requestID: UUID)` (`public`)
  - `LibraryViewModel.focusHighlight(id: UUID) -> Bool` (`@discardableResult`, `public`)

- [ ] **Step 1: Write failing ViewModel tests in `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**

Add a file-private `FailingFetchHighlightRepository` test double (wrapping an inner `HighlightRepository`, throwing a `LocalizedError` on `fetchHighlight(id:)`) and four tests in `LibraryViewModelAndBoardTests`:

```swift
    @Test("focusHighlight always switches to target source, clears search, selects highlight, and requests scroll")
    func focusHighlightSwitchesFromAllOtherSourceTagAndSearch() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(kind: .web, title: "Source A", url: "https://a.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://a.example.com")
        let sourceB = CapturedSource(kind: .web, title: "Source B", url: "https://b.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://b.example.com")

        let a1 = try repo.saveCaptured(CapturedPayload(quote: "Alpha quote", source: sourceA, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let b1 = try repo.saveCaptured(CapturedPayload(quote: "Beta quote", source: sourceB, capturedAt: Date(timeIntervalSince1970: 20)), note: "note", tagNames: ["reading"])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        // Starting from another source (Source B) + active search query
        vm.filter = .source(b1.source.id)
        vm.searchQuery = "Beta"
        vm.reload()
        vm.selectedHighlightIDs = [b1.id]

        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.searchQuery.isEmpty)
        #expect(vm.viewMode == .list)
        #expect(vm.isInspectorVisible == true)
        #expect(vm.selectedHighlightIDs == [a1.id])
        #expect(vm.primarySelectedHighlight?.id == a1.id)
        #expect(vm.scrollRequest?.highlightID == a1.id)

        // Starting from a tag filter that excludes a1
        let tagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "reading" })?.id)
        vm.filter = .tag(tagID)
        vm.reload()
        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.selectedHighlightIDs == [a1.id])

        // Starting from .all also switches to a1's source
        vm.filter = .all
        vm.reload()
        #expect(vm.focusHighlight(id: a1.id) == true)
        #expect(vm.filter == .source(a1.source.id))
        #expect(vm.selectedHighlightIDs == [a1.id])
    }

    @Test("focusHighlight exits board mode, forces inspector visible, and refreshes PDF local file status")
    func focusHighlightFromBoardAndHiddenInspectorSwitchesToSourceSelectsAndRefreshesFileStatus() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let missingPDFPath = "/tmp/justhighlights-nonexistent-\(UUID().uuidString).pdf"
        let pdfSource = CapturedSource(kind: .pdf, title: "Paper.pdf", url: nil, filePath: missingPDFPath, appName: "Preview", appBundleID: "preview", canonicalKey: "file:\(missingPDFPath)")

        let saved = try repo.saveCaptured(CapturedPayload(quote: "PDF quote", source: pdfSource, capturedAt: Date(timeIntervalSince1970: 50)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.isInspectorVisible = false
        vm.toggleBoardMode()
        #expect(vm.viewMode == .board)
        #expect(vm.isInspectorVisible == false)

        #expect(vm.focusHighlight(id: saved.id) == true)
        #expect(vm.viewMode == .list)
        #expect(vm.isInspectorVisible == true)
        #expect(vm.filter == .source(saved.source.id))
        #expect(vm.selectedHighlightIDs == [saved.id])
        #expect(vm.localFileStatus(for: saved.source.id) == .missing(lastKnownPath: missingPDFPath))
        #expect(vm.scrollRequest?.highlightID == saved.id)
    }

    @Test("consumeScrollRequest only clears matching scroll request ID")
    func focusHighlightScrollRequestConsumptionMatchesRequestID() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .app, title: "Notes", url: nil, filePath: nil, appName: "Notes", appBundleID: "notes", canonicalKey: "app:notes:Notes")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "One", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Two", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        #expect(vm.focusHighlight(id: h1.id) == true)
        let firstScroll = try #require(vm.scrollRequest)
        #expect(firstScroll.highlightID == h1.id)

        #expect(vm.focusHighlight(id: h2.id) == true)
        let secondScroll = try #require(vm.scrollRequest)
        #expect(secondScroll.highlightID == h2.id)
        #expect(secondScroll.id != firstScroll.id)

        vm.consumeScrollRequest(id: firstScroll.id)
        #expect(vm.scrollRequest == secondScroll)

        vm.consumeScrollRequest(id: secondScroll.id)
        #expect(vm.scrollRequest == nil)
    }

    @Test("focusHighlight returns false and preserves view state when highlight is missing or repository throws")
    func focusHighlightReturnsFalseWithoutMutatingStateWhenMissingOrFailing() throws {
        let inner = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(kind: .web, title: "Site", url: "https://site.example.com", filePath: nil, appName: "Safari", appBundleID: "safari", canonicalKey: "web:https://site.example.com")
        let existing = try inner.saveCaptured(CapturedPayload(quote: "Surviving", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: inner)
        vm.filter = .unannotated
        vm.searchQuery = "Surviving"
        vm.isInspectorVisible = false
        vm.reload()
        vm.selectedHighlightIDs = [existing.id]

        #expect(vm.focusHighlight(id: UUID()) == false)
        #expect(vm.filter == .unannotated)
        #expect(vm.searchQuery == "Surviving")
        #expect(vm.isInspectorVisible == false)
        #expect(vm.selectedHighlightIDs == [existing.id])
        #expect(vm.scrollRequest == nil)
        #expect(vm.bannerNotice == nil)

        let failingVM = LibraryViewModel(repository: FailingFetchHighlightRepository(inner: inner))
        failingVM.filter = .unannotated
        failingVM.searchQuery = "Surviving"
        failingVM.isInspectorVisible = false
        failingVM.reload()
        failingVM.selectedHighlightIDs = [existing.id]

        #expect(failingVM.focusHighlight(id: existing.id) == false)
        #expect(failingVM.filter == .unannotated)
        #expect(failingVM.searchQuery == "Surviving")
        #expect(failingVM.isInspectorVisible == false)
        #expect(failingVM.selectedHighlightIDs == [existing.id])
        #expect(failingVM.scrollRequest == nil)
        #expect(failingVM.bannerNotice?.hasPrefix("定位高亮失败：") == true)
    }
```

- [ ] **Step 2: Run the new tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter focusHighlight`
Expected: FAIL to compile (`focusHighlight(id:)`, `scrollRequest`, `consumeScrollRequest(id:)` do not exist).

- [ ] **Step 3: Implement `LibraryViewModel.focusHighlight(id:)` and wire `MainWindowView` + `HighlightListView`**

1. **`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`**:
   - Define `public struct HighlightScrollRequest: Equatable, Sendable` with `public let id: UUID`, `public let highlightID: UUID`, `public init(id: UUID = UUID(), highlightID: UUID)`.
   - Add `@Published public private(set) var scrollRequest: HighlightScrollRequest?`.
   - Add `public func consumeScrollRequest(id requestID: UUID)` (clears `scrollRequest = nil` only when `scrollRequest?.id == requestID`).
   - Add `@discardableResult public func focusHighlight(id: UUID) -> Bool`:
     - In `do`:
       - `guard let detail = try repository.fetchHighlight(id: id) else { return false }`
       - `if viewMode == .board { toggleBoardMode() }`
       - `isInspectorVisible = true`
       - `searchQuery = ""`
       - `filter = .source(detail.source.id)`
       - `reload()`
       - `guard highlights.contains(where: { $0.id == detail.id }) else { return false }`
       - `selectedHighlightIDs = [detail.id]`
       - Refresh local file status if `detail.source.kind == .pdf` or `!(detail.source.filePath ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`.
       - `scrollRequest = HighlightScrollRequest(highlightID: detail.id)`
       - `return true`
     - In `catch`:
       - `bannerNotice = "定位高亮失败：\(error.localizedDescription)"`
       - `return false`
2. **`Sources/JustHighlightsUI/Views/MainWindowView.swift`**:
   - Add `private func applyPendingHighlightFocusIfNeeded()` in `MainWindowContentView`:
     - Reads `guard let request = appState.pendingHighlightFocus else { return }`, calls `appState.consumePendingHighlightFocus(id: request.id)`, then `_ = vm.focusHighlight(id: request.highlightID)`.
   - In `.onAppear`: call `vm.reload()`, then `applyPendingHighlightFocusIfNeeded()`, then `forwardBannerNoticeIfNeeded(vm.bannerNotice)`.
   - Add `.onChange(of: appState.pendingHighlightFocus) { _, _ in applyPendingHighlightFocusIfNeeded() }`.
3. **`Sources/JustHighlightsUI/Views/HighlightListView.swift`**:
   - Wrap the `List(vm.highlights, selection: $vm.selectedHighlightIDs) { ... }` branch inside `ScrollViewReader { scrollProxy in ... }`.
   - Add `.id(detail.id)` alongside `.tag(detail.id)` on `HighlightListCardView`.
   - Attach `.onAppear { handlePendingScrollIfNeeded(using: scrollProxy) }` and `.onChange(of: vm.scrollRequest) { _, _ in handlePendingScrollIfNeeded(using: scrollProxy) }` to the `List`.
   - Implement `private func handlePendingScrollIfNeeded(using scrollProxy: ScrollViewProxy)`:
     - Reads `guard let request = vm.scrollRequest else { return }`, consumes it via `vm.consumeScrollRequest(id: request.id)`.
     - Checks `vm.highlights.contains(where: { $0.id == request.highlightID })`, then schedules `DispatchQueue.main.async { scrollProxy.scrollTo(request.highlightID, anchor: .center) }`.

- [ ] **Step 4: Run full test suite (0 warnings) and bundle app (GREEN)**

Run:
1. `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` → Expected: all tests PASS with 0 Swift compiler warnings in `Sources/` and `Tests/`.
2. `./scripts/bundle-app.sh` → Expected: exits 0 and builds `build/JustHighlights.app`.

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift \
  Sources/JustHighlightsUI/Views/MainWindowView.swift \
  Sources/JustHighlightsUI/Views/HighlightListView.swift \
  Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift
git commit -m "feat(ui): focus, select, and scroll to newly saved highlight in main window"
```
