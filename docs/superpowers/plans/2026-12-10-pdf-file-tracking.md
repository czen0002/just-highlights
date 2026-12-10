# PDF File Move & Delete Tracking Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 3, isolated worktree `.worktrees/feat-pdf-file-tracking` on branch `feat/pdf-file-tracking`, dual independent subagents per Task using `Model: inherit`, pause between Tasks for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Automatically track same-volume local PDF moves/renames via macOS `URL.bookmarkData` (including re-capture source unification), detect deleted/trashed PDFs with clear inspector UI feedback, and provide one-click file relocation (`NSOpenPanel`) while always preserving highlights and source titles.

**Architecture:** Extend `CoreModel.Source` with nullable `fileBookmark: Data?`, add GRDB migration `v2_source_file_bookmark`, encapsulate filesystem & bookmark operations behind `Storage.LocalFileTracking` (`LiveLocalFileTracker`), integrate on-demand resolution/auto-merge/relocation into `SQLiteHighlightRepository`, and wire per-source file status, instant click-time verification, and `NSOpenPanel` relocation into `LibraryViewModel`, `HighlightInspectorView`, and `MainWindowView`. `CaptureEngine` and `CaptureCoordinator` remain unchanged.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (Apple Command Line Tools with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), `Foundation` (`URL.bookmarkData`, `FileManager`), `GRDB.swift`, SwiftUI + AppKit (`NSOpenPanel`, `NSWorkspace`), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-10-pdf-file-tracking-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution; zero new system permissions or background file-watching daemons.
- **Build & test verification:** Every Task must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`).
- **Dependency direction:** Strictly `JustHighlightsApp` → `JustHighlightsUI` → `CaptureCoordinator` → (`CaptureEngine`, `Storage`) → `CoreModel`; `LocalFileTracker` lives in `Storage` and imports `Foundation` only.
- **Title immutability:** Moving, renaming, auto-healing via bookmark, or manually relocating a PDF **must never overwrite `source.title`**.
- **Highlight preservation:** Moving, trashing, or deleting a PDF must never delete, hide, or corrupt existing highlights, notes, tags, search entries, or Markdown exports.
- **Exact user-facing Chinese messages:**
  - `StorageError.duplicateSourceCanonicalKey`: `"该本地文件已对应另一个来源，请在左侧使用「合并到其他来源…」整合高亮"`
  - `StorageError.invalidLocalFilePath`: `"所选本地文件不存在或无法访问"`
  - Missing-file open/reveal notice: `"本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。"`
  - Relocate success notice: `"已更新本地文件路径"`
  - Inspector missing-file badge: `"文件不存在"`
  - Inspector missing-file action button: `"重新定位…"`
  - Inspector empty-path PDF action button: `"关联文件…"`
  - Inspector missing-file helper hint: `"原文件已被移动或删除，已有高亮不受影响，可点击「重新定位…」绑定新路径。"`

## Review Focus

1. **macOS `/var` vs `/private/var` symlink mismatch during Bookmark comparison:** `URL(resolvingBookmarkData:)` resolves symlinks (`/private/var/...`) whereas `URLNormalizer` preserves `/var/...`; `isSameFile(pathA:pathB:)` must compare `URLResourceKey.fileResourceIdentifierKey` first and fall back to symlink-resolved standardized paths so re-capturing a moved PDF inside symlinked folders merges cleanly. → Pinned in **Task 1** & **Task 2**.
2. **Finder delete moves PDFs into `~/.Trash` (same volume, same inode):** `URL(resolvingBookmarkData:)` still resolves trashed items unless rejected; both `isAccessibleLocalFile` and `resolveBookmark` must reject user Trash (`getRelationship(..., of: .trashDirectory, ...)`) and `.Trash`/`.Trashes` path components. → Pinned in **Task 1** & **Task 2**.
3. **PDF editor atomic save-and-replace changes inode at the same path:** `resolveLocalFile` must check `isAccessibleLocalFile(atPath:)` first, return `.available`, and silently refresh a broken/stale/mismatched `file_bookmark` without flagging `.missing` or mutating `updated_at`. → Pinned in **Task 2**.
4. **`canonical_key` collision semantics (auto-heal vs explicit relocate/edit):** During `resolveLocalFile` auto-heal, a `canonical_key` collision with another source must NOT throw—it updates `file_path` and `file_bookmark` while preserving the old `canonical_key` so the user can still open the moved file; during explicit `relocateSourceFile` or non-empty PDF `updateSourceMetadata`, a collision MUST throw `StorageError.duplicateSourceCanonicalKey` without mutating either source. → Pinned in **Task 2** & **Task 3**.
5. **Pending debounced path edits & non-error toast classification in UI:** Clicking `Open Source` or `Reveal in Finder` right after typing in the path field must flush pending edits first; `"已更新本地文件路径"` must be classified as non-error (`isError == false`) in `MainWindowView`. → Pinned in **Task 3**.

---

## File Structure

```text
Sources/
├── CoreModel/
│   └── Models.swift                                   # Modify: add Source.fileBookmark: Data? = nil
├── Storage/
│   ├── DatabaseManager.swift                          # Modify: add migration "v2_source_file_bookmark"
│   ├── LocalFileTracker.swift                         # Create: ResolvedLocalFile, LocalFileTracking, LiveLocalFileTracker
│   ├── HighlightRepository.swift                      # Modify: add LocalFileResolution, StorageError cases, 2 protocol methods
│   └── SQLiteHighlightRepository.swift                # Modify: bookmark persistence, move auto-merge, resolveLocalFile, relocateSourceFile
└── JustHighlightsUI/
    ├── ViewModels/
    │   └── LibraryViewModel.swift                     # Modify: SourceLocalFileStatus, open/reveal/refresh/relocate actions
    └── Views/
        ├── HighlightInspectorView.swift               # Modify: missing-file UI, Relocate/Link actions, LibraryFilePanels
        └── MainWindowView.swift                       # Modify: non-error classification for "已更新" notices
