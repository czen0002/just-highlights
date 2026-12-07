# JustHighlights v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build JustHighlights v1, a lightweight, local-first native macOS reading highlights & notes app with cross-app hotkey capture, source-grouped three-column library, drag-to-merge focus board with lossless undo, and Markdown export.

**Architecture:** Five unidirectional SwiftPM library targets (`CoreModel` → `Storage` / `CaptureEngine` → `CaptureCoordinator` → `JustHighlightsUI`) plus a thin `@main` executable target (`JustHighlightsApp`) and an `.app` bundling script. All system APIs (AXUIElement, NSPasteboard, CGEvent, AppleScript) and SQLite persistence sit behind protocols so unit tests run hermetically via `swift test` with Swift Testing (`import Testing`) and in-memory SQLite.

**Tech Stack:** Swift 5.10+ (SwiftPM, Command Line Tools compatible), SwiftUI + AppKit (`NSPanel`, `MenuBarExtra`, `NavigationSplitView`), SQLite via `GRDB.swift` (`>= 6.29.3`, WAL + FTS5 `trigram`), `KeyboardShortcuts` (`>= 2.2.0`), Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-07-justhighlights-v1-design.md`

---

## Global Constraints

- **Platform & distribution:** macOS 14.0 (Sonoma) minimum; non-sandboxed standalone distribution (no App Sandbox entitlements).
- **Build & test toolchain:** Must build and test cleanly via `swift build` and `swift test` using Apple Command Line Tools (`import Testing`, NOT `XCTest`), and also open directly in Xcode via `Package.swift`.
- **Database path:** `~/Library/Application Support/JustHighlights/library.sqlite`, SQLite WAL mode + foreign keys enabled.
- **Default shortcuts:** `⌥⇧H` (silent capture), `⌥⇧N` (capture & annotate), `⌘2` (toggle List ↔ Focus Board), `⌘Z` / `⇧⌘Z` (undo / redo merge).
- **Exact behavioral constants:** Toast auto-dismiss `2.5s` (paused on hover); pasteboard poll interval `15ms`, timeout `250ms`; duplicate capture window `3.0s`; short-query `LIKE` fallback for queries `< 3` characters, FTS5 `trigram` for `>= 3` characters; merge quote/note separator `"\n\n"`; clipboard restore marks `org.nspasteboard.TransientType`.
- **Exact user-facing Chinese messages:** Empty capture toast `"未检测到选中文本"`; dedup toast `"该高亮已保存"`; cross-source merge rejection `"仅支持合并同一来源的高亮"`; Toast actions `"添加批注"` and `"撤销"`.
- **Dependency direction:** Strictly `JustHighlightsApp` → `JustHighlightsUI` → `CaptureCoordinator` → (`CaptureEngine`, `Storage`) → `CoreModel`; lower layers never import upper layers.
- **v1 Non-Goals:** No CloudKit/cloud sync, no freeform `(x, y)` whiteboard canvas, no spaced repetition, no AI summarization, no OCR, no browser extension.

## Review Focus

1. **FTS5 special syntax in user search queries** (e.g., `C++`, `"fault"`, `foo:bar`, `OR`, whitespace-only): unescaped user text throws SQLite FTS5 syntax errors; queries must sanitize/quote FTS5 tokens safely and treat whitespace-only queries as unfiltered. → Pinned in **Task 4**.
2. **PDF line-break cleanup on CRLF (`\r\n`) and mixed CJK/Latin wraps** (e.g., `"分布式\r\n系统\r\nSystem\r\n设计"`, `"reliabil-\r\nity"`): failing to normalize `\r\n` first breaks `\n\n` paragraph preservation, and CJK-to-CJK joins must not insert spaces while CJK-to-Latin / Latin-to-Latin joins insert a single space. → Pinned in **Task 1**.
3. **Clipboard preservation with multi-UTI / non-text items and on fallback timeout**: if the user's clipboard holds an image or multi-representation item and simulated `⌘+C` times out or fails, `TextExtractor` must still restore all original items with `org.nspasteboard.TransientType` via guaranteed cleanup. → Pinned in **Task 6**.
4. **Filename sanitization & collision handling during Markdown export** (titles containing `/`, `:`, `\0`, leading `.`, >100 chars, or duplicate titles across two sources): export must produce valid macOS filenames and disambiguate duplicates with deterministic short suffixes without overwriting. → Pinned in **Task 2** and **Task 5**.
5. **Merge ordering & full Undo/Redo FTS5 consistency** (drag merge keeps `target` before `dropped`; N-item multi-select sorts by `createdAt` ascending; `⌘Z` restores original IDs, timestamps, notes, tags, AND FTS5 index entries so searching finds separated items again). → Pinned in **Task 5** and **Task 11**.

---

## File Structure

```text
JustHighlights/
├── .gitignore
├── Package.swift
├── AppSupport/
│   └── Info.plist                                   # Bundle ID, NSAppleEventsUsageDescription, version
├── scripts/
│   └── bundle-app.sh                                # Builds release/debug binary into JustHighlights.app + codesign
├── Sources/
│   ├── CoreModel/
│   │   ├── Models.swift                             # Source, Highlight, Tag, CapturedPayload, MergeSnapshot, MergeError
│   │   ├── PDFTextCleaner.swift                     # Pure PDF hard-wrap & hyphenation cleaner
│   │   ├── URLNormalizer.swift                      # URL tracking-param stripping & canonical_key builder
│   │   ├── HighlightMerger.swift                    # Pure merge computation for drag (2) & multi-select (N)
│   │   └── MarkdownExporter.swift                   # Single-highlight Copy MD, source Frontmatter MD, safe filenames
│   ├── Storage/
│   │   ├── DatabaseManager.swift                    # SQLite WAL/FK setup & GRDB DatabaseMigrator (5 tables)
│   │   ├── SearchQueryBuilder.swift                 # FTS5 trigram token escaper & <3-char LIKE predicate builder
│   │   ├── HighlightRepository.swift                # HighlightRepository protocol + filter/DTO types
│   │   ├── SQLiteHighlightRepository.swift          # Concrete GRDB implementation + atomic merge/restore + FTS sync
│   │   └── ExportService.swift                      # Writes single-source & all-sources .md files collision-safely
│   ├── CaptureEngine/
│   │   ├── AccessibilityClient.swift                # Protocol + live AXUIElement wrapper + permission check
│   │   ├── PasteboardClient.swift                   # Protocol + live NSPasteboard multi-UTI backup/restore
│   │   ├── KeyEventPoster.swift                     # Protocol + live CGEvent .maskCommand-isolated Cmd+C poster
│   │   ├── TextExtractor.swift                      # Dual-channel AX -> simulated Cmd+C fallback extractor
│   │   ├── SourceAdapter.swift                      # SourceAdapter protocol + FrontmostAppInfo + AppleScriptRunner protocol
│   │   ├── BrowserAdapters.swift                    # SafariAdapter, ChromiumAdapter, FirefoxAdapter
│   │   ├── PDFAndGenericAdapters.swift              # PDFReaderAdapter, GenericWindowAdapter
│   │   ├── SourceResolver.swift                     # Bundle-ID router across adapters
│   │   └── HotkeyService.swift                      # Protocol + KeyboardShortcuts wrapper (⌥⇧H / ⌥⇧N)
│   ├── CaptureCoordinator/
│   │   ├── AppSettings.swift                        # UserDefaults-backed settings (PDF clean, Dock icon, onboarding)
│   │   └── CaptureCoordinator.swift                 # Orchestrates hotkey -> capture -> 3s dedup -> save -> CaptureEvent
│   ├── JustHighlightsUI/
│   │   ├── AppState.swift                           # Top-level wiring, live event handling, recent highlights
│   │   ├── ViewModels/
│   │   │   └── LibraryViewModel.swift               # Filters, search, List<->Board column memory, drag/multi merge + UndoManager
│   │   ├── Panels/
│   │   │   ├── ToastPanelController.swift           # Non-activating NSPanel toast (2.5s, hover pause, Annotate/Undo)
│   │   │   └── QuickNotePanelController.swift       # Floating panel for note/tags/source title (⌘Enter / Esc)
│   │   └── Views/
│   │       ├── MenuBarView.swift                    # MenuBarExtra content (recent 5, open window, settings, status)
│   │       ├── MainWindowView.swift                 # NavigationSplitView + toolbar + List/Board switch (⌘2)
│   │       ├── SidebarView.swift                    # All/Unannotated, Sources (context menu), Tags
│   │       ├── HighlightListView.swift              # Vertical card list, search bar, ⌘ multi-select merge
│   │       ├── HighlightInspectorView.swift         # Right inspector: quote/note/tags edit, Copy MD, Open/Reveal
│   │       ├── BoardGridView.swift                  # Adaptive 3-4 col LazyVGrid + .draggable/.dropDestination merge
│   │       ├── QuickEditHighlightSheet.swift        # Compact edit sheet opened on board card double-click
│   │       ├── OnboardingView.swift                 # 2-step AX permission polling + shortcut trial text
│   │       └── SettingsView.swift                   # Shortcut recorders, PDF clean toggle, Dock toggle, permission status
│   └── JustHighlightsApp/
│       └── JustHighlightsApp.swift                  # @main SwiftUI App wiring MenuBarExtra, WindowGroup, Settings
└── Tests/
    ├── CoreModelTests/
    │   ├── CoreModelUtilitiesTests.swift
    │   └── HighlightMergerAndMarkdownTests.swift
    ├── StorageTests/
    │   ├── StorageCRUDTests.swift
    │   ├── StorageSearchTests.swift
    │   └── StorageMergeAndExportTests.swift
    ├── CaptureEngineTests/
    │   ├── TextExtractorTests.swift
    │   └── SourceResolverTests.swift
    ├── CaptureCoordinatorTests/
    │   └── CaptureCoordinatorTests.swift
    └── JustHighlightsUITests/
        └── LibraryViewModelAndBoardTests.swift
