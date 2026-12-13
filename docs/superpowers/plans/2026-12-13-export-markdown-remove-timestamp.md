# Export Markdown Remove Highlight Timestamp Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1, isolated worktree `.worktrees/feat-export-markdown-remove-timestamp` on branch `feat/export-markdown-remove-timestamp`, dual independent subagents per Task using `Model: inherit`, pause after Task 1 for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove per-highlight timestamps (`yyyy-MM-dd HH:mm` and the ` · ` separator after tags) from Markdown documents produced by `MarkdownExporter.formatSource(_:highlights:exportedAt:)`, while preserving YAML frontmatter (including `exported_at`), quotes, notes, tags, ordering, `---` separators, and file naming unchanged.

**Architecture:** Update `MarkdownExporter.formatSource(_:highlights:exportedAt:)` in `CoreModel` to drop the `DateFormatter` and timestamp concatenation so tagged highlights render only backtick-wrapped `#tag` tokens and untagged highlights emit no metadata line. Both `ExportService.exportSource` and `ExportService.exportAllSources` delegate directly to `MarkdownExporter.formatSource`, so no storage or UI code changes are required.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-13-export-markdown-remove-timestamp-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0+ minimum; non-sandboxed standalone distribution.
- **Build & test verification:** Must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact Markdown format:**
  - YAML frontmatter (`title`, `source_type`, optional `url`/`file`, `app`, `tags`, `exported_at`) and `# <title>` heading remain unchanged.
  - Per-highlight blocks contain only: `> <quote>`, optional `**Note:** <trimmedNote>` when non-empty, and optional `` `#tag1` `#tag2` `` when non-empty tags exist — joined within a block by `\n\n`.
  - No `yyyy-MM-dd HH:mm` timestamp and no ` · ` separator appear in any highlight block.
  - Highlight blocks remain sorted by `createdAt` ascending (tie-breaking on `id.uuidString` ascending) and joined by `\n\n---\n\n` with no trailing `---` after the last highlight and a single trailing `\n`.
- **Non-targets:** Do not change `exported_at` in frontmatter, do not add user settings/UI toggles, do not touch in-app UI timestamp displays, and do not modify `MarkdownExporter.safeFileName` or `ExportService` file-writing logic.

## Review Focus

1. **Untagged highlights without notes separated cleanly:** Two consecutive highlights with empty notes and no tags must render as `> First\n\n---\n\n> Second\n` with no blank timestamp line and no trailing `---`. → Pinned in **Task 1**.
2. **Tagged highlight omits ` · ` and timestamp:** A highlight with tags (with or without a note) must render `` `#tag1` `#tag2` `` cleanly with no trailing ` · ` separator or date/time string. → Pinned in **Task 1**.
3. **Whitespace-only tags do not produce an empty line or stray separator:** A highlight whose `tags` array contains only whitespace/empty tag names must be treated identically to having no tags (no extra blank line before `---`). → Pinned in **Task 1**.
4. **Frontmatter `exported_at` and chronological ordering preserved:** Removing the rendered per-highlight timestamp must not alter `exported_at: "..."` in YAML frontmatter or the `createdAt`-ascending highlight sort order. → Pinned in **Task 1**.
5. **Disk export end-to-end consistency:** `ExportService.exportSource` and `ExportService.exportAllSources` write files matching the timestamp-free per-highlight format while preserving frontmatter `exported_at`. → Pinned in **Task 1**.

---

## File Structure

```text
Sources/
└── CoreModel/
    └── MarkdownExporter.swift                         # Modify: remove timestampFormatter and per-highlight timestamp formatting in formatSource
Tests/
├── CoreModelTests/
│   └── HighlightMergerAndMarkdownTests.swift          # Modify: add exact format assertions covering all highlight metadata combinations & no timestamps
└── StorageTests/
    └── StorageMergeAndExportTests.swift               # Modify: assert exported file omits per-highlight timestamps while keeping exported_at
```

---

### Task 1: Remove per-highlight timestamps from `MarkdownExporter.formatSource`

**Files:**
- Modify: `Sources/CoreModel/MarkdownExporter.swift:57-85`
- Test: `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift:52-74,120-163`
- Test: `Tests/StorageTests/StorageMergeAndExportTests.swift:202-249`

**Interfaces:**
- Unchanged public signature: `MarkdownExporter.formatSource(_ source: Source, highlights: [HighlightDetail], exportedAt: Date = Date()) -> String`
- Consumed by: `ExportService.exportSource`, `ExportService.exportAllSources`

- [ ] **Step 1: Write failing tests in `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift` and `Tests/StorageTests/StorageMergeAndExportTests.swift`**

1. In `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`, add a new test `sourceExportOmitsPerHighlightTimestamps()`:

```swift
    @Test("MarkdownExporter omits per-highlight timestamps across untagged, tagged, and noted highlights")
    func sourceExportOmitsPerHighlightTimestamps() {
        let src = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://example.com/ai",
            title: "Generative AI Guide",
            url: "https://example.com/ai",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: Date(timeIntervalSince1970: 1000),
            updatedAt: Date(timeIntervalSince1970: 1000)
        )
        let h1 = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "First quote", note: "", createdAt: Date(timeIntervalSince1970: 1_700_000_000), updatedAt: Date(timeIntervalSince1970: 1_700_000_000)),
            source: src,
            tags: []
        )
        let h2 = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Second quote", note: "", createdAt: Date(timeIntervalSince1970: 1_700_000_060), updatedAt: Date(timeIntervalSince1970: 1_700_000_060)),
            source: src,
            tags: [Tag(name: "   ", normalizedName: "")]
        )
        let h3 = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Third quote", note: "Key insight", createdAt: Date(timeIntervalSince1970: 1_700_000_120), updatedAt: Date(timeIntervalSince1970: 1_700_000_120)),
            source: src,
            tags: []
        )
        let h4 = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Fourth quote", note: "", createdAt: Date(timeIntervalSince1970: 1_700_000_180), updatedAt: Date(timeIntervalSince1970: 1_700_000_180)),
            source: src,
            tags: [Tag(name: "ai", normalizedName: "ai"), Tag(name: "llm", normalizedName: "llm")]
        )
        let h5 = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Fifth quote", note: "Follow up", createdAt: Date(timeIntervalSince1970: 1_700_000_240), updatedAt: Date(timeIntervalSince1970: 1_700_000_240)),
            source: src,
            tags: [Tag(name: "reading", normalizedName: "reading")]
        )

        let doc = MarkdownExporter.formatSource(
            src,
            highlights: [h5, h3, h1, h4, h2],
            exportedAt: Date(timeIntervalSince1970: 1_700_000_500)
        )

        let expected = """
        ---
        title: "Generative AI Guide"
        source_type: web
        url: "https://example.com/ai"
        app: "Web Browser"
        tags: [ai, llm, reading]
        exported_at: "2023-11-14T22:21:40Z"
        ---

        # Generative AI Guide

        > First quote

        ---

        > Second quote

        ---

        > Third quote

        **Note:** Key insight

        ---

        > Fourth quote

        `#ai` `#llm`

        ---

        > Fifth quote

        **Note:** Follow up

        `#reading`
        """ + "\n"

        #expect(doc == expected)
    }
```

2. In `Tests/StorageTests/StorageMergeAndExportTests.swift`, in `exportSingleSourceAndMissingSource()` (around line 240), add assertions verifying the exported file retains `exported_at:` in frontmatter and omits per-highlight timestamps (`!content.contains(" · ")` and `content.contains("> First quote\n\n**Note:** First note\n\n`#swift`\n\n---\n\n> Second quote\n\n**Note:** Second note\n\n`#actors`\n")`).

- [ ] **Step 2: Run the new tests to verify they fail (RED)**

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter sourceExportOmitsPerHighlightTimestamps`
Expected: FAIL because `MarkdownExporter.formatSource` currently appends `yyyy-MM-dd HH:mm` (and ` · yyyy-MM-dd HH:mm` after tags) to every highlight block.

- [ ] **Step 3: Remove per-highlight timestamp formatting in `Sources/CoreModel/MarkdownExporter.swift`**

In `Sources/CoreModel/MarkdownExporter.swift` (lines 57-85):
- Remove `timestampFormatter` (`DateFormatter`) and `let timestamp = ...`.
- When `!formattedTags.isEmpty`, append `formattedTags.joined(separator: " ")` directly (no ` · \(timestamp)`).
- Remove the `else` branch that appended `timestamp`.
- Keep sorting (`createdAt`, `id.uuidString`), YAML frontmatter (including `exported_at`), `# heading`, `blockquote`, `**Note:**`, `\n\n---\n\n` separator, and trailing `\n` unchanged.

- [ ] **Step 4: Run targeted and full test suite (0 warnings) and bundle app**

Run:
1. `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` → Expected: all tests PASS with 0 compiler warnings in `Sources/` and `Tests/`.
2. `./scripts/bundle-app.sh` → Expected: exits 0 and builds `build/JustHighlights.app`.

- [ ] **Step 5: Commit Task 1**

```bash
git add Sources/CoreModel/MarkdownExporter.swift \
  Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift \
  Tests/StorageTests/StorageMergeAndExportTests.swift
git commit -m "feat(export): remove per-highlight timestamps from exported Markdown"
```