Tests/
├── StorageTests/
│   ├── LocalFileTrackerAndMigrationTests.swift        # Create: Task 1 tests (migration + live bookmark/trash/symlink tracking)
│   └── StorageLocalFileTrackingTests.swift            # Create: Task 2 tests (repository lifecycle, move merge, conflicts)
├── CaptureCoordinatorTests/
│   └── CaptureCoordinatorTests.swift                  # Modify: forward 2 new HighlightRepository methods in FailingSaveRepository
└── JustHighlightsUITests/
    └── PDFFileTrackingUITests.swift                   # Create: Task 3 tests (LibraryViewModel file status, open/reveal, relocate, notice classification)
```

---

### Task 1: `CoreModel` Bookmark Field, GRDB `v2` Migration & `LocalFileTracker`

**Files:**
- Modify: `Sources/CoreModel/Models.swift:9-50`
- Modify: `Sources/Storage/DatabaseManager.swift:49-101`
- Create: `Sources/Storage/LocalFileTracker.swift`
- Test: `Tests/StorageTests/LocalFileTrackerAndMigrationTests.swift`

**Interfaces:**
- Consumes: Existing `CoreModel.Source`, `Storage.DatabaseManager`, `GRDB`
- Produces:
  - `CoreModel.Source.fileBookmark: Data?` (default `nil` in `Source.init`)
  - `DatabaseManager` migration `"v2_source_file_bookmark"` (`sources.file_bookmark BLOB`)
  - `Storage.ResolvedLocalFile(path: String, isStale: Bool)` (`Equatable`, `Sendable`)
  - `Storage.LocalFileTracking: Sendable`:
    - `func normalizePath(_ rawPath: String) -> String?`
    - `func isAccessibleLocalFile(atPath path: String) -> Bool`
    - `func createBookmark(forPath path: String) -> Data?`
    - `func resolveBookmark(_ data: Data) -> ResolvedLocalFile?`
    - `func isSameFile(pathA: String, pathB: String) -> Bool`
  - `Storage.LiveLocalFileTracker: LocalFileTracking, Sendable` (with `internal static func isTrashURL(_ url: URL, fileManager: FileManager = .default) -> Bool`)

- [ ] **Step 1: Write failing tests in `Tests/StorageTests/LocalFileTrackerAndMigrationTests.swift`**

Cover all of:
1. `sourceBookmarkDefaultsToNil`: `Source(kind: .pdf, ...)` defaults `fileBookmark == nil` and accepts explicit `fileBookmark: Data(...)`.
2. `v1ToV2MigrationAddsNullableFileBookmark`: creates a `v1_initial`-only SQLite file with an existing `sources` row, opens it via `DatabaseManager.openOnDisk(at:)`, asserts the `file_bookmark` column exists and the migrated row preserves all fields with `file_bookmark == nil`.
3. `liveTrackerCreatesAndResolvesBookmarkAcrossMoveAndRename`: creates a real temporary `.pdf` file, calls `createBookmark(forPath:)`, moves and renames the file to a sibling temporary subdirectory, calls `resolveBookmark(_:)`, and asserts `isSameFile(pathA: resolved.path, pathB: movedURL.path)` is `true` and `isAccessibleLocalFile` returns `false` for old path and `true` for new path.
4. `liveTrackerRejectsMissingDirectoryAndTrashPaths`:
   - non-existent path → `isAccessibleLocalFile == false`, `createBookmark == nil`;
   - directory path → `isAccessibleLocalFile == false`, `createBookmark == nil`;
   - deleted file after bookmark creation → `resolveBookmark == nil`;
   - `LiveLocalFileTracker.isTrashURL` returns `true` for `URL(fileURLWithPath: "/Users/test/.Trash/paper.pdf")` and `URL(fileURLWithPath: "/Volumes/External/.Trashes/501/paper.pdf")`, and `false` for `"/Users/test/Library/Mobile Documents/3L68KQB4HG~com~readdle~CommonDocuments/Documents/Book.pdf"`.
5. `liveTrackerIsSameFileHandlesSymlinksAndNormalization`:
   - `normalizePath("  ~/Docs/../Notes/book.pdf  ")` expands tilde and standardizes path; whitespace-only returns `nil`;
   - symlink pointing to a real temp PDF satisfies `isSameFile(pathA: symlinkPath, pathB: realPath) == true`, and two distinct files return `false`.

- [ ] **Step 2: Run targeted tests to verify RED**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --filter LocalFileTrackerAndMigrationTests -Xswiftc -strict-concurrency=complete`
Expected: FAIL (missing `fileBookmark`, `LocalFileTracking`, `LiveLocalFileTracker`).

