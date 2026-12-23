import AppLocalization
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
        let otherSrc = CapturedSource(kind: .pdf, title: "Other Reading", url: nil, filePath: "/other.pdf", appName: "Preview", appBundleID: "p", canonicalKey: "file:/other.pdf")

        _ = try repo.saveCaptured(CapturedPayload(quote: "Reliability and C++ fault-tolerance", source: src, capturedAt: Date()), note: "核心架构原则", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Unrelated paragraph", source: otherSrc, capturedAt: Date()), note: "", tagNames: [])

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

    @Test("Search combines cleanly with annotated, unannotated, source, and tag filters for both LIKE and FTS5")
    func searchCombinedWithFilters() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let srcA = CapturedSource(kind: .web, title: "Alpha Guide", url: "https://a.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://a.example")
        let srcB = CapturedSource(kind: .web, title: "Beta Guide", url: "https://b.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://b.example")

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "Swift concurrency actor model", source: srcA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: ["swift"]
        )
        let h2 = try repo.saveCaptured(
            CapturedPayload(quote: "Swift structured concurrency", source: srcA, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "Important note",
            tagNames: ["swift", "async"]
        )
        let h3 = try repo.saveCaptured(
            CapturedPayload(quote: "Swift compiler diagnostics", source: srcB, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: ["compiler"]
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Rust borrow checker rules", source: srcA, capturedAt: Date(timeIntervalSince1970: 400)),
            note: "",
            tagNames: ["swift", "async"]
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Postgres indexing basics", source: srcB, capturedAt: Date(timeIntervalSince1970: 500)),
            note: "Database note",
            tagNames: ["compiler"]
        )

        let swiftTagID = try #require(h1.tags.first(where: { $0.normalizedName == "swift" })?.id)
        let asyncTagID = try #require(h2.tags.first(where: { $0.normalizedName == "async" })?.id)

        // FTS5 (>= 3 chars) + filters
        let annotatedFTS = try repo.fetchHighlights(filter: .annotated, searchQuery: "Swift")
        #expect(annotatedFTS.map(\.id) == [h2.id])

        let unannotatedFTS = try repo.fetchHighlights(filter: .unannotated, searchQuery: "Swift")
        #expect(Set(unannotatedFTS.map(\.id)) == Set([h1.id, h3.id]))

        let sourceAFTS = try repo.fetchHighlights(filter: .source(h1.source.id), searchQuery: "Swift")
        #expect(Set(sourceAFTS.map(\.id)) == Set([h1.id, h2.id]))

        let tagAsyncFTS = try repo.fetchHighlights(filter: .tag(asyncTagID), searchQuery: "Swift")
        #expect(tagAsyncFTS.map(\.id) == [h2.id])

        // LIKE (1-2 chars) + filters (verifies OR clauses are properly parenthesized with AND)
        let annotatedLike = try repo.fetchHighlights(filter: .annotated, searchQuery: "Sw")
        #expect(annotatedLike.map(\.id) == [h2.id])

        let unannotatedLike = try repo.fetchHighlights(filter: .unannotated, searchQuery: "Sw")
        #expect(Set(unannotatedLike.map(\.id)) == Set([h1.id, h3.id]))

        let sourceBLike = try repo.fetchHighlights(filter: .source(h3.source.id), searchQuery: "Sw")
        #expect(sourceBLike.map(\.id) == [h3.id])

        let tagSwiftLike = try repo.fetchHighlights(filter: .tag(swiftTagID), searchQuery: "Sw")
        #expect(Set(tagSwiftLike.map(\.id)) == Set([h1.id, h2.id]))

        // Source title match with LIKE fallback (2 chars)
        let sourceTitleLike = try repo.fetchHighlights(filter: .source(h3.source.id), searchQuery: "Be")
        #expect(sourceTitleLike.count == 2)
        #expect(try repo.fetchHighlights(filter: .source(h1.source.id), searchQuery: "Be").isEmpty)
    }

    @Test("Short-query LIKE fallback escapes %, _, and \\ wildcards literally")
    func likeFallbackEscapesWildcards() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .web, title: "Plain Title", url: "https://w.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://w.example")

        let percent = try repo.saveCaptured(CapturedPayload(quote: "Growth reached 100% YoY", source: src, capturedAt: Date()), note: "", tagNames: [])
        let underscore = try repo.saveCaptured(CapturedPayload(quote: "Use snake_case naming", source: src, capturedAt: Date()), note: "", tagNames: [])
        let backslash = try repo.saveCaptured(CapturedPayload(quote: "Path C:\\Users\\Admin", source: src, capturedAt: Date()), note: "", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Ordinary sentence without symbols", source: src, capturedAt: Date()), note: "", tagNames: [])

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "%").map(\.id) == [percent.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "_").map(\.id) == [underscore.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "\\").map(\.id) == [backslash.id])
    }

    @Test("Multi-word FTS5 queries match across terms and mixed-length tokens stay safe")
    func multiWordAndPunctuationFTS5Queries() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)
        let src = CapturedSource(kind: .web, title: "Systems Engineering", url: "https://sys.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://sys.example")

        let h1 = try repo.saveCaptured(
            CapturedPayload(quote: "Reliability and C++ fault-tolerance in distributed nodes", source: src, capturedAt: Date()),
            note: "foo:bar reference",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Only Reliability mentioned here", source: src, capturedAt: Date()),
            note: "",
            tagNames: []
        )

        // All tokens >= 3 chars: matches both non-adjacent tokens across fields
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Reliability fault").map(\.id) == [h1.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Systems tolerance").map(\.id) == [h1.id])

        // Mixed-length tokens combine FTS5 for >=3-char tokens with LIKE for 1-2-char tokens
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "in distributed").map(\.id) == [h1.id])

        // Additional FTS5 syntax stress cases: must never throw
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "foo:bar").map(\.id) == [h1.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "NEAR(Reliability nodes)").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "(Reliability OR foo) -bar ^baz").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "\"\"\"").isEmpty)
    }

    @Test("Multi-word mixed-length and short-token queries match non-contiguous terms in English and Chinese")
    func mixedLengthAndMultiShortTokenQueries() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let goSrc = CapturedSource(kind: .web, title: "Go Blog", url: "https://go.dev/blog", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://go.dev/blog")
        let cnSrc = CapturedSource(kind: .pdf, title: "分布式系统设计", url: nil, filePath: "/ddia.pdf", appName: "Preview", appBundleID: "p", canonicalKey: "file:/ddia.pdf")

        let goHighlight = try repo.saveCaptured(
            CapturedPayload(quote: "Go supports structured concurrency cleanly", source: goSrc, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let cnHighlight = try repo.saveCaptured(
            CapturedPayload(quote: "高可用存储架构演进", source: cnSrc, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "核心原理",
            tagNames: []
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Rust async runtime overview", source: goSrc, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Go concurrency").map(\.id) == [goHighlight.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "系统 设计").map(\.id) == [cnHighlight.id])
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "Go Rust").count == 1)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "系统 演进").map(\.id) == [cnHighlight.id])
    }

    @Test("FTS5 index stays in sync after mergeSources, deleteHighlight, and deleteSource")
    func ftsSyncOnMergeAndDelete() throws {
        let db = try DatabaseManager.openInMemory()
        let repo = SQLiteHighlightRepository(dbWriter: db.dbWriter)

        let oldSrc = CapturedSource(kind: .web, title: "LegacyBookTitle", url: "https://old.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://old.example")
        let targetSrc = CapturedSource(kind: .web, title: "CanonicalBookTitle", url: "https://new.example", filePath: nil, appName: "Safari", appBundleID: "s", canonicalKey: "web:https://new.example")

        let moved = try repo.saveCaptured(CapturedPayload(quote: "MovedPassageAlpha", source: oldSrc, capturedAt: Date()), note: "", tagNames: [])
        let kept = try repo.saveCaptured(CapturedPayload(quote: "TargetPassageBeta", source: targetSrc, capturedAt: Date()), note: "", tagNames: [])

        try repo.mergeSources(from: moved.source.id, into: kept.source.id)

        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "LegacyBookTitle").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "CanonicalBookTitle").count == 2)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "MovedPassageAlpha").map(\.id) == [moved.id])

        try repo.deleteHighlight(id: moved.id)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "MovedPassageAlpha").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "CanonicalBookTitle").map(\.id) == [kept.id])

        try repo.deleteSource(id: kept.source.id)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "CanonicalBookTitle").isEmpty)
        #expect(try repo.fetchHighlights(filter: .all, searchQuery: "TargetPassageBeta").isEmpty)
    }

    @Test("SearchQueryBuilder selects none, escaped LIKE, FTS5, or combined strategies")
    func searchQueryBuilderStrategies() {
        #expect(SearchQueryBuilder.strategy(for: "") == .none)
        #expect(SearchQueryBuilder.strategy(for: " \t\n ") == .none)
        #expect(SearchQueryBuilder.strategy(for: "架构") == .like(patterns: ["%架构%"]))
        #expect(SearchQueryBuilder.strategy(for: "系统 设计") == .like(patterns: ["%系统%", "%设计%"]))
        #expect(SearchQueryBuilder.strategy(for: "%") == .like(patterns: ["%\\%%"]))
        #expect(SearchQueryBuilder.strategy(for: "_") == .like(patterns: ["%\\_%"]))
        #expect(SearchQueryBuilder.strategy(for: "\\") == .like(patterns: ["%\\\\%"]))
        #expect(SearchQueryBuilder.strategy(for: "\\%") == .like(patterns: ["%\\\\\\%%"]))
        #expect(SearchQueryBuilder.strategy(for: "C++") == .fts5(matchExpression: "\"C++\""))
        #expect(SearchQueryBuilder.strategy(for: "\"smart:ptr\"") == .fts5(matchExpression: "\"\"\"smart:ptr\"\"\""))
        #expect(SearchQueryBuilder.strategy(for: "  Reliab   fault  ") == .fts5(matchExpression: "\"Reliab\" \"fault\""))
        #expect(
            SearchQueryBuilder.strategy(for: "Go concurrency")
                == .combined(fts5MatchExpression: "\"concurrency\"", likePatterns: ["%Go%"])
        )
        #expect(
            SearchQueryBuilder.strategy(for: "OR NOT : *")
                == .combined(fts5MatchExpression: "\"NOT\"", likePatterns: ["%OR%", "%:%", "%*%"])
        )
        #expect(SearchQueryBuilder.strategy(for: "OR : *") == .like(patterns: ["%OR%", "%:%", "%*%"]))
    }

    @Test("StorageError provides localized Chinese error descriptions")
    func storageErrorLocalizedDescriptions() {
        StorageTestLocalizationLock.withLanguage(.zhHans) {
            #expect(StorageError.highlightNotFound(UUID()).errorDescription == "找不到指定的高亮记录")
            #expect(StorageError.sourceNotFound(UUID()).errorDescription == "找不到指定的来源记录")
            #expect(StorageError.notImplemented("sync").errorDescription == "功能尚未实现：sync")
        }
    }
}