```

---

### Task 1: Project Scaffold, `CoreModel` Entities, `PDFTextCleaner` & `URLNormalizer`

**Files:**
- Create: `.gitignore`
- Create: `Package.swift`
- Create: `Sources/CoreModel/Models.swift`
- Create: `Sources/CoreModel/PDFTextCleaner.swift`
- Create: `Sources/CoreModel/URLNormalizer.swift`
- Test: `Tests/CoreModelTests/CoreModelUtilitiesTests.swift`

**Interfaces:**
- Consumes: `Foundation` only.
- Produces:
  - `public enum SourceKind: String, Codable, Sendable, CaseIterable { case web, pdf, app }`
  - `public struct Source: Identifiable, Hashable, Codable, Sendable` with `id: UUID`, `kind: SourceKind`, `canonicalKey: String`, `title: String`, `url: String?`, `filePath: String?`, `appName: String`, `appBundleID: String`, `createdAt: Date`, `updatedAt: Date`
  - `public struct Tag: Identifiable, Hashable, Codable, Sendable` with `id: UUID`, `name: String`, `normalizedName: String`, and `public static func normalize(_ raw: String) -> (name: String, normalized: String)?`
  - `public struct Highlight: Identifiable, Hashable, Codable, Sendable` with `id: UUID`, `sourceID: UUID`, `quote: String`, `note: String`, `createdAt: Date`, `updatedAt: Date`
  - `public struct HighlightDetail: Identifiable, Hashable, Sendable` with `highlight: Highlight`, `source: Source`, `tags: [Tag]` (`var id: UUID { highlight.id }`)
  - `public struct CapturedSource: Hashable, Sendable` with `kind: SourceKind`, `title: String`, `url: String?`, `filePath: String?`, `appName: String`, `appBundleID: String`, `canonicalKey: String`
  - `public struct CapturedPayload: Hashable, Sendable` with `quote: String`, `source: CapturedSource`, `capturedAt: Date`
  - `public struct HighlightSnapshot: Hashable, Sendable` with `highlight: Highlight`, `tagIDs: [UUID]`
  - `public struct HighlightMergeSnapshot: Hashable, Sendable` with `targetBefore: HighlightSnapshot`, `removedBefore: [HighlightSnapshot]`, `mergedTargetID: UUID`
  - `public enum MergeError: Error, Equatable, Sendable { case insufficientHighlights, duplicateHighlightIDs, differentSources }`
  - `public enum PDFTextCleaner { public static func clean(_ text: String) -> String }`
  - `public enum URLNormalizer { public static func normalizeURL(_ raw: String) -> String?; public static func canonicalKey(kind: SourceKind, url: String?, filePath: String?, appBundleID: String, cleanedTitle: String) -> String }`

- [ ] **Step 1: Create `.gitignore` and `Package.swift` with initial `CoreModel` target & `CoreModelTests`**

Create `.gitignore` ignoring `.build/`, `.swiftpm/`, `.DS_Store`, `build/`, `*.xcodeproj`, `DerivedData/`.
Create `Package.swift` with `swift-tools-version: 5.10`, `platforms: [.macOS(.v14)]`, dependencies `GRDB.swift` (`from: "6.29.3"`) and `KeyboardShortcuts` (`from: "2.2.0"`), and initial `CoreModel` + `CoreModelTests` targets (subsequent tasks append their targets to `Package.swift`).

- [ ] **Step 2: Write failing tests in `Tests/CoreModelTests/CoreModelUtilitiesTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel

@Suite("CoreModel Utilities")
struct CoreModelUtilitiesTests {
    @Test("PDFTextCleaner joins English hyphenation, preserves paragraphs, handles CRLF and CJK/Latin boundaries")
    func pdfCleanerBehavior() {
        let input = "  reliabil-\r\nity means work-\ning well.\r\n\r\n分布式\r\n系统\nSystem\n设计  "
        let cleaned = PDFTextCleaner.clean(input)
        #expect(cleaned == "reliability means working well.\n\n分布式系统 System 设计")
    }

    @Test("PDFTextCleaner trims blank-only lines inside paragraphs and outer whitespace")
    func pdfCleanerWhitespace() {
        let input = "\n  Line one   \nLine two\n \nLine three  \n"
        #expect(PDFTextCleaner.clean(input) == "Line one Line two\n\nLine three")
    }

    @Test("URLNormalizer strips fragment and tracking params and sorts remaining query params")
    func urlNormalizerStripsTracking() {
        let raw = "HTTPS://Example.COM/articles/a?z=2&utm_source=x&fbclid=1&gclid=2&spm=3&ref=hn&a=1#section-2"
        #expect(URLNormalizer.normalizeURL(raw) == "https://example.com/articles/a?a=1&z=2")
    }

    @Test("Canonical key rules cover web, pdf with path, pdf fallback, and app")
    func canonicalKeys() {
        #expect(URLNormalizer.canonicalKey(kind: .web, url: "https://A.com/p?utm_medium=m#top", filePath: nil, appBundleID: "com.apple.Safari", cleanedTitle: "T") == "web:https://a.com/p")
        #expect(URLNormalizer.canonicalKey(kind: .pdf, url: nil, filePath: "/Users/test/Books/../Books/DDIA.pdf", appBundleID: "com.readdle.PDFExpert-Mac", cleanedTitle: "DDIA") == "file:/Users/test/Books/DDIA.pdf")
        #expect(URLNormalizer.canonicalKey(kind: .pdf, url: nil, filePath: nil, appBundleID: "org.zotero.zotero", cleanedTitle: "Paper") == "app:org.zotero.zotero:Paper")
        #expect(URLNormalizer.canonicalKey(kind: .app, url: nil, filePath: nil, appBundleID: "com.apple.Notes", cleanedTitle: "Scratch") == "app:com.apple.Notes:Scratch")
    }