- [ ] **Step 3: Implement `Source.fileBookmark`, `v2_source_file_bookmark` migration, and `LocalFileTracker.swift`**

- `Sources/CoreModel/Models.swift`: add `public var fileBookmark: Data?` to `Source` and `fileBookmark: Data? = nil` to `Source.init(...)`.
- `Sources/Storage/DatabaseManager.swift`: register `"v2_source_file_bookmark"` executing `ALTER TABLE sources ADD COLUMN file_bookmark BLOB;`.
- `Sources/Storage/LocalFileTracker.swift`: implement `ResolvedLocalFile`, `LocalFileTracking`, and `LiveLocalFileTracker`:
  - `normalizePath`: trim whitespace/newlines; empty → `nil`; expand tilde (`expandingTildeInPath`) then `standardizingPath`.
  - `isTrashURL`: check `fileManager.getRelationship(&relationship, of: .trashDirectory, in: .userDomainMask, toItemAt: url)` (`relationship == .contains || relationship == .same`), falling back to checking path components for `.Trash` or `.Trashes`.
  - `isAccessibleLocalFile`: `normalizePath`, `fileExists(atPath:isDirectory:)` (`exists && !isDir`), and `!isTrashURL`.
  - `createBookmark`: guard `isAccessibleLocalFile`, create `.minimalBookmark` via `URL(fileURLWithPath:).bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)`.
  - `resolveBookmark`: `URL(resolvingBookmarkData:options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale)`, verify `url.isFileURL`, standardize path, verify `isAccessibleLocalFile(atPath:)`, return `ResolvedLocalFile(path: resolvedPath, isStale: isStale)`.
  - `isSameFile`: normalize both paths; compare `URLResourceKey.fileResourceIdentifierKey` via `NSObjectProtocol.isEqual(_:)`, falling back to `resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)` equality.

