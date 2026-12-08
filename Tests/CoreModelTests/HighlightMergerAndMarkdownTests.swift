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
        #expect(doc.contains("app: \"Web Browser\""))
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

    @Test("HighlightMerger handles insufficient highlights, tie-breaking, note combinations, and tag order")
    func mergeEdgeCases() throws {
        let src = Source(id: UUID(), kind: .app, canonicalKey: "app:a:T", title: "T", appName: "App", appBundleID: "a", createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
        let t1 = Tag(id: UUID(), name: "first", normalizedName: "first")
        let t2 = Tag(id: UUID(), name: "second", normalizedName: "second")
        let t3 = Tag(id: UUID(), name: "third", normalizedName: "third")

        let idLow = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let idHigh = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let sameDate = Date(timeIntervalSince1970: 500)

        let hHigh = HighlightDetail(highlight: Highlight(id: idHigh, sourceID: src.id, quote: "High", note: "  Second note  ", createdAt: sameDate, updatedAt: sameDate), source: src, tags: [t2, t3])
        let hLow = HighlightDetail(highlight: Highlight(id: idLow, sourceID: src.id, quote: "Low", note: "\n\t", createdAt: sameDate, updatedAt: sameDate), source: src, tags: [t1, t2])

        #expect(throws: MergeError.insufficientHighlights) {
            try HighlightMerger.mergeSelection([])
        }
        #expect(throws: MergeError.insufficientHighlights) {
            try HighlightMerger.mergeSelection([hLow])
        }
        #expect(throws: MergeError.duplicateHighlightIDs) {
            try HighlightMerger.mergeSelection([hLow, hHigh, hLow])
        }

        let otherSrc = Source(id: UUID(), kind: .app, canonicalKey: "app:a:Other", title: "Other", appName: "App", appBundleID: "a")
        let hOther = HighlightDetail(highlight: Highlight(id: UUID(), sourceID: otherSrc.id, quote: "Other", note: "", createdAt: sameDate, updatedAt: sameDate), source: otherSrc, tags: [])
        #expect(throws: MergeError.differentSources) {
            try HighlightMerger.mergeSelection([hLow, hOther])
        }

        let tieMerged = try HighlightMerger.mergeSelection([hHigh, hLow])
        #expect(tieMerged.targetID == idLow)
        #expect(tieMerged.removedIDs == [idHigh])
        #expect(tieMerged.quote == "Low\n\nHigh")
        #expect(tieMerged.note == "Second note")
        #expect(tieMerged.tagIDs == [t1.id, t2.id, t3.id])

        let emptyNotesMerged = try HighlightMerger.mergeDrag(
            target: HighlightDetail(highlight: Highlight(id: idLow, sourceID: src.id, quote: "Q1", note: "  "), source: src, tags: []),
            dropped: HighlightDetail(highlight: Highlight(id: idHigh, sourceID: src.id, quote: "Q2", note: ""), source: src, tags: [])
        )
        #expect(emptyNotesMerged.note == "")
    }

    @Test("MarkdownExporter encodes file URLs, formats web/app sources, and preserves multi-paragraph CRLF quotes")
    func singleMarkdownEdgeCases() {
        let spacedPDF = Source(
            id: UUID(),
            kind: .pdf,
            canonicalKey: "file:/Users/u/My Books/DDIA (2024) 笔记.pdf",
            title: "DDIA (2024) 笔记.pdf",
            url: nil,
            filePath: "/Users/u/My Books/DDIA (2024) 笔记.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview"
        )
        let pdfDetail = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: spacedPDF.id, quote: "P1\r\n   \r\nP2\rP3", note: "  Trimmed note  "),
            source: spacedPDF,
            tags: [Tag(name: "distributed-systems", normalizedName: "distributed-systems"), Tag(name: "architecture", normalizedName: "architecture")]
        )
        let pdfMD = MarkdownExporter.formatSingle(pdfDetail)
        #expect(pdfMD.contains("> P1\n>\n> P2\n> P3"))
        #expect(pdfMD.contains("批注：Trimmed note"))
        #expect(pdfMD.contains("#distributed-systems #architecture"))
        #expect(pdfMD.contains("file:///Users/u/My%20Books/DDIA%20%282024%29%20%E7%AC%94%E8%AE%B0.pdf"))

        let webSrc = Source(id: UUID(), kind: .web, canonicalKey: "web:https://example.com/a", title: "Example [Post]", url: "https://example.com/a", filePath: nil, appName: "Safari", appBundleID: "com.apple.Safari")
        let webMD = MarkdownExporter.formatSingle(HighlightDetail(highlight: Highlight(sourceID: webSrc.id, quote: "Web quote"), source: webSrc, tags: []))
        #expect(webMD.contains("— [Example \\[Post\\]](https://example.com/a)"))

        let appSrc = Source(id: UUID(), kind: .app, canonicalKey: "app:com.apple.Notes:Scratch", title: "Scratchpad", url: nil, filePath: nil, appName: "Notes", appBundleID: "com.apple.Notes")
        let appMD = MarkdownExporter.formatSingle(HighlightDetail(highlight: Highlight(sourceID: appSrc.id, quote: "App quote", note: "   "), source: appSrc, tags: []))
        #expect(appMD == "> App quote\n\n— Scratchpad")
    }

    @Test("MarkdownExporter escapes YAML fields, sorts source highlights and tags, and handles empty lists")
    func sourceExportEdgeCases() {
        let src = Source(
            id: UUID(),
            kind: .pdf,
            canonicalKey: "file:/Users/u/Book.pdf",
            title: "Line1\n\"Quoted\" \\ Path",
            url: nil,
            filePath: "/Users/u/Book \"1\"\\copy.pdf",
            appName: "PDF \"Pro\"\tReader",
            appBundleID: "b"
        )
        let hLate = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "Second", note: "", createdAt: Date(timeIntervalSince1970: 2000), updatedAt: Date(timeIntervalSince1970: 2000)),
            source: src,
            tags: [Tag(name: "zebra", normalizedName: "zebra"), Tag(name: "a:b", normalizedName: "a:b")]
        )
        let hEarly = HighlightDetail(
            highlight: Highlight(id: UUID(), sourceID: src.id, quote: "First\n\nPara", note: "Early note", createdAt: Date(timeIntervalSince1970: 1000), updatedAt: Date(timeIntervalSince1970: 1000)),
            source: src,
            tags: [Tag(name: "alpha", normalizedName: "alpha"), Tag(name: "zebra", normalizedName: "zebra")]
        )

        let doc = MarkdownExporter.formatSource(src, highlights: [hLate, hEarly], exportedAt: Date(timeIntervalSince1970: 3000))
        #expect(doc.contains("title: \"Line1\\n\\\"Quoted\\\" \\\\ Path\""))
        #expect(doc.contains("source_type: pdf"))
        #expect(doc.contains("file: \"/Users/u/Book \\\"1\\\"\\\\copy.pdf\""))
        #expect(!doc.contains("\nurl: "))
        #expect(doc.contains("app: \"PDF \\\"Pro\\\"\\tReader\""))
        #expect(doc.contains("tags: [\"a:b\", alpha, zebra]"))
        #expect(doc.contains("exported_at: \"1970-01-01T00:50:00Z\""))
        #expect(doc.contains("> First\n>\n> Para"))
        #expect(doc.contains("**Note:** Early note"))
        #expect(doc.contains("\n---\n\n> Second"))

        let firstRange = doc.range(of: "> First")!
        let secondRange = doc.range(of: "> Second")!
        #expect(firstRange.lowerBound < secondRange.lowerBound)

        let emptyDoc = MarkdownExporter.formatSource(src, highlights: [], exportedAt: Date(timeIntervalSince1970: 3000))
        #expect(emptyDoc.contains("tags: []"))
        #expect(!emptyDoc.hasSuffix("---\n"))
    }

    @Test("MarkdownExporter safeFileName handles forbidden chars, leading dots, truncation, fallbacks, and collisions")
    func safeFileNameEdgeCases() {
        let longTitle = String(repeating: "a", count: 120)
        let truncated = MarkdownExporter.safeFileName(forTitle: longTitle, existingNames: [])
        #expect(truncated == String(repeating: "a", count: 80) + ".md")

        #expect(MarkdownExporter.safeFileName(forTitle: "", existingNames: []) == "Untitled.md")
        #expect(MarkdownExporter.safeFileName(forTitle: "   ... .  ", existingNames: []) == "Untitled.md")
        #expect(MarkdownExporter.safeFileName(forTitle: "..", existingNames: []) == "Untitled.md")
        #expect(MarkdownExporter.safeFileName(forTitle: "../secret", existingNames: []) == "-secret.md")
        #expect(MarkdownExporter.safeFileName(forTitle: "hello\r\nworld\t  test", existingNames: []) == "hello-world test.md")
        #expect(MarkdownExporter.safeFileName(forTitle: "a\0b/c:d", existingNames: []) == "a-b-c-d.md")

        let existing: Set<String> = ["Doc.md", "doc-2.md"]
        #expect(MarkdownExporter.safeFileName(forTitle: "doc", existingNames: existing) == "doc-3.md")
    }
}