    @Test("Tag normalization strips leading # and whitespace, lowercases normalizedName")
    func tagNormalization() {
        let result = Tag.normalize("  #Distributed-Systems  ")
        #expect(result?.name == "Distributed-Systems")
        #expect(result?.normalized == "distributed-systems")
        #expect(Tag.normalize("  ###  ") == nil)
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter CoreModelUtilitiesTests`
Expected: FAIL because `CoreModel` source files do not yet exist.

- [ ] **Step 4: Implement `Models.swift`, `PDFTextCleaner.swift`, and `URLNormalizer.swift`**

- `Models.swift`: Define all structs/enums in `Produces`. `Tag.normalize(_:)` trims whitespace, strips all leading `#`, trims again, returns `nil` if empty, otherwise `(name, name.lowercased())`.
- `PDFTextCleaner.swift`: Normalize `\r\n` and `\r` to `\n`; split paragraphs on `\n[ \t]*\n+`; inside each paragraph strip trailing spaces per line, replace regex `([A-Za-z])-\n([A-Za-z])` with `$1$2`, then join remaining single `\n` with `""` when both adjacent scalars are CJK (`0x4E00...0x9FFF`, `0x3400...0x4DBF`, `0x3000...0x303F`, `0xFF00...0xFFEF`) and `" "` otherwise; rejoin paragraphs with `"\n\n"` and trim outer whitespace.
- `URLNormalizer.swift`: Use `URLComponents`; lowercase `scheme` and `host`; set `fragment = nil`; drop query items where lowercased name starts with `"utm_"` or is in `["fbclid", "gclid", "spm", "ref"]`; sort remaining query items by `(name, value ?? "")` (set `queryItems = nil` if empty); for `filePath` use `(path as NSString).standardizingPath`.

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --filter CoreModelUtilitiesTests`
Expected: PASS (5/5 tests pass).

- [ ] **Step 6: Commit**

```bash
git add .gitignore Package.swift Sources/CoreModel Tests/CoreModelTests
git commit -m "feat(core): scaffold SwiftPM package with CoreModel, PDFTextCleaner, and URLNormalizer"
```

---

### Task 2: `CoreModel` `HighlightMerger` & `MarkdownExporter`

**Files:**
- Create: `Sources/CoreModel/HighlightMerger.swift`
- Create: `Sources/CoreModel/MarkdownExporter.swift`
- Test: `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`

**Interfaces:**
- Consumes: `Source`, `SourceKind`, `Highlight`, `Tag`, `HighlightDetail`, `MergeError` from Task 1.
- Produces:
  - `public struct MergedHighlightContent: Equatable, Sendable` with `targetID: UUID`, `removedIDs: [UUID]`, `quote: String`, `note: String`, `tagIDs: [UUID]`
  - `public enum HighlightMerger`:
    - `public static func mergeDrag(target: HighlightDetail, dropped: HighlightDetail) throws -> MergedHighlightContent`
    - `public static func mergeSelection(_ items: [HighlightDetail]) throws -> MergedHighlightContent`
  - `public enum MarkdownExporter`:
    - `public static func formatSingle(_ detail: HighlightDetail) -> String`
    - `public static func formatSource(_ source: Source, highlights: [HighlightDetail], exportedAt: Date) -> String`
    - `public static func safeFileName(forTitle title: String, existingNames: Set<String>) -> String`

- [ ] **Step 1: Write failing tests in `Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel

@Suite("HighlightMerger & MarkdownExporter")
struct HighlightMergerAndMarkdownTests {
    @Test("Drag merge joins target then dropped with blank line, merges notes and deduplicates tags")
    func dragMerge() throws {
        let src = Source(id: UUID(), kind: .pdf, canonicalKey: "file:/a.pdf", title: "Book.pdf", url: nil, filePath: "/a.pdf", appName: "PDF Expert", appBundleID: "b", createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
        let t1 = Tag(id: UUID(), name: "arch", normalizedName: "arch")
        let t2 = Tag(id: UUID(), name: "sys", normalizedName: "sys")
        let target = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "First.", note: "Note A", createdAt: Date(timeIntervalSince1970: 20), updatedAt: Date(timeIntervalSince1970: 20)), source: src, tags: [t1])
        let dropped = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Second.", note: "Note B", createdAt: Date(timeIntervalSince1970: 10), updatedAt: Date(timeIntervalSince1970: 10)), source: src, tags: [t1, t2])

        let merged = try HighlightMerger.mergeDrag(target: target, dropped: dropped)
        #expect(merged.targetID == target.id)
        #expect(merged.removedIDs == [dropped.id])
        #expect(merged.quote == "First.\n\nSecond.")
        #expect(merged.note == "Note A\n\nNote B")
        #expect(Set(merged.tagIDs) == Set([t1.id, t2.id]))
    }

    @Test("Multi-select merge sorts by createdAt ascending and skips empty notes")
    func multiSelectMergeOrder() throws {
        let src = Source(id: UUID(), kind: .web, canonicalKey: "web:https://a.com", title: "A", url: "https://a.com", filePath: nil, appName: "Safari", appBundleID: "s", createdAt: Date(), updatedAt: Date())
        let hLate = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "C", note: "", createdAt: Date(timeIntervalSince1970: 300), updatedAt: Date(timeIntervalSince1970: 300)), source: src, tags: [])
        let hEarly = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "A", note: "N1", createdAt: Date(timeIntervalSince1970: 100), updatedAt: Date(timeIntervalSince1970: 100)), source: src, tags: [])
        let hMid = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "B", note: "  ", createdAt: Date(timeIntervalSince1970: 200), updatedAt: Date(timeIntervalSince1970: 200)), source: src, tags: [])

        let merged = try HighlightMerger.mergeSelection([hLate, hEarly, hMid])
        #expect(merged.targetID == hEarly.id)
        #expect(merged.quote == "A\n\nB\n\nC")
        #expect(merged.note == "N1")
        #expect(merged.removedIDs == [hMid.id, hLate.id])
    }

    @Test("Merge rejects different sources and duplicate IDs")
    func mergeValidationErrors() {
        let s1 = Source(id: UUID(), kind: .web, canonicalKey: "web:1", title: "1", url: nil, filePath: nil, appName: "A", appBundleID: "a", createdAt: Date(), updatedAt: Date())
        let s2 = Source(id: UUID(), kind: .web, canonicalKey: "web:2", title: "2", url: nil, filePath: nil, appName: "A", appBundleID: "a", createdAt: Date(), updatedAt: Date())
        let d1 = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: s1.id, quote: "1", note: "", createdAt: Date(), updatedAt: Date()), source: s1, tags: [])
        let d2 = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: s2.id, quote: "2", note: "", createdAt: Date(), updatedAt: Date()), source: s2, tags: [])

        #expect(throws: MergeError.differentSources) {
            try HighlightMerger.mergeDrag(target: d1, dropped: d2)
        }
        #expect(throws: MergeError.duplicateHighlightIDs) {
            try HighlightMerger.mergeDrag(target: d1, dropped: d1)
        }
    }

    @Test("MarkdownExporter formats single highlight copy and omits empty note/tags")
    func singleMarkdownFormat() {
        let src = Source(id: UUID(), kind: .pdf, canonicalKey: "file:/Users/u/DDIA.pdf", title: "DDIA.pdf", url: nil, filePath: "/Users/u/DDIA.pdf", appName: "PDF Expert", appBundleID: "b", createdAt: Date(), updatedAt: Date())
        let detail = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Line 1\n\nLine 2", note: "Thought", createdAt: Date(), updatedAt: Date()),
            source: src,
            tags: [Tag(id: UUID(), name: "sys", normalizedName: "sys")]
        )
        let md = MarkdownExporter.formatSingle(detail)
        #expect(md.contains("> Line 1\n>\n> Line 2"))
        #expect(md.contains("批注：Thought"))
        #expect(md.contains("#sys"))
        #expect(md.contains("— [DDIA.pdf](file:///Users/u/DDIA.pdf)"))

        let minimal = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Solo", note: "", createdAt: Date(), updatedAt: Date()), source: src, tags: [])
        let minimalMD = MarkdownExporter.formatSingle(minimal)
        #expect(!minimalMD.contains("批注："))
        #expect(!minimalMD.contains("#"))
    }

    @Test("MarkdownExporter formats source document with YAML frontmatter and safe collision-free filenames")
    func sourceExportAndSafeFileNames() {
        let src = Source(id: UUID(), kind: .web, canonicalKey: "web:https://x.com", title: "A/B:C \"Quote\"", url: "https://x.com", filePath: nil, appName: "Safari", appBundleID: "s", createdAt: Date(timeIntervalSince1970: 1000), updatedAt: Date(timeIntervalSince1970: 1000))
        let d = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Q1", note: "N1", createdAt: Date(timeIntervalSince1970: 1000), updatedAt: Date(timeIntervalSince1970: 1000)), source: src, tags: [Tag(id: UUID(), name: "reading", normalizedName: "reading")])
        let doc = MarkdownExporter.formatSource(src, highlights: [d], exportedAt: Date(timeIntervalSince1970: 2000))
        #expect(doc.hasPrefix("---\n"))
        #expect(doc.contains("source_type: web"))
        #expect(doc.contains("url: \"https://x.com\""))
        #expect(doc.contains("tags: [reading]"))
        #expect(doc.contains("> Q1"))
        #expect(doc.contains("**Note:** N1"))

        let f1 = MarkdownExporter.safeFileName(forTitle: ".hidden/a:b\0c", existingNames: [])
        #expect(!f1.hasPrefix("."))
        #expect(!f1.contains("/"))
        #expect(!f1.contains(":"))
        #expect(f1.hasSuffix(".md"))

        let f2 = MarkdownExporter.safeFileName(forTitle: ".hidden/a:b\0c", existingNames: [f1])
        #expect(f2 != f1)
        #expect(f2.hasSuffix("-2.md"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter HighlightMergerAndMarkdownTests`
Expected: FAIL with missing `HighlightMerger` / `MarkdownExporter`.

- [ ] **Step 3: Implement `HighlightMerger.swift` and `MarkdownExporter.swift`**

- `HighlightMerger`: Validate `items.count >= 2` (`insufficientHighlights`), all unique IDs (`duplicateHighlightIDs`), all equal `sourceID` (`differentSources`). `mergeDrag` preserves `[target, dropped]` order; `mergeSelection` sorts by `(createdAt, id.uuidString)` ascending. Join quotes with `"\n\n"`; join non-empty trimmed notes with `"\n\n"`; union tag IDs preserving first-seen order.
- `MarkdownExporter`:
  - Prefix every line of `quote` with `"> "` (or `">"` on empty lines) so multi-paragraph quotes render as one Markdown blockquote.
  - `formatSingle` follows Spec §4.5 (`批注：...`, `#tag`, `— [title](url or file://...)` or `— title` when neither exists).
  - `formatSource` emits YAML frontmatter (`title` YAML-escaped, `source_type`, `url` or `file` when present, `app`, `tags` sorted unique, ISO-8601 `exported_at`), `# <title>`, then highlights sorted by `createdAt` ascending separated by `---`.
  - `safeFileName`: replace `/`, `:`, `\0`, newlines with `-`, strip leading `.`, collapse whitespace, truncate stem to 80 characters, fallback to `"Untitled"` if empty; append `.md`, or `-2.md`, `-3.md`, … while present in `existingNames`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter HighlightMergerAndMarkdownTests`
Expected: PASS (5/5 tests pass).

- [ ] **Step 5: Commit**

```bash
git add Sources/CoreModel Tests/CoreModelTests
git commit -m "feat(core): add HighlightMerger and MarkdownExporter with safe filenames"
```

---

### Task 3: `Storage` Database Schema, Migrations & CRUD

**Files:**
- Modify: `Package.swift` (add `Storage` and `StorageTests` targets)
- Create: `Sources/Storage/DatabaseManager.swift`
- Create: `Sources/Storage/HighlightRepository.swift`
- Create: `Sources/Storage/SQLiteHighlightRepository.swift`
- Test: `Tests/StorageTests/StorageCRUDTests.swift`

**Interfaces:**
- Consumes: `CoreModel` (`Source`, `SourceKind`, `Highlight`, `Tag`, `HighlightDetail`, `CapturedPayload`, `HighlightMergeSnapshot`, `MergeError`), `GRDB`.
- Produces:
  - `public final class DatabaseManager: Sendable` with `public static func openOnDisk(at url: URL? = nil) throws -> DatabaseManager` (default `~/Library/Application Support/JustHighlights/library.sqlite`), `public static func openInMemory() throws -> DatabaseManager`, and `public let dbWriter: any DatabaseWriter`
  - `public struct SourceSummary: Identifiable, Hashable, Sendable` with `source: Source`, `highlightCount: Int`
  - `public struct TagSummary: Identifiable, Hashable, Sendable` with `tag: Tag`, `highlightCount: Int`
  - `public enum HighlightFilter: Hashable, Sendable { case all, unannotated, source(UUID), tag(UUID) }`
  - `public protocol HighlightRepository: Sendable`:
    - `func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail`
    - `func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail]`
    - `func fetchHighlight(id: UUID) throws -> HighlightDetail?`
    - `func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail]`
    - `func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail`
    - `func deleteHighlight(id: UUID) throws`
    - `func fetchSourceSummaries() throws -> [SourceSummary]`
    - `func fetchTagSummaries() throws -> [TagSummary]`
    - `func fetchCounts() throws -> (all: Int, unannotated: Int)`
    - `func renameSource(id: UUID, newTitle: String) throws`
    - `func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws`
    - `func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws`
    - `func deleteSource(id: UUID) throws`
    - `func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)`
    - `func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot)`
    - `func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail]`

- [ ] **Step 1: Add `Storage` and `StorageTests` targets to `Package.swift`**

Add `.target(name: "Storage", dependencies: ["CoreModel", .product(name: "GRDB", package: "GRDB.swift")])` and `.testTarget(name: "StorageTests", dependencies: ["Storage", "CoreModel"])`.

- [ ] **Step 2: Write failing CRUD tests in `Tests/StorageTests/StorageCRUDTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel
@testable import Storage