- [ ] **Step 4: Run full test suite to verify GREEN & zero warnings**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete`
Expected: PASS (all existing 116 + new Task 1 tests pass, 0 project Swift compiler warnings).

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/CoreModel/Models.swift Sources/Storage/DatabaseManager.swift Sources/Storage/LocalFileTracker.swift Tests/StorageTests/LocalFileTrackerAndMigrationTests.swift
git commit -m "feat(storage): add source fileBookmark migration and LocalFileTracker"
```

---

### Task 2: Repository Move Auto-Merge, On-Demand Resolution & Relocation (`Storage`)

**Files:**
- Modify: `Sources/Storage/HighlightRepository.swift:35-76`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift`
- Modify: `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift:114-145`
- Test (Create): `Tests/StorageTests/StorageLocalFileTrackingTests.swift`

**Interfaces:**
- Consumes: Task 1's `Source.fileBookmark`, `v2_source_file_bookmark`, `LocalFileTracking`, `LiveLocalFileTracker`, `ResolvedLocalFile`
- Produces:
  - `Storage.LocalFileResolution` (`Equatable`, `Sendable`): `.noFilePath`, `.available(path: String)`, `.relocated(oldPath: String, newPath: String)`, `.missing(lastKnownPath: String)`
  - `Storage.StorageError.duplicateSourceCanonicalKey(String)` and `.invalidLocalFilePath(String)` with exact Chinese `errorDescription` from Global Constraints
  - `HighlightRepository`:
    - `func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution`
    - `func relocateSourceFile(id: UUID, newPath: String) throws -> Source`
  - `SQLiteHighlightRepository.init(dbWriter: any DatabaseWriter, fileTracker: any LocalFileTracking = LiveLocalFileTracker())`

- [ ] **Step 1: Write failing tests in `Tests/StorageTests/StorageLocalFileTrackingTests.swift`**

Cover all of:
1. `saveCapturedCreatesBookmarkAndBackfillsLegacyV1Source`:
   - Capturing a real temp PDF persists non-nil `fileBookmark`;
   - Manually inserting a legacy PDF source with `file_bookmark = NULL` and re-capturing or calling `resolveLocalFile(sourceID:)` backfills `file_bookmark`.
2. `resolveLocalFileTracksRealMovedAndRenamedPDFPreservingTitle`:
   - Save highlight for temp PDF with title `"Custom Title"`;
   - Move & rename the temp PDF to another directory;
   - Call `resolveLocalFile(sourceID:)` → returns `.relocated(oldPath:, newPath:)` where `isSameFile(newPath, movedURL.path)` is true;
   - Fetch source summary → `filePath` and `canonicalKey` updated to new location, `title == "Custom Title"` unchanged, highlight intact.
3. `saveCapturedAfterMoveAndRenameMergesIntoExistingSourcePreservingTitle`:
   - Save highlight 1 for temp PDF (`title: "Original Book"`), then move & rename PDF;
   - Call `saveCaptured` for highlight 2 with the moved PDF's new path and new `canonicalKey`;
   - Assert only 1 source exists, both highlights belong to that source, `source.title == "Original Book"`, `source.filePath` & `source.canonicalKey` updated to the new path.
4. `resolveLocalFileHandlesAtomicSaveReplaceAtSamePath`:
   - Save highlight for temp PDF;
   - Atomically replace the file at the exact same path (write temp file, delete original, move replacement to original path so inode changes);
   - Call `resolveLocalFile(sourceID:)` → returns `.available(path:)` (NOT `.missing`), refreshes `file_bookmark` without changing `source.updatedAt`; subsequently moving the replaced file STILL tracks via the refreshed bookmark!
5. `resolveLocalFileReportsMissingOnDeleteAndTrashPreservingHighlights`:
   - Delete real temp PDF → `resolveLocalFile(sourceID:)` returns `.missing(lastKnownPath:)`, highlight & note remain queryable and intact;
   - With stub `LocalFileTracking` simulating a trashed file (`isAccessibleLocalFile == false`, `resolveBookmark == nil`) → returns `.missing(lastKnownPath:)`.
6. `resolveLocalFileAutoHealHandlesCanonicalKeyCollisionGracefully`:
   - Source A has bookmark resolving to `pathB`, while Source B already owns `canonical_key = "file:\(pathB)"`;
   - `resolveLocalFile(sourceID: sourceA.id)` does NOT throw: returns `.relocated`, updates Source A's `file_path` & `file_bookmark`, and keeps Source A's original `canonical_key`.
7. `relocateSourceFileUpdatesPathBookmarkKeyAndRejectsCollisionOrInvalidPath`:
   - Valid new PDF → updates `file_path`, `file_bookmark`, `canonical_key`, keeps `title` unchanged;
   - Missing/invalid path → throws `StorageError.invalidLocalFilePath`;
   - Path owned by another source → throws `StorageError.duplicateSourceCanonicalKey`, leaving both sources unmodified.
8. `updateSourceMetadataSyncsBookmarkAndCanonicalKeyForPDFChanges`:
   - Editing PDF `filePath` to another valid file updates `file_bookmark` and `canonical_key` (and throws `duplicateSourceCanonicalKey` on collision);
   - Clearing PDF `filePath` to `nil` clears `file_bookmark` (and falls back `canonical_key` when non-colliding, or keeps existing `canonical_key` when fallback collides);
   - Editing only `title` does not disturb `file_bookmark` or `canonical_key`.

- [ ] **Step 2: Run targeted tests to verify RED**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --filter StorageLocalFileTrackingTests -Xswiftc -strict-concurrency=complete`
Expected: FAIL (missing `LocalFileResolution`, `resolveLocalFile`, `relocateSourceFile`, `duplicateSourceCanonicalKey`).

