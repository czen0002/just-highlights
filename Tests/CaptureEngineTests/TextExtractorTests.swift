import Foundation
import os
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

    @Test("Delayed clipboard update succeeds on a later poll tick and restores multi-item clipboard")
    func delayedClipboardUpdateSucceedsOnLaterPollTick() async {
        let ax = FakeAX(selectedText: nil)
        let original = [
            PasteboardItemSnapshot(dataByType: ["public.png": Data([0x89, 0x50, 0x4E, 0x47])]),
            PasteboardItemSnapshot(dataByType: ["public.rtf": Data("rtf-bytes".utf8), "public.utf8-plain-text": Data("original".utf8)])
        ]
        let pb = FakePasteboard(initial: original)
        let poster = FakeKeyPoster {
            Task.detached {
                try? await Task.sleep(nanoseconds: 12_000_000)
                pb.simulateExternalCopy("  Delayed copy result\n")
            }
        }
        let extractor = TextExtractor(
            ax: ax,
            pasteboard: pb,
            keyPoster: poster,
            pollIntervalNanoseconds: 3_000_000,
            timeoutNanoseconds: 120_000_000
        )

        let text = await extractor.extractSelectedText(pid: 77)
        #expect(text == "Delayed copy result")
        #expect(poster.commandCCount == 1)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items == original)
        #expect(pb.restoreCalls[0].markTransient == true)
    }

    @Test("Fallback returning whitespace-only text returns nil and still restores clipboard")
    func fallbackWhitespaceOnlyReturnsNilAndRestoresClipboard() async {
        let ax = FakeAX(selectedText: nil)
        let original = [PasteboardItemSnapshot(dataByType: ["public.html": Data("<p>hi</p>".utf8)])]
        let pb = FakePasteboard(initial: original)
        let poster = FakeKeyPoster { pb.simulateExternalCopy("  \n\t  ") }
        let extractor = TextExtractor(
            ax: ax,
            pasteboard: pb,
            keyPoster: poster,
            pollIntervalNanoseconds: 1_000_000,
            timeoutNanoseconds: 30_000_000
        )

        let text = await extractor.extractSelectedText(pid: 99)
        #expect(text == nil)
        #expect(poster.commandCCount == 1)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items == original)
        #expect(pb.restoreCalls[0].markTransient == true)
    }

    @Test("Empty initial clipboard still restores empty snapshot with TransientType")
    func emptyInitialClipboardRestoresEmptySnapshot() async {
        let ax = FakeAX(selectedText: nil)
        let pb = FakePasteboard(initial: [])
        let poster = FakeKeyPoster { pb.simulateExternalCopy("Fresh selection") }
        let extractor = TextExtractor(
            ax: ax,
            pasteboard: pb,
            keyPoster: poster,
            pollIntervalNanoseconds: 1_000_000,
            timeoutNanoseconds: 30_000_000
        )

        let text = await extractor.extractSelectedText(pid: 101)
        #expect(text == "Fresh selection")
        #expect(pb.snapshotCallCount == 1)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items.isEmpty)
        #expect(pb.restoreCalls[0].markTransient == true)
    }

    @Test("Task cancellation during clipboard polling returns nil and still restores clipboard")
    func cancellationDuringPollingRestoresClipboard() async {
        let ax = FakeAX(selectedText: nil)
        let original = [PasteboardItemSnapshot(dataByType: ["public.png": Data([1, 2, 3, 4])])]
        let pb = FakePasteboard(initial: original)
        let poster = FakeKeyPoster()
        let extractor = TextExtractor(
            ax: ax,
            pasteboard: pb,
            keyPoster: poster,
            pollIntervalNanoseconds: 10_000_000,
            timeoutNanoseconds: 500_000_000
        )

        let task = Task {
            await extractor.extractSelectedText(pid: 202)
        }
        try? await Task.sleep(nanoseconds: 15_000_000)
        task.cancel()
        let text = await task.value

        #expect(text == nil)
        #expect(pb.restoreCalls.count == 1)
        #expect(pb.restoreCalls[0].items == original)
        #expect(pb.restoreCalls[0].markTransient == true)
    }
}

@Suite("CaptureEngine Accessibility Helpers")
struct AccessibilityHelperTests {
    @Test("Decodes file:// URLs with spaces and CJK characters to POSIX paths")
    func decodesFileURLToPosixPath() {
        let encoded = "file:///Users/czen/Documents/My%20Paper%20%E4%B8%AD%E6%96%87.pdf"
        #expect(LiveAccessibilityClient.decodeDocumentPath(encoded) == "/Users/czen/Documents/My Paper 中文.pdf")

        let localhostURL = "file://localhost/Users/czen/Notes/Read%20Me.pdf"
        #expect(LiveAccessibilityClient.decodeDocumentPath(localhostURL) == "/Users/czen/Notes/Read Me.pdf")

        let rawPosix = "/Users/czen/Documents/Literal%20Name.pdf"
        #expect(LiveAccessibilityClient.decodeDocumentPath(rawPosix) == "/Users/czen/Documents/Literal%20Name.pdf")

        #expect(LiveAccessibilityClient.decodeDocumentPath("https://example.com/doc.pdf") == nil)
        #expect(LiveAccessibilityClient.decodeDocumentPath("   ") == nil)
    }