@Suite("Storage CRUD & Source Grouping")
struct StorageCRUDTests {
    @Test("Captures with same canonicalKey merge into one source and maintain counts")
    func sourceAutoGrouping() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .web, title: "Post", url: "https://a.com/p", filePath: nil, appName: "Safari", appBundleID: "com.apple.Safari", canonicalKey: "web:https://a.com/p")

        let d1 = try repo.saveCaptured(CapturedPayload(quote: "Q1", source: src, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["#Swift"])
        let d2 = try repo.saveCaptured(CapturedPayload(quote: "Q2", source: src, capturedAt: Date(timeIntervalSince1970: 20)), note: "Has note", tagNames: ["swift", "macOS"])

        #expect(d1.source.id == d2.source.id)
        let sources = try repo.fetchSourceSummaries()
        #expect(sources.count == 1)
        #expect(sources[0].highlightCount == 2)
        let counts = try repo.fetchCounts()
        #expect(counts.all == 2)
        #expect(counts.unannotated == 1)
        let tags = try repo.fetchTagSummaries()
        #expect(tags.map(\.tag.normalizedName).sorted() == ["macos", "swift"])
    }

    @Test("Update highlight, rename source, merge two sources, and cascade delete")
    func editAndMergeSources() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let sA = CapturedSource(kind: .pdf, title: "Old.pdf", url: nil, filePath: "/a.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/a.pdf")
        let sB = CapturedSource(kind: .pdf, title: "New.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "skim", canonicalKey: "file:/b.pdf")

        let hA = try repo.saveCaptured(CapturedPayload(quote: "QA", source: sA, capturedAt: Date()), note: "", tagNames: ["t1"])
        let hB = try repo.saveCaptured(CapturedPayload(quote: "QB", source: sB, capturedAt: Date()), note: "", tagNames: ["t2"])

        let updated = try repo.updateHighlight(id: hA.id, quote: "QA-edited", note: "NoteA", tagNames: ["t3"])
        #expect(updated.highlight.quote == "QA-edited")
        #expect(updated.tags.map(\.normalizedName) == ["t3"])

        try repo.renameSource(id: hB.source.id, newTitle: "Renamed.pdf")
        try repo.mergeSources(from: hA.source.id, into: hB.source.id)

        let sources = try repo.fetchSourceSummaries()
        #expect(sources.count == 1)
        #expect(sources[0].source.title == "Renamed.pdf")
        #expect(sources[0].highlightCount == 2)

        try repo.deleteSource(id: hB.source.id)
        #expect(try repo.fetchCounts().all == 0)
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter StorageCRUDTests`
Expected: FAIL because `Storage` files do not exist yet.

- [ ] **Step 4: Implement `DatabaseManager.swift`, `HighlightRepository.swift`, and CRUD methods in `SQLiteHighlightRepository.swift`**

- `DatabaseManager`: Configure GRDB `Configuration` with `foreignKeysEnabled = true`; on disk use `DatabasePool` (which enables WAL automatically) and create parent directory `~/Library/Application Support/JustHighlights`; in memory use `DatabaseQueue`. Run `DatabaseMigrator` migration `"v1_initial"` creating exact 5 tables from Spec §4.1 (`sources`, `highlights`, `tags`, `highlight_tags`, `highlights_fts USING fts5(highlight_id UNINDEXED, quote, note, source_title, tokenize = 'trigram')`).
- `SQLiteHighlightRepository`: Implement all CRUD, filter (`all`, `unannotated`, `source`, `tag`), source upsert by `canonical_key`, tag normalization + orphan tag cleanup on delete/update, and `highlights_fts` upsert/delete helpers inside every write transaction. (Stub `mergeHighlightsDrag` / `mergeHighlightsSelection` / `restoreMergeSnapshot` to be completed in Task 5, and search filtering in Task 4.)

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --filter StorageCRUDTests`
Expected: PASS (2/2 tests pass).

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/Storage Tests/StorageTests
git commit -m "feat(storage): add SQLite schema migrations and HighlightRepository CRUD"
```

---

### Task 4: `Storage` Full-Text Search (FTS5 Trigram + Short-Query Fallback)

**Files:**
- Create: `Sources/Storage/SearchQueryBuilder.swift`
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift`
- Test: `Tests/StorageTests/StorageSearchTests.swift`

**Interfaces:**
- Consumes: `DatabaseManager`, `SQLiteHighlightRepository` from Task 3.
- Produces:
  - `public enum SearchStrategy: Equatable, Sendable { case none, like(pattern: String), fts5(matchExpression: String) }`
  - `public enum SearchQueryBuilder { public static func strategy(for rawQuery: String) -> SearchStrategy }`

- [ ] **Step 1: Write failing search tests in `Tests/StorageTests/StorageSearchTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel
@testable import Storage

@Suite("Storage Full-Text Search")
struct StorageSearchTests {
    @Test("Search supports >=3 char FTS5 trigram in Chinese/English and 1-2 char LIKE fallback")
    func chineseAndEnglishSearch() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .pdf, title: "分布式系统设计", url: nil, filePath: "/ddia.pdf", appName: "Preview", appBundleID: "p", canonicalKey: "file:/ddia.pdf")

        _ = try repo.saveCaptured(CapturedPayload(quote: "Reliability and C++ fault-tolerance", source: src, capturedAt: Date()), note: "核心架构原则", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Unrelated paragraph", source: src, capturedAt: Date()), note: "", tagNames: [])

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "架构").count == 1)      // 2-char Chinese -> LIKE
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "系统设").count == 1)    // 3-char Chinese in source title -> FTS5
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Reliab").count == 1)    // English FTS5
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "   ").count == 2)       // Whitespace -> unfiltered
    }

    @Test("Search safely handles FTS5 special operators and punctuation without throwing")
    func specialCharactersDoNotCrashFTS5() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .web, title: "C++ Notes", url: "https://a.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://a.com")
        _ = try repo.saveCaptured(CapturedPayload(quote: "Learn C++ \"smart:ptr\" OR fail", source: src, capturedAt: Date()), note: "", tagNames: [])

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "C++").count == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "\"smart:ptr\"").count == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "OR NOT : *").count == 0)
    }

    @Test("FTS5 index stays in sync after highlight edit and source rename")
    func ftsStaysInSync() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .web, title: "InitialTitle", url: "https://x.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://x.com")
        let saved = try repo.saveCaptured(CapturedPayload(quote: "OldKeyword", source: src, capturedAt: Date()), note: "", tagNames: [])

        _ = try repo.updateHighlight(id: saved.id, quote: "FreshKeyword", note: "", tagNames: [])
        try repo.renameSource(id: saved.source.id, newTitle: "UpdatedSourceTitle")

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "OldKeyword").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "FreshKeyword").count == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "UpdatedSourceTitle").count == 1)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter StorageSearchTests`
Expected: FAIL because `SearchQueryBuilder` and search filtering are not yet implemented.

- [ ] **Step 3: Implement `SearchQueryBuilder.swift` and wire it into `SQLiteHighlightRepository.fetchHighlights`**

- `SearchQueryBuilder.strategy(for:)`: Trim whitespace; if empty return `.none`; if `trimmed.count < 3` escape `%`, `_`, `\` and return `.like(pattern: "%\(escaped)%")` using `ESCAPE '\'`; if `trimmed.count >= 3`, split on whitespace into tokens — if every token has `< 3` characters (e.g. `"C++"` is 3 chars so it uses FTS5, while `"OR : *"` has tokens `< 3` chars), quote the whole trimmed query `"..."` with internal `"` doubled (`""`) for FTS5 phrase matching, or join quoted tokens with spaces when all tokens are `>= 3` chars.
- In `SQLiteHighlightRepository`: Join `highlights_fts` for `.fts5`, or filter `quote LIKE ? ESCAPE '\' OR note LIKE ? ESCAPE '\' OR sources.title LIKE ? ESCAPE '\'` for `.like`. Ensure `renameSource` and `mergeSources` refresh `highlights_fts.source_title` for all affected highlights in the same transaction.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter StorageSearchTests`
Expected: PASS (3/3 tests pass).

- [ ] **Step 5: Commit**

```bash
git add Sources/Storage Tests/StorageTests
git commit -m "feat(storage): add trigram FTS5 search with safe escaping and short-query LIKE fallback"
```

---

### Task 5: `Storage` Atomic Highlight Merge, Snapshot Undo/Redo & `ExportService`

**Files:**
- Modify: `Sources/Storage/SQLiteHighlightRepository.swift`
- Create: `Sources/Storage/ExportService.swift`
- Test: `Tests/StorageTests/StorageMergeAndExportTests.swift`

**Interfaces:**
- Consumes: `HighlightMerger`, `MarkdownExporter`, `SQLiteHighlightRepository`.
- Produces:
  - Concrete `mergeHighlightsDrag`, `mergeHighlightsSelection`, `restoreMergeSnapshot` on `SQLiteHighlightRepository`
  - `public enum ExportService`:
    - `public static func exportSource(_ sourceID: UUID, from repo: any HighlightRepository, to fileURL: URL, exportedAt: Date = Date()) throws`
    - `public static func exportAllSources(from repo: any HighlightRepository, to directoryURL: URL, exportedAt: Date = Date()) throws -> [URL]`

- [ ] **Step 1: Write failing tests in `Tests/StorageTests/StorageMergeAndExportTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel
@testable import Storage

@Suite("Storage Merge Undo & Markdown Export")
struct StorageMergeAndExportTests {
    @Test("Drag merge and snapshot restore round-trip preserves IDs, notes, tags, timestamps, and FTS5")
    func dragMergeAndRestoreRoundTrip() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .pdf, title: "DDIA.pdf", url: nil, filePath: "/ddia.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/ddia.pdf")

        let a = try repo.saveCaptured(CapturedPayload(quote: "AlphaClause", source: src, capturedAt: Date(timeIntervalSince1970: 100)), note: "NoteA", tagNames: ["t1"])
        let b = try repo.saveCaptured(CapturedPayload(quote: "BetaClause", source: src, capturedAt: Date(timeIntervalSince1970: 200)), note: "NoteB", tagNames: ["t2"])

        let (merged, snapshot) = try repo.mergeHighlightsDrag(targetID: b.id, droppedID: a.id)
        #expect(merged.id == b.id)
        #expect(merged.highlight.quote == "BetaClause\n\nAlphaClause")
        #expect(merged.highlight.note == "NoteB\n\nNoteA")
        #expect(Set(merged.tags.map(\.normalizedName)) == ["t1", "t2"])
        #expect(try repo.fetchCounts().all == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaClause").count == 1)

        let restored = try repo.restoreMergeSnapshot(snapshot)
        #expect(restored.count == 2)
        #expect(try repo.fetchCounts().all == 2)
        let restoredA = try #require(try repo.fetchHighlight(id: a.id))
        let restoredB = try #require(try repo.fetchHighlight(id: b.id))
        #expect(restoredA.highlight.quote == "AlphaClause")
        #expect(restoredA.highlight.createdAt == a.highlight.createdAt)
        #expect(restoredA.tags.map(\.normalizedName) == ["t1"])
        #expect(restoredB.highlight.quote == "BetaClause")
        #expect(restoredB.tags.map(\.normalizedName) == ["t2"])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "AlphaClause").map(\.id) == [a.id])
    }

    @Test("Multi-select merge of 3 highlights uses chronological order and rejects cross-source")
    func multiSelectAndCrossSourceRejection() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(kind: .web, title: "S1", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "S2", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")

        let h3 = try repo.saveCaptured(CapturedPayload(quote: "Third", source: s1, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "Second", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])
        let other = try repo.saveCaptured(CapturedPayload(quote: "Other", source: s2, capturedAt: Date(timeIntervalSince1970: 40)), note: "", tagNames: [])

        #expect(throws: MergeError.differentSources) {
            try repo.mergeHighlightsDrag(targetID: h1.id, droppedID: other.id)
        }

        let (merged, snapshot) = try repo.mergeHighlightsSelection(ids: [h3.id, h1.id, h2.id])
        #expect(merged.id == h1.id)
        #expect(merged.highlight.quote == "First\n\nSecond\n\nThird")
        _ = try repo.restoreMergeSnapshot(snapshot)
        #expect(try repo.fetchHighlights(filter: .source(s1.id), searchQuery: "").count == 3)
    }

    @Test("ExportService writes collision-free Markdown files for sources with duplicate titles")
    func exportAllCollisionFree() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let s1 = CapturedSource(kind: .web, title: "README / Guide", url: "https://1.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://1.com")
        let s2 = CapturedSource(kind: .web, title: "README / Guide", url: "https://2.com", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://2.com")
        _ = try repo.saveCaptured(CapturedPayload(quote: "One", source: s1, capturedAt: Date()), note: "", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Two", source: s2, capturedAt: Date()), note: "", tagNames: [])

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("jh-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let urls = try ExportService.exportAllSources(from: repo, to: tmpDir)
        #expect(urls.count == 2)
        #expect(Set(urls.map(\.lastPathComponent)).count == 2)
        let contents = try urls.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(contents.contains("> One") && contents.contains("> Two"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter StorageMergeAndExportTests`
Expected: FAIL because merge/restore and `ExportService` are unimplemented.

- [ ] **Step 3: Implement atomic merge/restore in `SQLiteHighlightRepository.swift` and `ExportService.swift`**

- Inside a single `dbWriter.write { db in ... }` transaction: fetch full `HighlightDetail` rows, compute `HighlightMerger.mergeDrag` / `mergeSelection`, build `HighlightMergeSnapshot` before mutating, update target row (`quote`, `note`, `updated_at`), replace target's `highlight_tags` with union, delete removed highlights (and their `highlights_fts` rows), and refresh target's `highlights_fts` row.
- `restoreMergeSnapshot` runs in a single `dbWriter.write` transaction: updates target row back to `targetBefore.highlight`, restores `targetBefore.tagIDs`, re-inserts every `removedBefore` highlight + its `highlight_tags`, and refreshes `highlights_fts` for every restored record.
- `ExportService.exportAllSources` creates `directoryURL` if needed, tracks `usedFileNames: Set<String>`, calls `MarkdownExporter.safeFileName` and `MarkdownExporter.formatSource`, and writes UTF-8 `.md` files.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter StorageMergeAndExportTests`
Expected: PASS (3/3 tests pass).

- [ ] **Step 5: Commit**

```bash
git add Sources/Storage Tests/StorageTests
git commit -m "feat(storage): implement transactional merge, snapshot undo, and Markdown ExportService"
```

---

### Task 6: `CaptureEngine` `TextExtractor` (AX Priority + Simulated `⌘+C` + Pasteboard Preservation)

**Files:**
- Modify: `Package.swift` (add `CaptureEngine` and `CaptureEngineTests` targets)
- Create: `Sources/CaptureEngine/AccessibilityClient.swift`
- Create: `Sources/CaptureEngine/PasteboardClient.swift`
- Create: `Sources/CaptureEngine/KeyEventPoster.swift`
- Create: `Sources/CaptureEngine/TextExtractor.swift`
- Test: `Tests/CaptureEngineTests/TextExtractorTests.swift`

**Interfaces:**
- Consumes: `CoreModel`, `AppKit`, `ApplicationServices`.
- Produces:
  - `public struct PasteboardItemSnapshot: Equatable, Sendable { public let dataByType: [String: Data] }`
  - `public protocol AccessibilityClient: Sendable`:
    - `func isTrusted() -> Bool`
    - `func requestTrustPrompt() -> Bool`
    - `func focusedSelectedText(pid: pid_t) -> String?`
    - `func focusedWindowTitle(pid: pid_t) -> String?`
    - `func focusedWindowDocumentPath(pid: pid_t) -> String?`
    - `func firefoxAddressBarURL(pid: pid_t) -> String?`
  - `public protocol PasteboardClient: Sendable`:
    - `var changeCount: Int { get }`
    - `func snapshot() -> [PasteboardItemSnapshot]`
    - `func readPlainText() -> String?`
    - `func restore(_ items: [PasteboardItemSnapshot], markTransient: Bool)`
  - `public protocol KeyEventPoster: Sendable { func postCommandC() }`
  - `public protocol TextExtracting: Sendable { func extractSelectedText(pid: pid_t) async -> String? }`
  - `public final class TextExtractor: TextExtracting, Sendable` with `init(ax: any AccessibilityClient, pasteboard: any PasteboardClient, keyPoster: any KeyEventPoster, pollIntervalNanoseconds: UInt64 = 15_000_000, timeoutNanoseconds: UInt64 = 250_000_000)`

- [ ] **Step 1: Add `CaptureEngine` and `CaptureEngineTests` targets to `Package.swift`**

Add `.target(name: "CaptureEngine", dependencies: ["CoreModel", "KeyboardShortcuts"])` and `.testTarget(name: "CaptureEngineTests", dependencies: ["CaptureEngine", "CoreModel"])`.

- [ ] **Step 2: Write failing tests in `Tests/CaptureEngineTests/TextExtractorTests.swift`**

```swift
import Foundation
import Testing
@testable import CaptureEngine

@Suite("CaptureEngine TextExtractor")
struct TextExtractorTests {
    @Test("AX hit returns selected text without touching pasteboard or posting Cmd+C")
    func axPrioritySkipsClipboard() async {
        let ax = FakeAX(selectedText: "  Selected via AX  ")
        let pb = FakePasteboard(initial: [PasteboardItemSnapshot(dataByType: ["public.png": Data([1, 2, 3])])])
        let poster = FakeKeyPoster()
        let extractor = TextExtractor(ax: ax, pasteboard: pb, keyPoster: poster, pollIntervalNanoseconds: 1_000_000, timeoutNanoseconds: 20_000_000)

        let text = await extractor.extractSelectedText(pid: 42)
        #expect(text == "Selected via AX")
        #expect(poster.commandCCount == 0)
        #expect(pb.snapshotCallCount == 0)
        #expect(pb.restoreCalls.isEmpty)
    }

    @Test("AX empty falls back to simulated Cmd+C and restores multi-UTI clipboard with TransientType")
    func fallbackRestoresRichClipboard() async {
        let ax = FakeAX(selectedText: nil)
        let original = [PasteboardItemSnapshot(dataByType: ["public.png": Data([9, 8, 7]), "public.utf8-plain-text": Data("keep".utf8)])]
        let pb = FakePasteboard(initial: original)
        let poster = FakeKeyPoster { pb.simulateExternalCopy("Copied text") }
        let extractor = TextExtractor(ax: ax, pasteboard: pb, keyPoster: poster, pollIntervalNanoseconds: 1_000_000, timeoutNanoseconds: 50_000_000)

        let text = await extractor.extractSelectedText(pid: 42)
        #expect(text == "Copied text")
        #expect(poster.commandCCount == 1)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items == original)
        #expect(pb.restoreCalls[0].markTransient == true)
    }

    @Test("Fallback timeout returns nil AND still restores original clipboard items")
    func fallbackTimeoutRestoresClipboard() async {
        let ax = FakeAX(selectedText: "   ")
        let original = [PasteboardItemSnapshot(dataByType: ["public.tiff": Data([4, 5])])]
        let pb = FakePasteboard(initial: original)
        let poster = FakeKeyPoster() // does not mutate pasteboard -> triggers timeout
        let extractor = TextExtractor(ax: ax, pasteboard: pb, keyPoster: poster, pollIntervalNanoseconds: 2_000_000, timeoutNanoseconds: 10_000_000)

        let text = await extractor.extractSelectedText(pid: 42)
        #expect(text == nil)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items == original)
        #expect(pb.restoreCalls[0].markTransient == true)
    }
}
```
(Define lightweight `FakeAX`, `FakePasteboard`, `FakeKeyPoster` helper classes in the same test file.)

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter TextExtractorTests`
Expected: FAIL because `CaptureEngine` types do not exist yet.

- [ ] **Step 4: Implement `AccessibilityClient.swift`, `PasteboardClient.swift`, `KeyEventPoster.swift`, and `TextExtractor.swift`**

- `LiveAccessibilityClient`: Wraps `AXIsProcessTrusted()`, `AXIsProcessTrustedWithOptions`, `AXUIElementCreateApplication(pid)` → `kAXFocusedUIElementAttribute` → `kAXSelectedTextAttribute`, `kAXFocusedWindowAttribute` → `kAXTitleAttribute` & `kAXDocumentAttribute` (converting `file://` URL string to decoded POSIX path), and shallow AX tree walk for Firefox address bar (`AXTextField` whose `kAXValueAttribute` starts with `http://` or `https://`).
- `LivePasteboardClient`: Copies all `NSPasteboard.general.pasteboardItems` (`item.types` → `item.data(forType:)`); on `restore(_:markTransient:)`, clears contents, writes restored `NSPasteboardItem`s, and when `markTransient == true`, writes empty `Data()` for `NSPasteboard.PasteboardType("org.nspasteboard.TransientType")`.
- `LiveKeyEventPoster`: Creates `CGEventSource(stateID: .hidSystemState)`, posts keyDown + keyUp for virtual key `8` (`kVK_ANSI_C`) with `event.flags = .maskCommand` (strictly isolating from held `⌥`/`⇧`) to `.cghidEventTap`.
- `TextExtractor`: Checks trimmed `ax.focusedSelectedText(pid:)`; if empty, takes `let backup = pasteboard.snapshot()`, `let beforeCount = pasteboard.changeCount`, uses `defer { pasteboard.restore(backup, markTransient: true) }`, calls `keyPoster.postCommandC()`, polls every `pollIntervalNanoseconds` up to `timeoutNanoseconds` for `pasteboard.changeCount != beforeCount`, and returns trimmed non-empty `pasteboard.readPlainText()`.

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --filter TextExtractorTests`
Expected: PASS (3/3 tests pass).

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/CaptureEngine Tests/CaptureEngineTests
git commit -m "feat(capture): implement dual-channel TextExtractor with lossless clipboard restoration"
```

---

### Task 7: `CaptureEngine` Source Adapters, `SourceResolver` & `HotkeyService`

**Files:**
- Create: `Sources/CaptureEngine/SourceAdapter.swift`
- Create: `Sources/CaptureEngine/BrowserAdapters.swift`
- Create: `Sources/CaptureEngine/PDFAndGenericAdapters.swift`
- Create: `Sources/CaptureEngine/SourceResolver.swift`
- Create: `Sources/CaptureEngine/HotkeyService.swift`
- Test: `Tests/CaptureEngineTests/SourceResolverTests.swift`

**Interfaces:**
- Consumes: `CoreModel` (`SourceKind`, `CapturedSource`, `URLNormalizer`), `AccessibilityClient` from Task 6, `KeyboardShortcuts`.
- Produces:
  - `public struct FrontmostAppInfo: Equatable, Sendable { public let pid: pid_t; public let name: String; public let bundleID: String }`
  - `public protocol AppleScriptRunner: Sendable { func run(_ script: String) -> String? }`
  - `public protocol SourceAdapter: Sendable { func canHandle(bundleID: String) -> Bool; func resolve(app: FrontmostAppInfo, ax: any AccessibilityClient, scriptRunner: any AppleScriptRunner) -> CapturedSource }`
  - `public protocol SourceResolving: Sendable { func resolve(app: FrontmostAppInfo) -> CapturedSource }`
  - `public final class SourceResolver: SourceResolving, Sendable` with `public static func makeDefault(ax: any AccessibilityClient, scriptRunner: any AppleScriptRunner) -> SourceResolver`
  - `public enum CaptureMode: Equatable, Sendable { case silent, withNote }`
  - `public protocol HotkeyServicing: Sendable { @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) }`
  - `public final class HotkeyService: HotkeyServicing, Sendable` + `extension KeyboardShortcuts.Name { public static let captureSilent: Self; public static let captureWithNote: Self }` (defaults `⌥⇧H` and `⌥⇧N`).

- [ ] **Step 1: Write failing tests in `Tests/CaptureEngineTests/SourceResolverTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel
@testable import CaptureEngine

@Suite("CaptureEngine SourceResolver")
struct SourceResolverTests {
    @Test("Safari and Chromium adapters resolve URL/title via AppleScript and fall back to AX window title")
    func safariAndChromiumAdapters() {
        let ax = StubAX(windowTitle: "Fallback Title - Google Chrome", docPath: nil, firefoxURL: nil)
        let okScript = StubScript(output: "https://paulgraham.com/work.html?utm_source=x\nHow to Do Great Work")
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: okScript)

        let chrome = resolver.resolve(app: FrontmostAppInfo(pid: 1, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(chrome.kind == .web)
        #expect(chrome.title == "How to Do Great Work")
        #expect(chrome.url == "https://paulgraham.com/work.html?utm_source=x")
        #expect(chrome.canonicalKey == "web:https://paulgraham.com/work.html")

        let deniedResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let degraded = deniedResolver.resolve(app: FrontmostAppInfo(pid: 1, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(degraded.kind == .web)
        #expect(degraded.url == nil)
        #expect(degraded.title == "Fallback Title")
    }

    @Test("Firefox adapter strips suffix and uses AX address bar URL when available")
    func firefoxAdapter() {
        let ax = StubAX(windowTitle: "Local-First Software — Mozilla Firefox", docPath: nil, firefoxURL: "https://www.inkandswitch.com/local-first/#intro")
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let res = resolver.resolve(app: FrontmostAppInfo(pid: 2, name: "Firefox", bundleID: "org.mozilla.firefox"))
        #expect(res.kind == .web)
        #expect(res.title == "Local-First Software")
        #expect(res.canonicalKey == "web:https://www.inkandswitch.com/local-first/")
    }

    @Test("PDF adapter reads AXDocument path and cleans trailing app name suffix")
    func pdfAdapter() {
        let ax = StubAX(windowTitle: "DDIA.pdf - PDF Expert", docPath: "/Users/czen/Books/DDIA.pdf", firefoxURL: nil)
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let res = resolver.resolve(app: FrontmostAppInfo(pid: 3, name: "PDF Expert", bundleID: "com.readdle.PDFExpert-Mac"))
        #expect(res.kind == .pdf)
        #expect(res.title == "DDIA.pdf")
        #expect(res.filePath == "/Users/czen/Books/DDIA.pdf")
        #expect(res.canonicalKey == "file:/Users/czen/Books/DDIA.pdf")
    }

    @Test("Generic fallback adapter handles unknown apps with window title or app name")
    func genericFallback() {
        let ax = StubAX(windowTitle: nil, docPath: nil, firefoxURL: nil)
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let res = resolver.resolve(app: FrontmostAppInfo(pid: 9, name: "Kindle", bundleID: "com.amazon.Kindle"))
        #expect(res.kind == .app)
        #expect(res.title == "Kindle")
        #expect(res.canonicalKey == "app:com.amazon.Kindle:Kindle")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter SourceResolverTests`
Expected: FAIL because adapter files do not exist yet.

- [ ] **Step 3: Implement `SourceAdapter.swift`, `BrowserAdapters.swift`, `PDFAndGenericAdapters.swift`, `SourceResolver.swift`, and `HotkeyService.swift`**

- `SafariAdapter`: Handles `com.apple.Safari`; runs AppleScript returning `URL of front document & "\n" & name of front document`.
- `ChromiumAdapter`: Handles `com.google.Chrome`, `company.thebrowser.Browser` (Arc), `com.microsoft.edgemac`, `com.brave.Browser`, `com.vivaldi.Vivaldi`; runs AppleScript reading `URL of active tab of front window & "\n" & title of active tab of front window` targeting `app.name`. On failure, strips `" - \(app.name)"` / `" — \(app.name)"` from AX window title.
- `FirefoxAdapter`: Handles `org.mozilla.firefox`; strips `" — Mozilla Firefox"` / `" - Mozilla Firefox"` from AX title; reads `ax.firefoxAddressBarURL(pid:)`.
- `PDFReaderAdapter`: Handles `com.apple.Preview`, `com.readdle.PDFExpert-Mac`, `net.sourceforge.skim-app.skim`, `org.zotero.zotero`, `com.adobe.Reader`, `com.adobe.Acrobat.Pro`; reads `ax.focusedWindowDocumentPath(pid:)` + cleaned `ax.focusedWindowTitle(pid:)`.
- `GenericWindowAdapter`: Always handles; produces `.app` source from cleaned window title or `app.name`.
- `HotkeyService`: Defines `.captureSilent` (`default: .init(.h, modifiers: [.option, .shift])`) and `.captureWithNote` (`default: .init(.n, modifiers: [.option, .shift])`), registering handlers with `KeyboardShortcuts.onKeyUp(for:)`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter SourceResolverTests`
Expected: PASS (4/4 tests pass).

- [ ] **Step 5: Commit**

```bash
git add Sources/CaptureEngine Tests/CaptureEngineTests
git commit -m "feat(capture): add pluggable browser/PDF source adapters and HotkeyService"
```

---

### Task 8: `CaptureCoordinator` Pipeline, 3-Second Dedup & `AppSettings`

**Files:**
- Modify: `Package.swift` (add `CaptureCoordinator` and `CaptureCoordinatorTests` targets)
- Create: `Sources/CaptureCoordinator/AppSettings.swift`
- Create: `Sources/CaptureCoordinator/CaptureCoordinator.swift`
- Test: `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`

**Interfaces:**
- Consumes: `CoreModel`, `Storage` (`HighlightRepository`), `CaptureEngine` (`AccessibilityClient`, `TextExtracting`, `SourceResolving`, `HotkeyServicing`, `FrontmostAppInfo`, `CaptureMode`).
- Produces:
  - `public protocol FrontmostAppProviding: Sendable { func currentFrontmostApp() -> FrontmostAppInfo? }`
  - `public protocol CaptureSettingsProviding: Sendable { var cleanPDFLineBreaks: Bool { get } }`
  - `public final class AppSettings: ObservableObject, CaptureSettingsProviding, @unchecked Sendable` with `@AppStorage` / `UserDefaults` properties: `cleanPDFLineBreaks: Bool` (default `true`), `showDockIcon: Bool` (default `true`), `hasCompletedOnboarding: Bool` (default `false`)
  - `public enum CaptureEvent: Equatable, Sendable`:
    - `case saved(HighlightDetail, mode: CaptureMode)`
    - `case duplicateSkipped(quotePreview: String)`
    - `case emptySelection`
    - `case missingAccessibilityPermission`
    - `case failure(String)`
  - `public actor CaptureCoordinator`:
    - `public init(repository: any HighlightRepository, accessibility: any AccessibilityClient, frontmostAppProvider: any FrontmostAppProviding, textExtractor: any TextExtracting, sourceResolver: any SourceResolving, settings: any CaptureSettingsProviding, now: @escaping @Sendable () -> Date = Date.init)`
    - `public func handleCapture(mode: CaptureMode) async -> CaptureEvent`
    - `public func undoCapturedHighlight(id: UUID) throws`

- [ ] **Step 1: Add `CaptureCoordinator` and `CaptureCoordinatorTests` targets to `Package.swift`**

Add `.target(name: "CaptureCoordinator", dependencies: ["CoreModel", "Storage", "CaptureEngine"])` and `.testTarget(name: "CaptureCoordinatorTests", dependencies: ["CaptureCoordinator", "CoreModel", "Storage", "CaptureEngine"])`.

- [ ] **Step 2: Write failing tests in `Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`**

```swift
import Foundation
import Testing
@testable import CoreModel
@testable import Storage
@testable import CaptureEngine
@testable import CaptureCoordinator

@Suite("CaptureCoordinator Orchestration")
struct CaptureCoordinatorTests {
    @Test("Returns missingAccessibilityPermission without extracting when AX not trusted")
    func missingPermission() async throws {
        let env = try TestCaptureEnv(axTrusted: false, extractedText: "Hello")
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .missingAccessibilityPermission)
        #expect(try env.repo.fetchCounts().all == 0)
    }

    @Test("Returns emptySelection when extractor returns nil")
    func emptySelection() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: nil)
        let event = await env.coordinator.handleCapture(mode: .silent)
        #expect(event == .emptySelection)
    }

    @Test("Cleans PDF line breaks when source is PDF and setting enabled; skips duplicate within 3s")
    func pdfCleanupAndThreeSecondDedup() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "reliabil-\nity test", sourceKind: .pdf, cleanPDF: true)
        let first = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, .silent) = first else { Issue.record("Expected .saved"); return }
        #expect(detail.highlight.quote == "reliability test")

        env.advanceClock(by: 2.0)
        let second = await env.coordinator.handleCapture(mode: .silent)
        guard case .duplicateSkipped = second else { Issue.record("Expected .duplicateSkipped"); return }
        #expect(try env.repo.fetchCounts().all == 1)

        env.advanceClock(by: 1.5) // total 3.5s > 3.0s
        let third = await env.coordinator.handleCapture(mode: .withNote)
        guard case .saved(_, .withNote) = third else { Issue.record("Expected .saved after 3s"); return }
        #expect(try env.repo.fetchCounts().all == 2)
    }

    @Test("undoCapturedHighlight deletes the saved highlight from repository")
    func undoFromToast() async throws {
        let env = try TestCaptureEnv(axTrusted: true, extractedText: "Mistake")
        let event = await env.coordinator.handleCapture(mode: .silent)
        guard case .saved(let detail, _) = event else { Issue.record("Expected .saved"); return }
        try await env.coordinator.undoCapturedHighlight(id: detail.id)
        #expect(try env.repo.fetchCounts().all == 0)
    }
}
```

- [ ] **Step 3: Run tests to verify they fail**

Run: `swift test --filter CaptureCoordinatorTests`
Expected: FAIL because `CaptureCoordinator` types do not exist yet.

- [ ] **Step 4: Implement `AppSettings.swift` and `CaptureCoordinator.swift`**

- `CaptureCoordinator.handleCapture(mode:)`:
  1. Check `accessibility.isTrusted()`; if `false`, return `.missingAccessibilityPermission`.
  2. Lock `frontmostAppProvider.currentFrontmostApp()`; if `nil`, return `.emptySelection`.
  3. Extract text via `await textExtractor.extractSelectedText(pid: app.pid)`; if `nil` or empty, return `.emptySelection`.
  4. Resolve source via `sourceResolver.resolve(app: app)`.
  5. If `source.kind == .pdf && settings.cleanPDFLineBreaks`, run `PDFTextCleaner.clean(rawText)`.
  6. Check 3-second dedup tuple `(lastCanonicalKey, lastQuote, lastTimestamp)`: if equal and `now().timeIntervalSince(lastTimestamp) <= 3.0`, return `.duplicateSkipped(quotePreview:)`.
  7. Persist via `repository.saveCaptured(...)`, update last-capture tuple, return `.saved(detail, mode: mode)`.

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --filter CaptureCoordinatorTests`
Expected: PASS (4/4 tests pass).

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/CaptureCoordinator Tests/CaptureCoordinatorTests
git commit -m "feat(coordinator): implement CaptureCoordinator with 3s dedup and AppSettings"
```

---

### Task 9: `JustHighlightsUI` App State, Floating Panels, Menu Bar, Settings & 2-Step Onboarding

**Files:**
- Modify: `Package.swift` (add `JustHighlightsUI` library target + `JustHighlightsApp` executable target)
- Create: `Sources/JustHighlightsUI/AppState.swift`
- Create: `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`
- Create: `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`
- Create: `Sources/JustHighlightsUI/Views/MenuBarView.swift`
- Create: `Sources/JustHighlightsUI/Views/OnboardingView.swift`
- Create: `Sources/JustHighlightsUI/Views/SettingsView.swift`
- Create: `Sources/JustHighlightsApp/JustHighlightsApp.swift`

**Interfaces:**
- Consumes: `CoreModel`, `Storage`, `CaptureEngine`, `CaptureCoordinator`, `KeyboardShortcuts`, `SwiftUI`, `AppKit`.
- Produces:
  - `@MainActor public final class AppState: ObservableObject` holding `repository`, `coordinator`, `settings`, `recentHighlights: [HighlightDetail]`, `isAccessibilityTrusted: Bool`, `libraryRevision: Int`, `func handleCaptureEvent(_ event: CaptureEvent)`, `func applyDockVisibility()`, `func openAccessibilitySettings()`
  - `@MainActor public final class ToastPanelController` with `func showSaved(_ detail: HighlightDetail, onAnnotate: @escaping () -> Void, onUndo: @escaping () -> Void)` and `func showNotice(_ message: String, isError: Bool)`
  - `@MainActor public final class QuickNotePanelController` with `func present(for detail: HighlightDetail, availableTags: [Tag], onSave: @escaping (_ title: String, _ note: String, _ tags: [String]) -> Void)`

- [ ] **Step 1: Add `JustHighlightsUI` and `JustHighlightsApp` targets to `Package.swift`**

Add `.target(name: "JustHighlightsUI", dependencies: ["CoreModel", "Storage", "CaptureEngine", "CaptureCoordinator", "KeyboardShortcuts"])` and `.executableTarget(name: "JustHighlightsApp", dependencies: ["JustHighlightsUI", "CoreModel", "Storage", "CaptureEngine", "CaptureCoordinator"])`.

- [ ] **Step 2: Implement `AppState.swift`, `ToastPanelController.swift`, and `QuickNotePanelController.swift`**

- `ToastPanelController`: Subclass or configure `NSPanel(contentRect:styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)`, `level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`, positioned in top-right of `NSScreen.main?.visibleFrame`. Auto-dismisses after `2.5` seconds; pauses timer while `.onHover` is active. Displays 1–2 lines of quote + source title + `"添加批注"` and `"撤销"` buttons for `.saved`; displays exact notice strings (`"未检测到选中文本"`, `"该高亮已保存"`, `"仅支持合并同一来源的高亮"`) for notices.
- `QuickNotePanelController`: Compact activating floating `NSPanel` (420×280) with editable source title, quote preview, focused `TextEditor` for note, tag input/chip selector, `⌘+Enter` Save shortcut and `Esc` Cancel (keeps already-saved highlight untouched).
- `AppState`: Wires `HotkeyService.register` → `coordinator.handleCapture` → `handleCaptureEvent`: `.saved(_, .silent)` opens Toast; `.saved(_, .withNote)` opens QuickNote panel (on save, updates highlight note/tags via `repository.updateHighlight` and calls `repository.renameSource` if source title changed); `.duplicateSkipped` shows `"该高亮已保存"`; `.emptySelection` shows `"未检测到选中文本"`; `.missingAccessibilityPermission` opens Onboarding/permission prompt. Increments `libraryRevision` and refreshes `recentHighlights` (limit 5) after every mutation. Sets `NSApp.setActivationPolicy(settings.showDockIcon ? .regular : .accessory)`.

- [ ] **Step 3: Implement `MenuBarView.swift`, `OnboardingView.swift`, `SettingsView.swift`, and `JustHighlightsApp.swift`**

- `MenuBarView`: Recent 5 highlights (clicking copies quote to `NSPasteboard.general`), `"打开主窗口"` (`⌘0`), `"偏好设置"`, Accessibility permission status badge, `"退出 JustHighlights"`.
- `OnboardingView`: Step 1 shows AX status with `"前往系统设置"` button opening `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` and polls `AXIsProcessTrusted()` every 1 second; Step 2 embeds `KeyboardShortcuts.Recorder` for `.captureSilent` & `.captureWithNote` plus a selectable sample passage so the user can test-capture immediately.
- `SettingsView`: `KeyboardShortcuts.Recorder` controls, `"智能修复 PDF 换行"` toggle, `"在 Dock 中显示图标"` toggle, AX permission status row, and database path display (`Reveal in Finder`).
- `JustHighlightsApp`: Hosts `WindowGroup(id: "main")` (placeholder view replaced in Task 10), `MenuBarExtra("JustHighlights", systemImage: "highlighter")`, and `Settings { SettingsView(...) }`.

- [ ] **Step 4: Build executable target to verify compilation**

Run: `swift build`
Expected: `Build complete!` with zero errors.

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources/JustHighlightsUI Sources/JustHighlightsApp
git commit -m "feat(ui): add AppState, non-activating Toast, QuickNote panel, menu bar, settings, and onboarding"
```