- [ ] **Step 3: Implement repository protocol, `SQLiteHighlightRepository` tracking logic, and `FailingSaveRepository` forwarding**

- `Sources/Storage/HighlightRepository.swift`: add `LocalFileResolution`, `StorageError.duplicateSourceCanonicalKey`, `StorageError.invalidLocalFilePath` (with exact Chinese copy), and protocol methods `resolveLocalFile(sourceID:)` & `relocateSourceFile(id:newPath:)`.
- `Sources/Storage/SQLiteHighlightRepository.swift`:
  - Inject `private let fileTracker: any LocalFileTracking` (default `LiveLocalFileTracker()`).
  - Include `file_bookmark AS s_file_bookmark` in `highlightSourceColumnsSQL`, `fetchSourceSummaries`, `fetchSource`, `upsertSource`, and `decodeSource`.
  - Implement Spec §5.1 (`upsertSource` with lazy backfill + missing-path fast-filtered bookmark move detection using `fileTracker.isSameFile`, keeping `title` unchanged).
  - Implement Spec §5.2 (`resolveLocalFile(sourceID:)`: path-first check with broken/stale/mismatched bookmark refresh without mutating `updated_at`; bookmark auto-heal with conflict-safe `canonical_key` update; `.missing` fallback).
  - Implement Spec §5.3 (`relocateSourceFile(id:newPath:)` with accessibility check, `duplicateSourceCanonicalKey` guard, bookmark regeneration, preserving `title`).
  - Implement Spec §5.4 (`updateSourceMetadata` syncing `file_bookmark` & `canonical_key` on PDF path edits/clears while keeping non-PDF and title-only edits untouched).
- `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`: forward `resolveLocalFile(sourceID:)` and `relocateSourceFile(id:newPath:)` on `FailingSaveRepository` to `inner`.

- [ ] **Step 4: Run full test suite to verify GREEN & zero warnings**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete`
Expected: PASS (all suites pass, 0 project Swift compiler warnings).

- [ ] **Step 5: Commit Task 2**

```bash
git add Sources/Storage/HighlightRepository.swift Sources/Storage/SQLiteHighlightRepository.swift Tests/StorageTests/StorageLocalFileTrackingTests.swift Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift
git commit -m "feat(storage): add bookmark auto-merge, file resolution, and relocation to repository"
```

---

### Task 3: Inspector Missing-File UX, Instant Resolution & Relocate Picker (`JustHighlightsUI`)

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift:65-70`
- Test (Create): `Tests/JustHighlightsUITests/PDFFileTrackingUITests.swift`

