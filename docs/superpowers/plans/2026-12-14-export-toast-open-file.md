# Export Markdown Toast Click to Open File Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 2, isolated worktree `.worktrees/feat-export-toast-open-file` on branch `feat/export-toast-open-file`, dual independent subagents per Task using `Model: inherit`, pause after each Task for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Clicking the top-right Markdown export success toast dismisses the toast and opens the exported `.md` file in the macOS system default Markdown application (for single-source export or 1-file batch export) or opens the destination folder in Finder (for multi-file batch export).

**Architecture:** `ToastPanelController.showNotice` is extended with backward-compatible optional `subtitle`, `autoDismissDuration`, and `onTap` parameters, reusing `ToastCardButtonStyle` and single-fire `performOpenAction()` for clickable notices while keeping non-clickable notices visually identical. `LibraryViewModel` introduces `ExportOpenTarget` and `LibraryBannerNotice` (with `bannerNotice: String?` preserved as a compatible computed property) so single-file and multi-file export results carry structured subtitle, 3.5-second duration, and open target metadata. `MainWindowContentView` observes `vm.pendingNotice`, consumes it by `id`, and forwards it to `ToastPanelController` wired to `vm.openExportedTarget(_:)`.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSPanel`, `NSHostingView`, `NSWorkspace`), GRDB (SQLite), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-14-export-toast-open-file-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy & visual rules:**
  - Single-source export title: `"已导出 \(fileURL.lastPathComponent)"`, subtitle: `"点击打开文件"`
  - Batch export (1 file) title: `"已导出 1 个 Markdown 文件"`, subtitle: `"点击打开文件"`
  - Batch export (N ≥ 2 files) title: `"已导出 \(exportedURLs.count) 个 Markdown 文件"`, subtitle: `"点击打开文件夹"`
  - Empty batch export notice: `"当前没有可导出的来源"` (non-clickable, `isError: true`, default 2.5s)
  - Export failure notice prefix: `"导出失败："` (non-clickable, `isError: true`, default 2.5s)
  - Missing exported file error notice: `"无法打开导出文件：文件不存在"`
  - Missing exported directory error notice: `"无法打开导出文件夹：文件夹不存在"`
  - Clickable export toast displays the 11pt `.secondary` subtitle below the main message with **no right-side arrow icon**.
- **Timing & behavior invariants:**
  - `ToastPanelController.autoDismissDuration = 2.5` (unchanged); `ToastPanelController.exportNoticeAutoDismissDuration = 3.5`.
  - Hovering a 3.5s export toast pauses auto-dismiss and brightens the card border (`0.12` → `0.24`); leaving hover restarts the 3.5s countdown.
  - Clicking an export toast dismisses it once before invoking `onOpenURL(url)` (`NSWorkspace.shared.open(url)` in production).
  - Non-export notices, `ToastSavedView`, `ExportService`, and `Storage` schema/protocols remain unchanged.
  - Headless unit tests (`NSApp == nil`) must run `ToastPanelController.showNotice` / `showSaved` safely while still updating `activeAutoDismissDuration` and active action slots.

## Review Focus

1. **Clickable notice single-fire & stale-closure safety:** Rapid double-clicking, clicking after `dismiss()`, or clicking after a subsequent non-clickable notice must invoke `onTap` at most once and never fire stale export closures. → Pinned in **Task 1** (`clickableNoticeTriggersOnceAndClearsOnDismissOrOverwrite`).
2. **Auto-dismiss duration isolation across toasts:** Showing a 3.5s clickable export notice followed by a plain notice or `showSaved` must reset `activeAutoDismissDuration` back to `2.5s` rather than leaking `3.5s`. → Pinned in **Task 1** (`autoDismissDurationResetsToDefaultOnPlainNoticeAndSavedToast`).
3. **Batch export 1-file vs multi-file vs 0-file & error branching:** Exporting 1 source via `exportAllSources` must open `.file(exportedURL)` (`"点击打开文件"`), exporting ≥2 sources must open `.directory(directoryURL)` (`"点击打开文件夹"`), and exporting 0 sources or failing must leave `openTarget == nil`, `subtitle == nil`, `isError == true`, `autoDismissDuration == nil`. → Pinned in **Task 2** (`exportAllSourcesTargetsFileForSingleDirectoryForMultipleAndNoneForEmpty`).
4. **Deleted file/directory & path-kind mismatch guard:** Invoking `openExportedTarget` when the file or folder was removed (or when `.file` points to a directory / `.directory` points to a file) must return `false`, skip `onOpenURL`, and emit the exact missing-file/folder error notice. → Pinned in **Task 2** (`openExportedTargetRejectsMissingOrMismatchedTargetsWithErrorNotice`).
5. **Consecutive identical export filenames & ID-matched consumption:** Overwriting the same `.md` file twice produces distinct `LibraryBannerNotice.id` values, and `consumePendingNotice(id:)` with an outdated ID must not clear a newer pending notice; full forwarding via `MainWindowContentView.forwardNotice` invokes `onOpenURL` with the exported target on `performOpenAction()`. → Pinned in **Task 2** (`pendingNoticeConsumeMatchesIDAndForwardingOpensExportedFileOnce`).

---

## File Structure

```text
Sources/
└── JustHighlightsUI/
    ├── Panels/
    │   └── ToastPanelController.swift              # Modify: add exportNoticeAutoDismissDuration (3.5s), activeAutoDismissDuration, optional subtitle/autoDismissDuration/onTap on showNotice, clickable ZStack ToastNoticeView (no arrow)
    ├── ViewModels/
    │   └── LibraryViewModel.swift                  # Modify: add ExportOpenTarget, LibraryBannerNotice, pendingNotice, consumePendingNotice(id:), openExportedTarget(_:); keep bannerNotice compatible; emit structured export notices
    └── Views/
        └── MainWindowView.swift                    # Modify: observe vm.pendingNotice, add internal static forwardNotice(_:to:onOpenTarget:) helper, keep isErrorNotice(_:) compatible