---

### Task 10: Three-Column Main Window (`NavigationSplitView`), List Mode & Inspector

**Files:**
- Modify: `Package.swift` (add `JustHighlightsUITests` target)
- Create: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`
- Create: `Sources/JustHighlightsUI/Views/SidebarView.swift`
- Create: `Sources/JustHighlightsUI/Views/HighlightListView.swift`
- Create: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`
- Create: `Sources/JustHighlightsUI/Views/MainWindowView.swift`
- Modify: `Sources/JustHighlightsApp/JustHighlightsApp.swift` (mount `MainWindowView` in `WindowGroup`)
- Test: `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`

**Interfaces:**
- Consumes: `CoreModel`, `Storage` (`HighlightRepository`, `ExportService`), `AppState` from Task 9.
- Produces:
  - `public enum MiddleViewMode: Equatable, Sendable { case list, board }`
  - `@MainActor public final class LibraryViewModel: ObservableObject`:
    - Published state: `filter: HighlightFilter`, `searchQuery: String`, `viewMode: MiddleViewMode`, `columnVisibility: NavigationSplitViewVisibility`, `isInspectorVisible: Bool`, `sources: [SourceSummary]`, `tags: [TagSummary]`, `counts: (all: Int, unannotated: Int)`, `highlights: [HighlightDetail]`, `selectedHighlightIDs: Set<UUID>`, `primarySelectedHighlight: HighlightDetail?`, `bannerNotice: String?`
    - Methods: `reload()`, `toggleBoardMode()`, `updateSelectedHighlight(quote:note:tagNames:)`, `deleteHighlight(id:)`, `renameSource(id:newTitle:)`, `mergeSources(from:into:)`, `deleteSource(id:)`, `copySingleMarkdown(id:) -> String?`, `mergeDrag(targetID:droppedID:undoManager:)`, `mergeSelected(undoManager:)`

