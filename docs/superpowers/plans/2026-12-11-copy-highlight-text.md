# Copy Highlight Plain Text (`Copy Text`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1, isolated worktree `.worktrees/feat-copy-highlight-text` on branch `feat/copy-highlight-text`, dual independent subagents per Task using `Model: inherit`, pause after Task 1 for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace all three single-highlight `"Copy Markdown"` UI actions with `"Copy Text"` that copies only the verbatim highlight quote (`detail.highlight.quote`), while removing unused `MarkdownExporter.formatSingle(_:)` and keeping Markdown file exports (`formatSource` / `ExportService`) unchanged.

**Architecture:** Replace `LibraryViewModel.copySingleMarkdown(id:)` with `copyHighlightText(id:)` returning verbatim `detail.highlight.quote`, update all three SwiftUI views (`HighlightInspectorView`, `HighlightListView`, `BoardGridView`) to display `"Copy Text"` and call `copyHighlightText(id:)`, and remove the now-unused `MarkdownExporter.formatSingle(_:)` along with its four private link-formatting helpers from `CoreModel`. All source/library Markdown file export paths remain untouched.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit, Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-11-copy-highlight-text-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact UI copy:**
  - All 3 single-highlight copy controls must display `"Copy Text"` (Inspector toolbar button default label, List context menu button, Board card context menu button).
  - Inspector toolbar copied feedback stays `"已复制"` with `checkmark` icon for 1.5 seconds.
- **Verbatim quote semantics:** `copyHighlightText(id:)` must copy `detail.highlight.quote` verbatim — preserving internal newlines/paragraphs, with no `>` blockquote prefix, no `批注：`, no `#tag`, and no `— source` footer, and no extra whitespace trimming.
- **Export preservation:** `MarkdownExporter.formatSource(_:highlights:exportedAt:)`, `MarkdownExporter.safeFileName(forTitle:existingNames:)`, `ExportService`, and all `"导出为 Markdown"` UI controls must remain unchanged.

## Review Focus

1. **Verbatim multi-paragraph quote with rich metadata:** A highlight with multi-paragraph quote, non-empty note, multiple tags, and URL/file source must copy strictly `detail.highlight.quote` verbatim without any Markdown formatting or metadata. → Pinned in **Task 1**.
2. **Missing highlight ID must not touch pasteboard:** Calling `copyHighlightText(id: UUID())` must return `nil` and must not invoke `onCopyText`. → Pinned in **Task 1**.
3. **Filtered-out highlight fallback lookup:** When the target highlight ID is not present in `vm.highlights` (e.g., excluded by active filter/search) but exists in `repository`, `copyHighlightText(id:)` must fall back to `repository.fetchHighlight(id:)` and copy its verbatim quote. → Pinned in **Task 1**.
4. **Pending debounced edit flush in Inspector:** `HighlightInspectorView`'s `"Copy Text"` button must keep calling `flushPendingEdits()` before `vm.copyHighlightText(id: detail.id)` so freshly typed quote edits are copied immediately. → Checked in **Task 1**.
5. **Source Markdown export CRLF/CR/blank-line coverage preserved:** Removing `formatSingle` and its tests must not reduce test coverage of `MarkdownExporter.blockquote(_:)` for `\r\n`, `\r`, and whitespace-only blank lines used by `formatSource`. → Pinned in **Task 1**.

---

## File Structure

```text
Sources/
├── CoreModel/
│   └── MarkdownExporter.swift                         # Modify: remove formatSingle(_:) and 4 private link helpers; keep formatSource & safeFileName
└── JustHighlightsUI/
    ├── ViewModels/
    │   └── LibraryViewModel.swift                     # Modify: replace copySingleMarkdown(id:) with copyHighlightText(id:)
    └── Views/
        ├── HighlightInspectorView.swift               # Modify: label "Copy Text", call copyHighlightText(id:), keep flushPendingEdits()
        ├── HighlightListView.swift                    # Modify: label "Copy Text", call copyHighlightText(id:)
        └── BoardGridView.swift                        # Modify: label "Copy Text", call copyHighlightText(id:)
Tests/
├── CoreModelTests/
│   └── HighlightMergerAndMarkdownTests.swift          # Modify: remove formatSingle tests; add CRLF/CR/blank-line quote assertion to sourceExportEdgeCases
└── JustHighlightsUITests/
    └── LibraryViewModelAndBoardTests.swift            # Modify: replace copySingleMarkdownFormatting with copyHighlightTextReturnsPlainQuote
```

---

### Task 1: Switch single-highlight copy to plain text (`Copy Text`) and remove unused `MarkdownExporter.formatSingle`

**Files:**
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift:491-504`
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift:140-158`
- Modify: `Sources/JustHighlightsUI/Views/HighlightListView.swift:37-47`
- Modify: `Sources/JustHighlightsUI/Views/BoardGridView.swift:41-55`
- Modify: `Sources/CoreModel/MarkdownExporter.swift:4-25,181-214`
- Test: `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift:196-210`
- Test: `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift:52-70,140-214`

**Interfaces:**
- Produces: `LibraryViewModel.copyHighlightText(id: UUID) -> String?` (`@discardableResult`, `@MainActor`, `public`)
- Removes: `LibraryViewModel.copySingleMarkdown(id: UUID) -> String?`, `MarkdownExporter.formatSingle(_ detail: HighlightDetail) -> String`

