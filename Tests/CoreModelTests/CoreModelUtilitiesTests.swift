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

    @Test("Tag normalization handles empty input, repeated leading hashes, and non-leading hashes")
    func tagNormalizationEdgeCases() {
        #expect(Tag.normalize("") == nil)
        #expect(Tag.normalize("   \n\t ") == nil)

        let multiHash = Tag.normalize("###  Swift Concurrency  ")
        #expect(multiHash?.name == "Swift Concurrency")
        #expect(multiHash?.normalized == "swift concurrency")

        let trailingHash = Tag.normalize("  #C#  ")
        #expect(trailingHash?.name == "C#")
        #expect(trailingHash?.normalized == "c#")
    }

    @Test("PDFTextCleaner handles empty input, trailing spaces after hyphens, paragraph boundaries, and CJK punctuation")
    func pdfCleanerEdgeCases() {
        #expect(PDFTextCleaner.clean("") == "")
        #expect(PDFTextCleaner.clean("   \r\n\t \n  ") == "")
        #expect(PDFTextCleaner.clean("reliabil-  \nity") == "reliability")
        #expect(PDFTextCleaner.clean("word-\n\nnext") == "word-\n\nnext")
        #expect(PDFTextCleaner.clean("2024-\n2025\nfoo -\nbar") == "2024- 2025 foo - bar")
        #expect(PDFTextCleaner.clean("中文，\n测试。\n继续") == "中文，测试。继续")
        #expect(PDFTextCleaner.clean("Para 1\n  \n\t\nPara 2") == "Para 1\n\nPara 2")
    }

    @Test("URLNormalizer handles uppercase tracking params, duplicate keys, empty queries, and invalid URLs")
    func urlNormalizerEdgeCases() {
        #expect(URLNormalizer.normalizeURL("") == nil)
        #expect(URLNormalizer.normalizeURL("   ") == nil)
        #expect(URLNormalizer.normalizeURL("not a url") == nil)
        #expect(URLNormalizer.normalizeURL("http://") == nil)
        #expect(URLNormalizer.normalizeURL("https://Example.COM/path?UTM_CAMPAIGN=a&FBCLID=1&GCLID=2&SPM=3&REF=4#frag") == "https://example.com/path")
        #expect(URLNormalizer.normalizeURL("https://Example.COM/path?") == "https://example.com/path")
        #expect(URLNormalizer.normalizeURL("https://Example.COM/path?k=b&k=a") == "https://example.com/path?k=a&k=b")

        #expect(URLNormalizer.canonicalKey(kind: .web, url: nil, filePath: nil, appBundleID: "com.apple.Safari", cleanedTitle: "Untitled") == "app:com.apple.Safari:Untitled")
        #expect(URLNormalizer.canonicalKey(kind: .web, url: "invalid", filePath: nil, appBundleID: "com.apple.Safari", cleanedTitle: "Untitled") == "app:com.apple.Safari:Untitled")
        #expect(URLNormalizer.canonicalKey(kind: .pdf, url: nil, filePath: "   ", appBundleID: "com.apple.Preview", cleanedTitle: "Doc") == "app:com.apple.Preview:Doc")
    }

    @Test("CoreModel entities support public initialization, Codable round-trip, and HighlightDetail identity")
    func modelEntitiesAndCodable() throws {
        #expect(SourceKind.allCases == [.web, .pdf, .app])

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            kind: .web,
            canonicalKey: "web:https://example.com/post",
            title: "Post",
            url: "https://example.com/post",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        let tag = Tag(name: "Swift", normalizedName: "swift")
        let highlight = Highlight(
            sourceID: source.id,
            quote: "Hello",
            note: "Note",
            createdAt: now,
            updatedAt: now
        )
        let detail = HighlightDetail(highlight: highlight, source: source, tags: [tag])
        #expect(detail.id == highlight.id)

        let capturedSource = CapturedSource(
            kind: .web,
            title: "Post",
            url: "https://example.com/post",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/post"
        )
        let payload = CapturedPayload(quote: "Hello", source: capturedSource, capturedAt: now)
        #expect(payload.source == capturedSource)

        let snap1 = HighlightSnapshot(highlight: highlight, tagIDs: [tag.id])
        let mergeSnap = HighlightMergeSnapshot(targetBefore: snap1, removedBefore: [], mergedTargetID: highlight.id)
        #expect(mergeSnap.mergedTargetID == highlight.id)
        #expect(MergeError.insufficientHighlights != MergeError.differentSources)
        #expect(MergeError.duplicateHighlightIDs == MergeError.duplicateHighlightIDs)

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        #expect(try decoder.decode(Source.self, from: encoder.encode(source)) == source)
        #expect(try decoder.decode(Tag.self, from: encoder.encode(tag)) == tag)
        #expect(try decoder.decode(Highlight.self, from: encoder.encode(highlight)) == highlight)
    }

    @Test("Source.displayAppName unifies web sources to Web Browser and preserves PDF and app names")
    func sourceDisplayAppName() {
        #expect(Source.webBrowserAppName == "Web Browser")

        let chromeWeb = Source(
            kind: .web,
            canonicalKey: "web:https://example.com",
            title: "Example",
            url: "https://example.com",
            appName: "Google Chrome",
            appBundleID: "com.google.Chrome"
        )
        let safariWeb = Source(
            kind: .web,
            canonicalKey: "web:https://example.com",
            title: "Example",
            url: "https://example.com",
            appName: "Safari",
            appBundleID: "com.apple.Safari"
        )
        let pdfSource = Source(
            kind: .pdf,
            canonicalKey: "file:/Users/u/Book.pdf",
            title: "Book.pdf",
            filePath: "/Users/u/Book.pdf",
            appName: "PDF Expert",
            appBundleID: "com.readdle.PDFExpert-Mac"
        )
        let appSource = Source(
            kind: .app,
            canonicalKey: "app:com.apple.Notes:Scratch",
            title: "Scratch",
            appName: "Notes",
            appBundleID: "com.apple.Notes"
        )

        #expect(chromeWeb.displayAppName == "Web Browser")
        #expect(safariWeb.displayAppName == "Web Browser")
        #expect(pdfSource.displayAppName == "PDF Expert")
        #expect(appSource.displayAppName == "Notes")
    }
}