- [ ] **Step 1: Add `JustHighlightsUITests` target to `Package.swift` and write failing tests in `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**

```swift
import Foundation
import SwiftUI
import Testing
@testable import CoreModel
@testable import Storage
@testable import JustHighlightsUI

@Suite("LibraryViewModel & Focus Board")
@MainActor
struct LibraryViewModelAndBoardTests {
    @Test("toggleBoardMode collapses sidebar and inspector, then restores prior state on exit")
    func boardModeTogglesAndRestoresColumns() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let vm = LibraryViewModel(repository: repo)
        vm.columnVisibility = .all
        vm.isInspectorVisible = true

        vm.toggleBoardMode()
        #expect(vm.viewMode == .board)
        #expect(vm.columnVisibility == .detailOnly)
        #expect(vm.isInspectorVisible == false)

        vm.toggleBoardMode()
        #expect(vm.viewMode == .list)
        #expect(vm.columnVisibility == .all)
        #expect(vm.isInspectorVisible == true)
    }

    @Test("mergeDrag merges same-source cards with UndoManager undo/redo and rejects cross-source")
    func dragMergeUndoRedoAndCrossSourceGuard() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/b.pdf")
        let s2 = CapturedSource(kind: .web, title: "Web", url: "https://x.com", filePath: nil, appName: "Safari", appBundleID: "w", canonicalKey: "web:https://x.com")
        let a = try repo.saveCaptured(CapturedPayload(quote: "First", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: ["t1"])
        let b = try repo.saveCaptured(CapturedPayload(quote: "Second", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: ["t2"])
        let other = try repo.saveCaptured(CapturedPayload(quote: "Other", source: s2, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        let undoManager = UndoManager()

        vm.mergeDrag(targetID: a.id, droppedID: other.id, undoManager: undoManager)
        #expect(vm.bannerNotice == "仅支持合并同一来源的高亮")
        #expect(vm.highlights.count == 3)

        vm.mergeDrag(targetID: a.id, droppedID: b.id, undoManager: undoManager)
        #expect(vm.highlights.count == 2)
        #expect(vm.highlights.first(where: { $0.id == a.id })?.highlight.quote == "First\n\nSecond")

        undoManager.undo()
        #expect(vm.highlights.count == 3)
        #expect(vm.highlights.first(where: { $0.id == b.id })?.highlight.quote == "Second")

        undoManager.redo()
        #expect(vm.highlights.count == 2)
    }

    @Test("mergeSelected merges 3 highlights chronologically and supports undo")
    func multiSelectMergeAndUndo() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let s1 = CapturedSource(kind: .pdf, title: "Book.pdf", url: nil, filePath: "/b.pdf", appName: "Skim", appBundleID: "s", canonicalKey: "file:/b.pdf")
        let h1 = try repo.saveCaptured(CapturedPayload(quote: "P1", source: s1, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let h2 = try repo.saveCaptured(CapturedPayload(quote: "P2", source: s1, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])
        let h3 = try repo.saveCaptured(CapturedPayload(quote: "P3", source: s1, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [h3.id, h1.id, h2.id]
        let undoManager = UndoManager()

        vm.mergeSelected(undoManager: undoManager)
        #expect(vm.highlights.count == 1)
        #expect(vm.highlights[0].highlight.quote == "P1\n\nP2\n\nP3")

        undoManager.undo()
        #expect(vm.highlights.count == 3)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter LibraryViewModelAndBoardTests`
Expected: FAIL because `LibraryViewModel` does not exist yet.

- [ ] **Step 3: Implement `LibraryViewModel.swift` and the 4 three-column SwiftUI views**

- `LibraryViewModel`: Saves `(priorColumnVisibility, priorInspectorVisible)` before entering `.board` and restores them when exiting `.board`. On `mergeDrag` / `mergeSelected`, delegates to `repository.mergeHighlightsDrag` / `mergeHighlightsSelection`, catches `MergeError.differentSources` to set `bannerNotice = "仅支持合并同一来源的高亮"`, and registers `undoManager?.registerUndo(withTarget: self)` calling `repository.restoreMergeSnapshot(snapshot)` (which in turn registers Redo!).
- `SidebarView`: `全部高亮` + badge, `无批注` + badge, `SOURCES` section (SF Symbol `doc.text` for `.pdf`, `globe` for `.web`, `app` for `.app`, count badge, context menu: 重命名来源 / 合并到其他来源… / 导出为 Markdown / 删除来源), `TAGS` section (`#name` + count).
- `HighlightListView`: Top header with title + count, search field, List/Board toggle (`⌘2`), `Export MD` button (triggers `NSSavePanel` for single source or `NSOpenPanel` directory picker for all sources via `ExportService`). Vertical list of cards with warm amber `#D97706` left bar, quote, italic note preview, tag pills, source subtitle (hidden in single-source filter), timestamp; supports `⌘` multi-select and context menu `"合并所选高亮"` (enabled when ≥2 selected from same source).
- `HighlightInspectorView`: Top toolbar (`Copy Markdown`, `Open Source` via `NSWorkspace.shared.open`, `Delete`), editable quote `TextEditor`, editable note `TextEditor`, removable tag pills + inline `+ Add tag`, and Source metadata card (App, editable Title, clickable URL or file path + `Reveal in Finder` via `NSWorkspace.shared.activateFileViewerSelecting`, captured date).
- `MainWindowView`: `NavigationSplitView(columnVisibility: $vm.columnVisibility)` hosting `SidebarView`, middle pane (`HighlightListView` when `.list`, placeholder swapped to `BoardGridView` in Task 11), and collapsible `.inspector(isPresented: $vm.isInspectorVisible)` hosting `HighlightInspectorView`. Observes `appState.libraryRevision` to auto-reload.

- [ ] **Step 4: Run tests and build to verify both pass**

Run: `swift test --filter LibraryViewModelAndBoardTests && swift build`
Expected: PASS (4/4 tests pass) and `Build complete!`.

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources/JustHighlightsUI Sources/JustHighlightsApp Tests/JustHighlightsUITests
git commit -m "feat(ui): implement three-column NavigationSplitView main window and LibraryViewModel"
```

---

### Task 11: Focus Board Grid (Drag-to-Merge + `UndoManager`), Quick-Edit Sheet & macOS `.app` Bundling

**Files:**
- Create: `Sources/JustHighlightsUI/Views/BoardGridView.swift`
- Create: `Sources/JustHighlightsUI/Views/QuickEditHighlightSheet.swift`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift` (mount `BoardGridView`, wire `@Environment(\.undoManager)` & `⌘2` keyboard shortcut)
- Create: `AppSupport/Info.plist`
- Create: `scripts/bundle-app.sh`
- Modify: `README.md` (document build, fixed local signing certificate setup, and running `JustHighlights.app`)

**Interfaces:**
- Consumes: `LibraryViewModel` (`highlights`, `mergeDrag`, `updateSelectedHighlight`, `toggleBoardMode`), `CoreModel`.
- Produces:
  - `BoardGridView` SwiftUI view with adaptive 3–4 column `LazyVGrid`, `.draggable(detail.id.uuidString)`, `.dropDestination(for: String.self)` with active drop-target highlight + `"松手合并"` badge, double-click opening `QuickEditHighlightSheet`.
  - `scripts/bundle-app.sh` producing `build/JustHighlights.app` signed with `${CODESIGN_IDENTITY:--}`.

- [ ] **Step 1: Implement `BoardGridView.swift`, `QuickEditHighlightSheet.swift`, and wire into `MainWindowView.swift`**

- `BoardGridView`: `LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 16)], spacing: 16)`. Each card shows amber left bar, quote truncated to 6 lines (`lineLimit(6)`), note snippet (1 line if non-empty), tag pills, and source badge (in non-source filters). Uses `.draggable(detail.id.uuidString)` and `.dropDestination(for: String.self, action:isTargeted:)` — when targeted, renders a warm amber/blue highlighted border + `"松手合并"` pill overlay; on drop parses dropped UUID, ignores self-drop, and calls `viewModel.mergeDrag(targetID: detail.id, droppedID: droppedID, undoManager: undoManager)`. Double-click (`onTapGesture(count: 2)`) opens `QuickEditHighlightSheet(detail:)` to edit quote, note, and tags without leaving board mode.
- `MainWindowView`: Switches middle pane to `BoardGridView` when `viewModel.viewMode == .board`; binds `⌘2` command/button to `viewModel.toggleBoardMode()`; forwards `viewModel.bannerNotice` to `appState.toastController.showNotice(_:isError: true)` and clears it.

- [ ] **Step 2: Create `AppSupport/Info.plist`, `scripts/bundle-app.sh`, and update `README.md`**

- `AppSupport/Info.plist`: Sets `CFBundleIdentifier` (`com.justhighlights.app`), `CFBundleName` (`JustHighlights`), `CFBundleExecutable` (`JustHighlightsApp`), `LSMinimumSystemVersion` (`14.0`), `NSAppleEventsUsageDescription` (`"JustHighlights 需要读取浏览器当前标签页的网址和标题，以便自动归类你的阅读高亮。"`).
- `scripts/bundle-app.sh`: `set -euo pipefail`, runs `swift build -c "${BUILD_CONFIG:-debug}"`, assembles `build/JustHighlights.app/Contents/{MacOS,Resources}`, copies executable + `AppSupport/Info.plist`, runs `codesign --force --deep --sign "${CODESIGN_IDENTITY:--}" build/JustHighlights.app`, and prints launch command `open build/JustHighlights.app`.
- `README.md`: Concise Chinese/English guide covering `swift test`, building `JustHighlights.app`, creating a local self-signed certificate so macOS TCC remembers Accessibility permission across rebuilds (`CODESIGN_IDENTITY="JustHighlights Dev" ./scripts/bundle-app.sh`), and the manual end-to-end checklist from Spec §7.2.

- [ ] **Step 3: Run full test suite and bundle script to verify end-to-end build**

Run: `swift test && chmod +x scripts/bundle-app.sh && ./scripts/bundle-app.sh && codesign -dv build/JustHighlights.app`
Expected: All Swift tests across all 5 test targets PASS, `build/JustHighlights.app` is created, and `codesign -dv` reports valid signature.

- [ ] **Step 4: Commit**

```bash
git add Sources/JustHighlightsUI AppSupport scripts/bundle-app.sh README.md
git commit -m "feat(board): add drag-to-merge focus board, quick-edit sheet, and macOS .app bundling"
```