Tests/
└── JustHighlightsUITests/
    └── ExportToastOpenTests.swift                  # Create: unit tests for ToastPanelController clickable notice/duration (Task 1) and LibraryViewModel + MainWindowView export notice/open flow (Task 2)
```

---

### Task 1: Extend `ToastPanelController` with clickable notice, subtitle, and 3.5s duration support

**Files:**
- Modify: `Sources/JustHighlightsUI/Panels/ToastPanelController.swift:34-214,308-337`
- Create: `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`

**Interfaces:**
- Produces:
  - `ToastPanelController.exportNoticeAutoDismissDuration: TimeInterval` (`public static let`, value `3.5`)
  - `ToastPanelController.activeAutoDismissDuration: TimeInterval` (`internal private(set)`)
  - `ToastPanelController.showNotice(_ message: String, isError: Bool, subtitle: String? = nil, autoDismissDuration: TimeInterval? = nil, onTap: (() -> Void)? = nil)` (`public`)
  - `ToastPanelController.performOpenAction()` (`internal`, reused for clickable notice `onTap`)

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`**

Create `Tests/JustHighlightsUITests/ExportToastOpenTests.swift` covering clickable notice single-fire, `dismiss()`/overwrite clearing, non-clickable no-op, and `activeAutoDismissDuration` tracking/reset:

```swift
import CoreModel
import Foundation
import Testing
@testable import JustHighlightsUI

@Suite("Export Toast Open")
@MainActor
struct ExportToastOpenTests {
    @Test("clickable notice uses custom duration, triggers onTap once, and clears on dismiss or overwrite")
    func clickableNoticeTriggersOnceAndClearsOnDismissOrOverwrite() {
        let controller = ToastPanelController()
        var tapCount = 0

        controller.showNotice(
            "已导出 Book.md",
            isError: false,
            subtitle: "点击打开文件",
            autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
            onTap: { tapCount += 1 }
        )

        #expect(ToastPanelController.exportNoticeAutoDismissDuration == 3.5)
        #expect(controller.activeAutoDismissDuration == 3.5)

        // First click triggers once and dismisses
        controller.performOpenAction()
        #expect(tapCount == 1)

        // Rapid second click is a safe no-op
        controller.performOpenAction()
        #expect(tapCount == 1)

        // Explicit dismiss clears pending onTap
        controller.showNotice(
            "已导出 Book.md",
            isError: false,
            subtitle: "点击打开文件",
            autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
            onTap: { tapCount += 1 }
        )
        controller.dismiss()
        controller.performOpenAction()
        #expect(tapCount == 1)

        // Subsequent plain notice clears previous onTap
        controller.showNotice(
            "已导出 Book.md",
            isError: false,
            subtitle: "点击打开文件",
            autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
            onTap: { tapCount += 1 }
        )
        controller.showNotice("普通提示", isError: false)
        controller.performOpenAction()
        #expect(tapCount == 1)
    }

    @Test("activeAutoDismissDuration resets to default 2.5s on plain notice and saved toast")
    func autoDismissDurationResetsToDefaultOnPlainNoticeAndSavedToast() {
        let controller = ToastPanelController()

        controller.showNotice(
            "已导出 Book.md",
            isError: false,
            subtitle: "点击打开文件",
            autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
            onTap: {}
        )
        #expect(controller.activeAutoDismissDuration == 3.5)

        controller.showNotice("普通提示", isError: false)
        #expect(controller.activeAutoDismissDuration == ToastPanelController.autoDismissDuration)
        #expect(controller.activeAutoDismissDuration == 2.5)

        controller.showNotice(
            "已导出 2 个 Markdown 文件",
            isError: false,
            subtitle: "点击打开文件夹",
            autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration,
            onTap: {}
        )
        #expect(controller.activeAutoDismissDuration == 3.5)

        let source = Source(
            id: UUID(),
            kind: .web,
            title: "Article",
            url: "https://example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com",
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: 1)
        )
        let highlight = Highlight(
            id: UUID(),
            sourceID: source.id,
            quote: "Quote",
            note: "",
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: 1)
        )
        let detail = HighlightDetail(highlight: highlight, source: source, tags: [])

        controller.showSaved(detail, onOpen: {}, onAnnotate: {}, onUndo: {})
        #expect(controller.activeAutoDismissDuration == ToastPanelController.autoDismissDuration)
        #expect(controller.activeAutoDismissDuration == 2.5)
    }
}
```

- [ ] **Step 2: Run the new tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter ExportToastOpenTests`
Expected: FAIL to compile (`exportNoticeAutoDismissDuration`, `activeAutoDismissDuration`, and extended `showNotice` parameters do not exist).

- [ ] **Step 3: Implement clickable notice, subtitle, and custom auto-dismiss duration in `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`**

1. Add `public static let exportNoticeAutoDismissDuration: TimeInterval = 3.5` alongside `autoDismissDuration`.
2. Add `internal private(set) var activeAutoDismissDuration: TimeInterval = ToastPanelController.autoDismissDuration`.
3. Update `showSaved(...)` to call `present(rootView: content, token: token, autoDismissDuration: Self.autoDismissDuration)`.
4. Extend `showNotice` with default-valued parameters:
   ```swift
   public func showNotice(
       _ message: String,
       isError: Bool,
       subtitle: String? = nil,
       autoDismissDuration: TimeInterval? = nil,
       onTap: (() -> Void)? = nil
   )
   ```
   - Call `clearActiveActions()`.
   - If `let onTap`, store `activeOpenAction = onTap`.
   - Compute `let resolvedDuration = autoDismissDuration ?? Self.autoDismissDuration`.
   - Build `ToastNoticeView` passing `message`, `subtitle`, `isError`, `onTap: onTap != nil ? { [weak self] in self?.performOpenAction() } : nil`, and `onHoverChanged`.
   - Call `present(rootView: content, token: token, autoDismissDuration: resolvedDuration)`.
5. Update `present<Content: View>(rootView: Content, token: UUID, autoDismissDuration: TimeInterval)`:
   - Set `activeAutoDismissDuration = autoDismissDuration` BEFORE `guard NSApp != nil else { return }`.
   - Update `scheduleAutoDismiss(for: token)` to sleep for `activeAutoDismissDuration` so hover-exit restarts with the active toast's duration (3.5s for export, 2.5s for others).
6. Update `ToastNoticeView`:
   - Parameters: `message: String`, `subtitle: String?`, `isError: Bool`, `onTap: (() -> Void)?`, `onHoverChanged: (Bool) -> Void`.
   - Add `@State private var isHovered = false`.
   - Content row (`HStack(spacing: 10)`):
     - Status `Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")` (15pt, `isError ? Color.orange : Color.accentColor`).
     - `VStack(alignment: .leading, spacing: 2)`:
       - `Text(message)` (13pt `.medium`, `.primary`, `lineLimit(2)`, `.multilineTextAlignment(.leading)`).
       - If `let subtitle, !subtitle.isEmpty`: `Text(subtitle)` (11pt, `.secondary`, `lineLimit(1)`, `.truncationMode(.tail)`).
     - `Spacer(minLength: 0)` — **no right-side arrow icon**.
     - `.padding(.horizontal, 14)`, `.padding(.vertical, 12)`, `.frame(width: 344, alignment: .leading)`.
   - When `let onTap` is non-nil: render a `ZStack` (matching `ToastSavedView` so `NSHostingView.fittingSize` measures exact content height):
     - Base layer: `Button(action: onTap) { Color.clear }` with `.buttonStyle(ToastCardButtonStyle(isHovered: isHovered))` and `.help(subtitle ?? message)`.
     - Foreground layer: content row with `.fixedSize(horizontal: false, vertical: true)` and `.allowsHitTesting(false)`.
     - Outer `ZStack`: `.frame(width: 344)` and `.onHover { hovering in isHovered = hovering; onHoverChanged(hovering) }`.
   - When `onTap == nil`: render the static content row with `.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))`, `.overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))`, and `.onHover(perform: onHoverChanged)`.