**Interfaces:**
- Consumes: Task 2's `HighlightRepository.resolveLocalFile(sourceID:)`, `HighlightRepository.relocateSourceFile(id:newPath:)`, `LocalFileResolution`, `StorageError.duplicateSourceCanonicalKey`, `StorageError.invalidLocalFilePath`
- Produces:
  - `JustHighlightsUI.SourceLocalFileStatus` (`Equatable`, `Sendable`): `.unknown`, `.available(path: String)`, `.missing(lastKnownPath: String)`
  - `LibraryViewModel`:
    - `@Published public private(set) var sourceFileStatuses: [UUID: SourceLocalFileStatus]`
    - `init(repository:onMutation:onCopyText:onOpenURL:onRevealFile:)` (all callbacks defaulted)
    - `func localFileStatus(for sourceID: UUID) -> SourceLocalFileStatus`
    - `func refreshLocalFileStatus(for sourceID: UUID)`
    - `func openLocalFile(for sourceID: UUID)`
    - `func revealLocalFileInFinder(for sourceID: UUID)`
    - `func relocateSourceFile(id sourceID: UUID, to fileURL: URL)`
  - `MainWindowView.isErrorNotice(_ notice: String) -> Bool` (`internal static` helper tested directly so `"已更新本地文件路径"` and `"已导出..."` are non-error)
  - `HighlightInspectorView`: missing-file badge/hint, `重新定位…` / `关联文件…` button backed by `NSOpenPanel` (`LibraryFilePanels.choosePDFFile(initialPath:)`), flush-before-open/reveal.

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/PDFFileTrackingUITests.swift`**

Cover all of:
1. `refreshLocalFileStatusAutoHealsMovedPDF`:
   - Save a highlight for a real temp PDF, move & rename the PDF, call `vm.refreshLocalFileStatus(for: source.id)`;
   - Assert `vm.localFileStatus(for: source.id)` is `.available(path:)` matching the moved path, `vm.sources.first?.source.filePath` updated, `source.title` unchanged, and `onMutation` invoked.
2. `openAndRevealMissingPDFSetsMissingStatusAndNoticeWithoutInvokingCallbacks`:
   - Save a highlight for a real temp PDF, delete the PDF;
   - Call `vm.openLocalFile(for: source.id)` and `vm.revealLocalFileInFinder(for: source.id)`;
   - Assert `openedURLs.isEmpty`, `revealedURLs.isEmpty`, `vm.localFileStatus(for: source.id) == .missing(...)`, and `vm.bannerNotice == "本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。"`.
3. `openAndRevealMovedPDFAutoHealsAndInvokesCallbackWithNewPath`:
   - Save a highlight for a real temp PDF, move & rename the PDF;
   - Call `vm.openLocalFile(for: source.id)` → invokes `onOpenURL` with the new path and updates status to `.available`;
   - Move & rename again → call `vm.revealLocalFileInFinder(for: source.id)` → invokes `onRevealFile` with the latest path.
4. `relocateSourceFileSucceedsAndHandlesDuplicateSourceConflict`:
   - Relocate missing PDF source to a new temp PDF → status becomes `.available`, `bannerNotice == "已更新本地文件路径"`, `title` unchanged;
   - Relocate onto a PDF already owned by a second source → `bannerNotice` contains `"合并到其他来源…"`, neither source corrupted.
5. `mainWindowNoticeClassificationTreatsUpdatedAndExportedAsNonError`:
   - `MainWindowView.isErrorNotice("已更新本地文件路径") == false`;
   - `MainWindowView.isErrorNotice("已导出 book.md") == false`;
   - `MainWindowView.isErrorNotice("本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。") == true`;
   - `MainWindowView.isErrorNotice("该本地文件已对应另一个来源，请在左侧使用「合并到其他来源…」整合高亮") == true`.

- [ ] **Step 2: Run targeted tests to verify RED**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test --filter PDFFileTrackingUITests -Xswiftc -strict-concurrency=complete`
Expected: FAIL (missing `SourceLocalFileStatus`, `refreshLocalFileStatus`, `openLocalFile`, `revealLocalFileInFinder`, `relocateSourceFile`, `MainWindowView.isErrorNotice`).