    @Test("Extracts only http/https URLs from Firefox address bar values")
    func extractsHTTPURLFromAddressBarValue() {
        #expect(LiveAccessibilityClient.extractHTTPURL(from: "  https://example.com/article?a=1  ") == "https://example.com/article?a=1")
        #expect(LiveAccessibilityClient.extractHTTPURL(from: "HTTP://localhost:8080/page") == "HTTP://localhost:8080/page")
        #expect(LiveAccessibilityClient.extractHTTPURL(from: "about:preferences") == nil)
        #expect(LiveAccessibilityClient.extractHTTPURL(from: "swift concurrency guide") == nil)
    }

    @Test("Extracts full and scheme-less Firefox browser URLs while rejecting search queries and non-HTTP schemes")
    func extractsBrowserURLFromAddressBarValue() {
        // Explicit http/https URLs
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "  https://paulgraham.com/work.html?utm_source=x  ") == "https://paulgraham.com/work.html?utm_source=x")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "http://example.com/path#sec") == "http://example.com/path#sec")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "HTTP://localhost:8080/page") == "HTTP://localhost:8080/page")

        // Scheme-less Firefox URLs
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "paulgraham.com/work.html") == "https://paulgraham.com/work.html")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "  docs.swift.org/swift-book?q=1#top  ") == "https://docs.swift.org/swift-book?q=1#top")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "en.wikipedia.org/wiki/Swift") == "https://en.wikipedia.org/wiki/Swift")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "zh.wikipedia.org/wiki/快速排序") == "https://zh.wikipedia.org/wiki/快速排序")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "localhost:3000/docs") == "http://localhost:3000/docs")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "localhost") == "http://localhost")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "127.0.0.1:8080/health") == "http://127.0.0.1:8080/health")
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "192.168.1.10/status") == "https://192.168.1.10/status")

        // Rejections: search text, internal browser pages, non-http schemes, plain words, malformed hosts
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "search query with spaces") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "hello world") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "about:blank") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "about:preferences") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "moz-extension://abc-123/popup.html") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "file:///Users/czen/paper.pdf") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "javascript:void(0)") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "data:text/html,<h1>hi</h1>") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "plainword") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "   \n\t ") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "3.14") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "foo:bar") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "user@example.com") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: ".example.com") == nil)
        #expect(LiveAccessibilityClient.extractBrowserURL(from: "example..com") == nil)
    }
}

private final class FakeAX: AccessibilityClient, Sendable {
    private let selectedText: String?

    init(selectedText: String?) {
        self.selectedText = selectedText
    }

    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { selectedText }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private final class FakePasteboard: PasteboardClient, Sendable {
    struct RestoreCall: Equatable, Sendable {
        let items: [PasteboardItemSnapshot]
        let markTransient: Bool
    }

    private struct State: Sendable {
        var changeCount: Int = 1
        var currentItems: [PasteboardItemSnapshot]
        var plainText: String?
        var snapshotCallCount: Int = 0
        var restoreCalls: [RestoreCall] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    init(initial: [PasteboardItemSnapshot]) {
        let initialPlainText = initial.first?.dataByType["public.utf8-plain-text"].flatMap { String(data: $0, encoding: .utf8) }
        self.state = OSAllocatedUnfairLock(initialState: State(currentItems: initial, plainText: initialPlainText))
    }

    var changeCount: Int {
        state.withLock { $0.changeCount }
    }

    var snapshotCallCount: Int {
        state.withLock { $0.snapshotCallCount }
    }

    var restoreCalls: [RestoreCall] {
        state.withLock { $0.restoreCalls }
    }

    func snapshot() -> [PasteboardItemSnapshot] {
        state.withLock { state in
            state.snapshotCallCount += 1
            return state.currentItems
        }
    }

    func readPlainText() -> String? {
        state.withLock { $0.plainText }
    }

    func restore(_ items: [PasteboardItemSnapshot], markTransient: Bool) {
        state.withLock { state in
            state.changeCount += 1
            state.currentItems = items
            state.plainText = items.first?.dataByType["public.utf8-plain-text"].flatMap { String(data: $0, encoding: .utf8) }
            state.restoreCalls.append(RestoreCall(items: items, markTransient: markTransient))
        }
    }

    func simulateExternalCopy(_ text: String) {
        state.withLock { state in
            state.changeCount += 1
            state.plainText = text
            state.currentItems = [PasteboardItemSnapshot(dataByType: ["public.utf8-plain-text": Data(text.utf8)])]
        }
    }
}

private final class FakeKeyPoster: KeyEventPoster, Sendable {
    private let count = OSAllocatedUnfairLock(initialState: 0)
    private let onPost: (@Sendable () -> Void)?

    init(onPost: (@Sendable () -> Void)? = nil) {
        self.onPost = onPost
    }

    var commandCCount: Int {
        count.withLock { $0 }
    }

    func postCommandC() {
        count.withLock { $0 += 1 }
        onPost?()
    }
}