- [ ] **Step 4: Run full test suite to verify Task 1 passes with 0 project warnings (GREEN)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete`
Expected: All tests PASS (including `ExportToastOpenTests` and `AppStateToastFocusTests`) with 0 Swift compiler warnings in `Sources/` and `Tests/`.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/JustHighlightsUI/Panels/ToastPanelController.swift \
  Tests/JustHighlightsUITests/ExportToastOpenTests.swift
git commit -m "feat(ui): support clickable notices with subtitle and custom duration in ToastPanelController"
```

---

### Task 2: Add `ExportOpenTarget` / `LibraryBannerNotice` in `LibraryViewModel` and wire `MainWindowView`

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:13-30,60-70,275-285,555-585`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:45-86`
- Modify: `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`

**Interfaces:**
- Consumes (from Task 1):
  - `ToastPanelController.exportNoticeAutoDismissDuration` (`3.5`)
  - `ToastPanelController.showNotice(_:isError:subtitle:autoDismissDuration:onTap:)`
  - `ToastPanelController.performOpenAction()`
  - `ToastPanelController.activeAutoDismissDuration`
- Produces:
  - `public enum ExportOpenTarget: Equatable, Sendable { case file(URL); case directory(URL); public var url: URL }`
  - `public struct LibraryBannerNotice: Equatable, Sendable { public let id: UUID; public let message: String; public let subtitle: String?; public let isError: Bool; public let autoDismissDuration: TimeInterval?; public let openTarget: ExportOpenTarget?; public init(id: UUID = UUID(), message: String, subtitle: String? = nil, isError: Bool, autoDismissDuration: TimeInterval? = nil, openTarget: ExportOpenTarget? = nil) }`
  - `LibraryViewModel.pendingNotice: LibraryBannerNotice?` (`@Published public private(set)`)
  - `LibraryViewModel.bannerNotice: String?` (`public var`, backed by `pendingNotice`)
  - `LibraryViewModel.consumePendingNotice(id noticeID: UUID)` (`public`)
  - `LibraryViewModel.openExportedTarget(_ target: ExportOpenTarget) -> Bool` (`@discardableResult`, `public`)
  - `MainWindowContentView.forwardNotice(_ notice: LibraryBannerNotice, to toastController: ToastPanelController, onOpenTarget: @escaping @MainActor (ExportOpenTarget) -> Void)` (`internal static`)

- [ ] **Step 1: Add failing ViewModel & forwarding tests to `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`**

Import `Storage` in `Tests/JustHighlightsUITests/ExportToastOpenTests.swift` and add four tests to `ExportToastOpenTests`:

```swift
    @Test("exportSource emits clickable file notice with 3.5s duration and opens exported md file")
    func exportSourceEmitsClickableFileNoticeAndOpensFile() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "Swift Guide",
            url: "https://swift.org/guide",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://swift.org/guide"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(quote: "Value semantics", source: source, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        var openedURLs: [URL] = []
        let vm = LibraryViewModel(repository: repo, onOpenURL: { openedURLs.append($0) })
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-export-toast-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("Swift Guide.md", isDirectory: false)
        vm.exportSource(saved.source.id, to: targetFile)

        let notice = try #require(vm.pendingNotice)
        #expect(notice.message == "已导出 Swift Guide.md")
        #expect(vm.bannerNotice == "已导出 Swift Guide.md")
        #expect(notice.subtitle == "点击打开文件")
        #expect(notice.isError == false)
        #expect(notice.autoDismissDuration == ToastPanelController.exportNoticeAutoDismissDuration)
        #expect(notice.openTarget == .file(targetFile))

        #expect(vm.openExportedTarget(.file(targetFile)) == true)
        #expect(openedURLs == [targetFile])
    }

    @Test("exportAllSources targets file when 1 source, directory when multiple, and non-clickable error when empty or failing")
    func exportAllSourcesTargetsFileForSingleDirectoryForMultipleAndNoneForEmpty() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        var openedURLs: [URL] = []
        let vm = LibraryViewModel(repository: repo, onOpenURL: { openedURLs.append($0) })

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-export-all-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // 0 sources
        let emptyDir = tempRoot.appendingPathComponent("empty", isDirectory: true)
        vm.exportAllSources(to: emptyDir)
        let emptyNotice = try #require(vm.pendingNotice)
        #expect(emptyNotice.message == "当前没有可导出的来源")
        #expect(emptyNotice.subtitle == nil)
        #expect(emptyNotice.isError == true)
        #expect(emptyNotice.autoDismissDuration == nil)
        #expect(emptyNotice.openTarget == nil)

        // 1 source
        let s1 = CapturedSource(
            kind: .web,
            title: "Only One",
            url: "https://example.com/1",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/1"
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "",
            tagNames: []
        )

        let singleDir = tempRoot.appendingPathComponent("single", isDirectory: true)
        vm.exportAllSources(to: singleDir)
        let singleNotice = try #require(vm.pendingNotice)
        let expectedSingleFile = singleDir.appendingPathComponent("Only One.md", isDirectory: false)
        #expect(singleNotice.message == "已导出 1 个 Markdown 文件")
        #expect(singleNotice.subtitle == "点击打开文件")
        #expect(singleNotice.isError == false)
        #expect(singleNotice.autoDismissDuration == 3.5)
        #expect(singleNotice.openTarget == .file(expectedSingleFile))
        #expect(vm.openExportedTarget(try #require(singleNotice.openTarget)) == true)
        #expect(openedURLs == [expectedSingleFile])

        // 2 sources
        let s2 = CapturedSource(
            kind: .web,
            title: "Second Source",
            url: "https://example.com/2",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/2"
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Second", source: s2, capturedAt: Date(timeIntervalSince1970: 20)),
            note: "",
            tagNames: []
        )

        let multiDir = tempRoot.appendingPathComponent("multi", isDirectory: true)
        vm.exportAllSources(to: multiDir)
        let multiNotice = try #require(vm.pendingNotice)
        #expect(multiNotice.message == "已导出 2 个 Markdown 文件")
        #expect(multiNotice.subtitle == "点击打开文件夹")
        #expect(multiNotice.isError == false)
        #expect(multiNotice.autoDismissDuration == 3.5)
        #expect(multiNotice.openTarget == .directory(multiDir))
        #expect(vm.openExportedTarget(try #require(multiNotice.openTarget)) == true)
        #expect(openedURLs == [expectedSingleFile, multiDir])

        // Failure case (unknown source ID)
        vm.exportSource(UUID(), to: tempRoot.appendingPathComponent("missing.md", isDirectory: false))
        let failureNotice = try #require(vm.pendingNotice)
        #expect(failureNotice.message.hasPrefix("导出失败："))
        #expect(failureNotice.subtitle == nil)
        #expect(failureNotice.isError == true)
        #expect(failureNotice.autoDismissDuration == nil)
        #expect(failureNotice.openTarget == nil)
    }

    @Test("openExportedTarget rejects missing or mismatched file and directory targets with error notice")
    func openExportedTargetRejectsMissingOrMismatchedTargetsWithErrorNotice() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        var openedURLs: [URL] = []
        let vm = LibraryViewModel(repository: repo, onOpenURL: { openedURLs.append($0) })

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-missing-target-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let existingFile = tempRoot.appendingPathComponent("note.md", isDirectory: false)
        try "# Note".write(to: existingFile, atomically: true, encoding: .utf8)

        let missingFile = tempRoot.appendingPathComponent("deleted.md", isDirectory: false)
        #expect(vm.openExportedTarget(.file(missingFile)) == false)
        #expect(openedURLs.isEmpty)
        #expect(vm.pendingNotice?.message == "无法打开导出文件：文件不存在")
        #expect(vm.pendingNotice?.isError == true)
        #expect(vm.pendingNotice?.openTarget == nil)

        // Passing a directory as .file must fail cleanly
        #expect(vm.openExportedTarget(.file(tempRoot)) == false)
        #expect(openedURLs.isEmpty)
        #expect(vm.pendingNotice?.message == "无法打开导出文件：文件不存在")

        let missingDir = tempRoot.appendingPathComponent("deleted-dir", isDirectory: true)
        #expect(vm.openExportedTarget(.directory(missingDir)) == false)
        #expect(openedURLs.isEmpty)
        #expect(vm.pendingNotice?.message == "无法打开导出文件夹：文件夹不存在")
        #expect(vm.pendingNotice?.isError == true)
        #expect(vm.pendingNotice?.openTarget == nil)

        // Passing a file as .directory must fail cleanly
        #expect(vm.openExportedTarget(.directory(existingFile)) == false)
        #expect(openedURLs.isEmpty)
        #expect(vm.pendingNotice?.message == "无法打开导出文件夹：文件夹不存在")
    }

    @Test("consumePendingNotice matches ID only and MainWindowContentView forwarding opens exported file once")
    func pendingNoticeConsumeMatchesIDAndForwardingOpensExportedFileOnce() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .pdf,
            title: "Paper.pdf",
            url: nil,
            filePath: nil,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "app:preview:Paper.pdf"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(quote: "Key quote", source: source, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )

        var openedURLs: [URL] = []
        let vm = LibraryViewModel(repository: repo, onOpenURL: { openedURLs.append($0) })
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-forward-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("Paper.md", isDirectory: false)

        // Two consecutive exports of the same filename produce distinct notice IDs
        vm.exportSource(saved.source.id, to: fileURL)
        let firstNotice = try #require(vm.pendingNotice)

        vm.exportSource(saved.source.id, to: fileURL)
        let secondNotice = try #require(vm.pendingNotice)
        #expect(firstNotice.id != secondNotice.id)

        // Consuming stale ID does not clear newer notice
        vm.consumePendingNotice(id: firstNotice.id)
        #expect(vm.pendingNotice == secondNotice)

        // Consuming matching ID clears it
        vm.consumePendingNotice(id: secondNotice.id)
        #expect(vm.pendingNotice == nil)

        // End-to-end forwarding to ToastPanelController
        let toastController = ToastPanelController()
        MainWindowContentView.forwardNotice(secondNotice, to: toastController) { target in
            _ = vm.openExportedTarget(target)
        }
        #expect(toastController.activeAutoDismissDuration == 3.5)

        toastController.performOpenAction()
        toastController.performOpenAction()
        #expect(openedURLs == [fileURL])
    }
```