- [ ] **Step 1: Write the failing test in `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**

Replace `copySingleMarkdownFormatting()` (lines 196-210) with `copyHighlightTextReturnsPlainQuote()`:

```swift
    @Test("copyHighlightText copies verbatim quote, falls back to repository, and ignores missing IDs")
    func copyHighlightTextReturnsPlainQuote() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let src = CapturedSource(
            kind: .web,
            title: "Swift Guide",
            url: "https://swift.org/guide",
            filePath: nil,
            appName: "Safari",
            appBundleID: "safari",
            canonicalKey: "web:https://swift.org/guide"
        )
        let multiParagraphQuote = "Value semantics simplify reasoning.\n\nKeep state local."
        let saved = try repo.saveCaptured(
            CapturedPayload(quote: multiParagraphQuote, source: src, capturedAt: Date(timeIntervalSince1970: 10)),
            note: "Remember structs",
            tagNames: ["swift", "design"]
        )

        var copiedTexts: [String] = []
        let vm = LibraryViewModel(repository: repo, onCopyText: { copiedTexts.append($0) })
        vm.reload()

        let copied = vm.copyHighlightText(id: saved.id)
        #expect(copied == multiParagraphQuote)
        #expect(copiedTexts == [multiParagraphQuote])

        // Filtered out from in-memory highlights: must still fall back to repository lookup
        vm.searchQuery = "no-such-match-xyz"
        vm.reload()
        #expect(vm.highlights.isEmpty)

        let fallbackCopied = vm.copyHighlightText(id: saved.id)
        #expect(fallbackCopied == multiParagraphQuote)
        #expect(copiedTexts == [multiParagraphQuote, multiParagraphQuote])

        // Missing ID returns nil and does not invoke pasteboard callback
        #expect(vm.copyHighlightText(id: UUID()) == nil)
        #expect(copiedTexts.count == 2)
    }
```

- [ ] **Step 2: Run the UI test target to verify it fails (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter copyHighlightTextReturnsPlainQuote`
Expected: FAIL to compile because `LibraryViewModel` has no member `copyHighlightText`.

- [ ] **Step 3: Implement `copyHighlightText(id:)` in `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift` and update all 3 UI views**

1. In `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
   - Change `// MARK: - Markdown Copy & Export` to `// MARK: - Copy & Markdown Export`.
   - Replace `copySingleMarkdown(id: UUID) -> String?` with `public func copyHighlightText(id: UUID) -> String?` (`@discardableResult`): look up in `highlights.first(where: { $0.id == id }) ?? (try? repository.fetchHighlight(id: id))`, return `nil` if missing, otherwise call `onCopyText?(detail.highlight.quote)` and return `detail.highlight.quote`.
2. In `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`:
   - Keep `flushPendingEdits()` before copying.
   - Change `_ = vm.copySingleMarkdown(id: detail.id)` to `_ = vm.copyHighlightText(id: detail.id)`.
   - Change default button label from `"Copy Markdown"` to `"Copy Text"` (keep `copiedFeedback ? "已复制" : "Copy Text"`).
3. In `Sources/JustHighlightsUI/Views/HighlightListView.swift`:
   - Change `Button("Copy Markdown")` to `Button("Copy Text")` and call `_ = vm.copyHighlightText(id: id)`.
4. In `Sources/JustHighlightsUI/Views/BoardGridView.swift`:
   - Change `Button("Copy Markdown")` to `Button("Copy Text")` and call `_ = vm.copyHighlightText(id: detail.id)`.

- [ ] **Step 4: Clean up unused `MarkdownExporter.formatSingle` and update `CoreModelTests`**

1. In `Sources/CoreModel/MarkdownExporter.swift`:
   - Remove `public static func formatSingle(_ detail: HighlightDetail) -> String` (lines 4-24).
   - Remove the 4 private helpers only used by `formatSingle`: `sourceReference(for:)`, `escapeMarkdownLinkText(_:)`, `escapeMarkdownLinkDestination(_:)`, `fileURLString(forPath:)` (lines 181-213).
   - Keep `formatSource`, `safeFileName`, `blockquote`, `singleLine`, `formatISO8601`, `yamlQuoted`, `yamlFlowScalar` untouched.
2. In `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`:
   - Remove `singleMarkdownFormat()` (lines 52-70) and `singleMarkdownEdgeCases()` (lines 140-170).
   - In `sourceExportEdgeCases()`, update `hEarly`'s `quote` to `"First\r\n   \r\nPara\rTail"` and assert `#expect(doc.contains("> First\n>\n> Para\n> Tail"))` so `formatSource`'s `blockquote(_:)` CRLF/CR/whitespace-only line coverage is preserved.

- [ ] **Step 5: Verify no lingering references, run full test suite (0 warnings), and bundle app**

Run:
1. `grep -rnE "formatSingle|copySingleMarkdown|Copy Markdown" Sources Tests` → Expected: no matches (exit code 1).
2. `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` → Expected: all tests PASS with 0 compiler warnings in `Sources/` and `Tests/`.
3. `./scripts/bundle-app.sh` → Expected: exits 0 and builds `build/JustHighlights.app`.

- [ ] **Step 6: Commit Task 1**

```bash
git add Sources/CoreModel/MarkdownExporter.swift \
  Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift \
  Sources/JustHighlightsUI/Views/HighlightInspectorView.swift \
  Sources/JustHighlightsUI/Views/HighlightListView.swift \
  Sources/JustHighlightsUI/Views/BoardGridView.swift \
  Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift \
  Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift
git commit -m "feat(ui): copy verbatim highlight text instead of Markdown"
```