- [ ] **Step 3: Implement `LibraryViewModel`, `HighlightInspectorView`, and `MainWindowView` changes**

- `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
  - Add `SourceLocalFileStatus`, `@Published public private(set) var sourceFileStatuses`, `onOpenURL` / `onRevealFile` injectable closures (defaulting to `NSWorkspace.shared.open` and `NSWorkspace.shared.activateFileViewerSelecting`), and implement `localFileStatus(for:)`, `refreshLocalFileStatus(for:)`, `openLocalFile(for:)`, `revealLocalFileInFinder(for:)`, `relocateSourceFile(id:to:)`.
  - When `updateSourceMetadata` completes successfully for a source, refresh its local file status so manual path edits immediately reflect `.available` / `.missing` / cleared state.
- `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`:
  - Trigger `vm.refreshLocalFileStatus(for: detail.source.id)` on `.onAppear` and when `primarySelectedHighlight?.source.id` changes (for `.pdf` or non-empty `filePath`).
  - Top toolbar `Open Source`: call `flushPendingEdits()` first; web URL opens via `NSWorkspace.shared.open(url)`, local file delegates to `vm.openLocalFile(for: detail.source.id)`.
  - Source metadata `本地文件` section:
    - Show amber warning badge (`exclamationmark.triangle.fill` + `"文件不存在"`) when status is `.missing`;
    - Action button: `.missing` → `"重新定位…"` (opens `LibraryFilePanels.choosePDFFile(initialPath:)` and calls `vm.relocateSourceFile(id:to:)`); empty path on `.pdf` → `"关联文件…"` (same panel); `.available`/`.unknown` with non-empty path → `"Reveal in Finder"` (flushes pending edits then calls `vm.revealLocalFileInFinder(for: source.id)`).
    - Below TextField when `.missing`: show secondary caption `"原文件已被移动或删除，已有高亮不受影响，可点击「重新定位…」绑定新路径。"`.
- `Sources/JustHighlightsUI/Views/MainWindowView.swift`:
  - Extract `internal static func isErrorNotice(_ notice: String) -> Bool` returning `!(notice.hasPrefix("已导出") || notice.hasPrefix("已更新"))` and use it in `forwardBannerNoticeIfNeeded`.

- [ ] **Step 4: Run full test suite and bundle verification**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
./scripts/bundle-app.sh && codesign --verify --deep --strict build/JustHighlights.app
```
Expected: PASS (all suites pass with 0 project Swift compiler warnings; `.app` bundle built and `codesign --verify --deep --strict` exits 0).

- [ ] **Step 5: Commit Task 3**

```bash
git add Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift Sources/JustHighlightsUI/Views/HighlightInspectorView.swift Sources/JustHighlightsUI/Views/MainWindowView.swift Tests/JustHighlightsUITests/PDFFileTrackingUITests.swift
git commit -m "feat(ui): add PDF missing-file feedback, auto-heal open/reveal, and relocate picker"
```

---

## Execution & Closure Flow (per `.agents/rules/rules.md`)

1. Create isolated worktree `.worktrees/feat-pdf-file-tracking` on branch `feat/pdf-file-tracking` from `main`.
2. Execute **Task 1 → Task 2 → Task 3** strictly serially; each Task uses a fresh Implementer (`inherit`) followed by a fresh Reviewer (`inherit`), pausing after each Task for user confirmation.
3. After Task 3 passes review, run a fresh **Global Reviewer** (`inherit`) over the entire `main...feat/pdf-file-tracking` branch.
4. Deliver the built `.app` for live macOS verification (move/rename/re-capture/trash/relocate in PDF Expert + Finder), then merge into `main`, re-test & bundle on `main`, clean up worktree/branch, and update `AppSupport/Info.plist` / `DEVLOG.md` as confirmed.