- [ ] **Step 2: Run the new tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter ExportToastOpenTests`
Expected: FAIL to compile (`pendingNotice`, `ExportOpenTarget`, `openExportedTarget`, `consumePendingNotice`, `MainWindowContentView.forwardNotice` do not exist).

- [ ] **Step 3: Implement `ExportOpenTarget` & `LibraryBannerNotice` in `LibraryViewModel.swift` and wire `MainWindowView.swift`**

1. **`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`**:
   - Define `public enum ExportOpenTarget: Equatable, Sendable` (`.file(URL)`, `.directory(URL)`, computed `public var url: URL`).
   - Define `public struct LibraryBannerNotice: Equatable, Sendable` (`id: UUID`, `message: String`, `subtitle: String?`, `isError: Bool`, `autoDismissDuration: TimeInterval?`, `openTarget: ExportOpenTarget?`, with default-parameterized `public init`).
   - Replace `@Published public var bannerNotice: String?` with:
     - `@Published public private(set) var pendingNotice: LibraryBannerNotice?`
     - Computed `public var bannerNotice: String?`:
       - `get { pendingNotice?.message }`
       - `set`: if `let message = newValue`, sets `pendingNotice = LibraryBannerNotice(message: message, isError: Self.isErrorNotice(message))`; else sets `pendingNotice = nil`.
   - Add `internal static func isErrorNotice(_ notice: String) -> Bool`:
     `!(notice.hasPrefix("已导出") || notice.hasPrefix("已更新"))`
   - Update `dismissBanner()` to set `pendingNotice = nil`.
   - Add `public func consumePendingNotice(id noticeID: UUID)` (clears `pendingNotice = nil` only when `pendingNotice?.id == noticeID`).
   - Update `exportSource(_ sourceID: UUID, to fileURL: URL)` to emit `LibraryBannerNotice` with `message: "已导出 \(fileURL.lastPathComponent)"`, `subtitle: "点击打开文件"`, `isError: false`, `autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration`, `openTarget: .file(fileURL)` on success; keep `bannerNotice = "导出失败：\(error.localizedDescription)"` on error.
   - Update `exportAllSources(to directoryURL: URL)`:
     - `exportedURLs.isEmpty`: `bannerNotice = "当前没有可导出的来源"`
     - `exportedURLs.count == 1`: `LibraryBannerNotice` with `message: "已导出 1 个 Markdown 文件"`, `subtitle: "点击打开文件"`, `isError: false`, `autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration`, `openTarget: .file(exportedURLs[0])`
     - `exportedURLs.count > 1`: `LibraryBannerNotice` with `message: "已导出 \(exportedURLs.count) 个 Markdown 文件"`, `subtitle: "点击打开文件夹"`, `isError: false`, `autoDismissDuration: ToastPanelController.exportNoticeAutoDismissDuration`, `openTarget: .directory(directoryURL)`
     - `catch`: `bannerNotice = "导出失败：\(error.localizedDescription)"`
   - Add `@discardableResult public func openExportedTarget(_ target: ExportOpenTarget) -> Bool`:
     - Check `FileManager.default.fileExists(atPath: target.url.path(percentEncoded: false), isDirectory: &isDirectory)`.
     - For `.file(let url)`: if `exists && !isDirectory.boolValue`, call `onOpenURL(url)` and return `true`; else set `pendingNotice = LibraryBannerNotice(message: "无法打开导出文件：文件不存在", isError: true)` and return `false`.
     - For `.directory(let url)`: if `exists && isDirectory.boolValue`, call `onOpenURL(url)` and return `true`; else set `pendingNotice = LibraryBannerNotice(message: "无法打开导出文件夹：文件夹不存在", isError: true)` and return `false`.

2. **`Sources/JustHighlightsUI/Views/MainWindowView.swift`**:
   - Keep `internal static func isErrorNotice(_ notice: String) -> Bool` delegating to `LibraryViewModel.isErrorNotice(notice)`.
   - Add:
     ```swift
     internal static func forwardNotice(
         _ notice: LibraryBannerNotice,
         to toastController: ToastPanelController,
         onOpenTarget: @escaping @MainActor (ExportOpenTarget) -> Void
     )
     ```
     mapping `notice.openTarget` to an optional `onTap` closure and calling `toastController.showNotice(notice.message, isError: notice.isError, subtitle: notice.subtitle, autoDismissDuration: notice.autoDismissDuration, onTap: onTap)`.
   - Replace `forwardBannerNoticeIfNeeded(vm.bannerNotice)` and `.onChange(of: vm.bannerNotice)` with `forwardPendingNoticeIfNeeded(vm.pendingNotice)` and `.onChange(of: vm.pendingNotice)`:
     - `guard let notice else { return }`
     - `vm.consumePendingNotice(id: notice.id)`
     - `Self.forwardNotice(notice, to: appState.toastController) { target in _ = vm.openExportedTarget(target) }`

- [ ] **Step 4: Run full test suite (0 warnings) and bundle app (GREEN)**

Run:
1. `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` → Expected: all tests PASS with 0 Swift compiler warnings in `Sources/` and `Tests/`.
2. `./scripts/bundle-app.sh` → Expected: exits 0 and builds `build/JustHighlights.app`.

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift \
  Sources/JustHighlightsUI/Views/MainWindowView.swift \
  Tests/JustHighlightsUITests/ExportToastOpenTests.swift
git commit -m "feat(ui): open exported markdown file or folder when clicking export toast"
```
