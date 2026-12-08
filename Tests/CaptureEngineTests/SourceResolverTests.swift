import Foundation
import KeyboardShortcuts
import os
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
        #expect(chrome.appName == "Web Browser")
        #expect(chrome.appBundleID == "com.google.Chrome")
        #expect(chrome.canonicalKey == "web:https://paulgraham.com/work.html")

        let deniedResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let degraded = deniedResolver.resolve(app: FrontmostAppInfo(pid: 1, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(degraded.kind == .web)
        #expect(degraded.url == nil)
        #expect(degraded.title == "Fallback Title")
        #expect(degraded.appName == "Web Browser")
    }

    @Test("Firefox adapter strips suffix and uses AX address bar URL when available")
    func firefoxAdapter() {
        let ax = StubAX(windowTitle: "Local-First Software — Mozilla Firefox", docPath: nil, firefoxURL: "https://www.inkandswitch.com/local-first/#intro")
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let res = resolver.resolve(app: FrontmostAppInfo(pid: 2, name: "Firefox", bundleID: "org.mozilla.firefox"))
        #expect(res.kind == .web)
        #expect(res.title == "Local-First Software")
        #expect(res.appName == "Web Browser")
        #expect(res.appBundleID == "org.mozilla.firefox")
        #expect(res.canonicalKey == "web:https://www.inkandswitch.com/local-first/")
    }

    @Test("Firefox channels and cross-browser captures unify canonicalKey and Web Browser appName")
    func firefoxChannelsAndCrossBrowserUnification() {
        let devAx = StubAX(
            windowTitle: "How to Do Great Work — Firefox Developer Edition",
            docPath: nil,
            firefoxURL: "paulgraham.com/work.html#top"
        )
        let devResolver = SourceResolver.makeDefault(ax: devAx, scriptRunner: StubScript(output: nil))
        let devResult = devResolver.resolve(
            app: FrontmostAppInfo(pid: 201, name: "Firefox Developer Edition", bundleID: "org.mozilla.firefoxdeveloperedition")
        )
        #expect(devResult.kind == .web)
        #expect(devResult.title == "How to Do Great Work")
        #expect(devResult.url == "https://paulgraham.com/work.html#top")
        #expect(devResult.appName == "Web Browser")
        #expect(devResult.appBundleID == "org.mozilla.firefoxdeveloperedition")
        #expect(devResult.canonicalKey == "web:https://paulgraham.com/work.html")

        let nightlyAx = StubAX(
            windowTitle: "How to Do Great Work — Firefox Nightly",
            docPath: nil,
            firefoxURL: "https://paulgraham.com/work.html?ref=hn"
        )
        let nightlyResolver = SourceResolver.makeDefault(ax: nightlyAx, scriptRunner: StubScript(output: nil))
        let nightlyResult = nightlyResolver.resolve(
            app: FrontmostAppInfo(pid: 202, name: "Firefox Nightly", bundleID: "org.mozilla.nightly")
        )
        #expect(nightlyResult.kind == .web)
        #expect(nightlyResult.title == "How to Do Great Work")
        #expect(nightlyResult.appName == "Web Browser")
        #expect(nightlyResult.appBundleID == "org.mozilla.nightly")
        #expect(nightlyResult.canonicalKey == "web:https://paulgraham.com/work.html")

        let script = StubScript(output: "https://paulgraham.com/work.html?utm_source=newsletter\nHow to Do Great Work")
        let emptyAx = StubAX(windowTitle: nil, docPath: nil, firefoxURL: nil)
        let browserResolver = SourceResolver.makeDefault(ax: emptyAx, scriptRunner: script)

        let chromeResult = browserResolver.resolve(
            app: FrontmostAppInfo(pid: 203, name: "Google Chrome", bundleID: "com.google.Chrome")
        )
        let safariResult = browserResolver.resolve(
            app: FrontmostAppInfo(pid: 204, name: "Safari", bundleID: "com.apple.Safari")
        )

        #expect(chromeResult.canonicalKey == safariResult.canonicalKey)
        #expect(chromeResult.canonicalKey == devResult.canonicalKey)
        #expect(chromeResult.canonicalKey == nightlyResult.canonicalKey)
        #expect(chromeResult.appName == "Web Browser")
        #expect(safariResult.appName == "Web Browser")
    }

    @Test("PDF adapter reads AXDocument path and cleans trailing app name suffix")
    func pdfAdapter() {
        let ax = StubAX(windowTitle: "DDIA.pdf - PDF Expert", docPath: "/Users/czen/Books/DDIA.pdf", firefoxURL: nil)
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let res = resolver.resolve(app: FrontmostAppInfo(pid: 3, name: "PDF Expert", bundleID: "com.readdle.PDFExpert-Mac"))
        #expect(res.kind == .pdf)
        #expect(res.title == "DDIA.pdf")
        #expect(res.appName == "PDF Expert")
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
        #expect(res.appName == "Kindle")
        #expect(res.canonicalKey == "app:com.amazon.Kindle:Kindle")
    }

    @Test("Safari adapter resolves via AppleScript and degrades to cleaned AX title on script denial")
    func safariAdapterSuccessAndFallback() {
        let ax = StubAX(windowTitle: "Swift Evolution — Safari", docPath: nil, firefoxURL: nil)
        let okScript = RecordingScript(output: "https://swift.org/evolution/?ref=hn#proposals\nSwift Evolution Proposals")
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: okScript)

        let safari = resolver.resolve(app: FrontmostAppInfo(pid: 10, name: "Safari", bundleID: "com.apple.Safari"))
        #expect(safari.kind == .web)
        #expect(safari.title == "Swift Evolution Proposals")
        #expect(safari.url == "https://swift.org/evolution/?ref=hn#proposals")
        #expect(safari.appName == "Web Browser")
        #expect(safari.canonicalKey == "web:https://swift.org/evolution/")
        #expect(okScript.lastScript?.contains("tell application \"Safari\"") == true)
        #expect(okScript.lastScript?.contains("URL of front document") == true)
        #expect(okScript.lastScript?.contains("if rawURL is missing value then set rawURL to \"\"") == true)
        #expect(okScript.lastScript?.contains("name of front document") == true)
        #expect(okScript.lastScript?.contains("if rawTitle is missing value then set rawTitle to \"\"") == true)

        let deniedResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: nil))
        let degraded = deniedResolver.resolve(app: FrontmostAppInfo(pid: 10, name: "Safari", bundleID: "com.apple.Safari"))
        #expect(degraded.kind == .web)
        #expect(degraded.url == nil)
        #expect(degraded.title == "Swift Evolution")
        #expect(degraded.canonicalKey == "app:com.apple.Safari:Swift Evolution")
    }

    @Test("Chromium adapter routes Arc, Edge, Brave, and Vivaldi and escapes AppleScript app names")
    func chromiumBundleRoutingAndEscaping() {
        let browsers: [(name: String, bundleID: String)] = [
            ("Arc", "company.thebrowser.Browser"),
            ("Microsoft Edge", "com.microsoft.edgemac"),
            ("Brave Browser", "com.brave.Browser"),
            ("Vivaldi", "com.vivaldi.Vivaldi")
        ]

        for (index, browser) in browsers.enumerated() {
            let ax = StubAX(windowTitle: "Docs — \(browser.name)", docPath: nil, firefoxURL: nil)
            let script = RecordingScript(output: "https://example.com/\(index)?utm_medium=email\nArticle \(index)")
            let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: script)

            let result = resolver.resolve(app: FrontmostAppInfo(pid: pid_t(20 + index), name: browser.name, bundleID: browser.bundleID))
            #expect(result.kind == .web)
            #expect(result.title == "Article \(index)")
            #expect(result.url == "https://example.com/\(index)?utm_medium=email")
            #expect(result.appName == "Web Browser")
            #expect(result.canonicalKey == "web:https://example.com/\(index)")
            #expect(script.lastScript?.contains("tell application \"\(browser.name)\"") == true)
            #expect(script.lastScript?.contains("if rawURL is missing value then set rawURL to \"\"") == true)
            #expect(script.lastScript?.contains("if rawTitle is missing value then set rawTitle to \"\"") == true)
        }

        // Verify quotes, backslashes, and newlines in app.name are escaped before interpolation into AppleScript.
        let trickyName = "My \"Chrome\" \\ Test\nApp"
        let script = RecordingScript(output: nil)
        let ax = StubAX(windowTitle: nil, docPath: nil, firefoxURL: nil)
        let resolver = SourceResolver.makeDefault(ax: ax, scriptRunner: script)
        let escapedResult = resolver.resolve(app: FrontmostAppInfo(pid: 99, name: trickyName, bundleID: "com.google.Chrome"))
        #expect(escapedResult.kind == .web)
        #expect(escapedResult.title == trickyName)
        #expect(script.lastScript?.contains("tell application \"My \\\"Chrome\\\" \\\\ Test\\nApp\"") == true)
    }

    @Test("Chromium adapter falls back to cleaned AX title when AppleScript omits title line or returns whitespace")
    func chromiumScriptPartialAndEmptyOutput() {
        let ax = StubAX(windowTitle: "Fallback Article - Google Chrome", docPath: nil, firefoxURL: nil)

        let urlOnlyResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: "https://example.com/post\n   "))
        let urlOnly = urlOnlyResolver.resolve(app: FrontmostAppInfo(pid: 11, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(urlOnly.kind == .web)
        #expect(urlOnly.url == "https://example.com/post")
        #expect(urlOnly.title == "Fallback Article")
        #expect(urlOnly.canonicalKey == "web:https://example.com/post")

        let blankResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: "   \n  "))
        let blank = blankResolver.resolve(app: FrontmostAppInfo(pid: 11, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(blank.kind == .web)
        #expect(blank.url == nil)
        #expect(blank.title == "Fallback Article")
        #expect(blank.canonicalKey == "app:com.google.Chrome:Fallback Article")

        let missingValueResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: "missing value\nStart Page"))
        let missingValue = missingValueResolver.resolve(app: FrontmostAppInfo(pid: 11, name: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(missingValue.kind == .web)
        #expect(missingValue.url == nil)
        #expect(missingValue.title == "Start Page")
        #expect(missingValue.canonicalKey == "app:com.google.Chrome:Start Page")

        // When AppleScript coerces missing value URL to "" before concatenation, output starts with "\n".
        let startPageResolver = SourceResolver.makeDefault(ax: ax, scriptRunner: StubScript(output: "\nStart Page"))
        let startPage = startPageResolver.resolve(app: FrontmostAppInfo(pid: 11, name: "Safari", bundleID: "com.apple.Safari"))
        #expect(startPage.kind == .web)
        #expect(startPage.url == nil)
        #expect(startPage.title == "Start Page")
        #expect(startPage.canonicalKey == "app:com.apple.Safari:Start Page")
    }

    @Test("Firefox adapter falls back cleanly when address bar URL or window title is missing")
    func firefoxFallbackWithoutURLOrTitle() {
        let axNoURL = StubAX(windowTitle: "Rust Book - Mozilla Firefox", docPath: nil, firefoxURL: nil)
        let resolverNoURL = SourceResolver.makeDefault(ax: axNoURL, scriptRunner: StubScript(output: nil))
        let resNoURL = resolverNoURL.resolve(app: FrontmostAppInfo(pid: 12, name: "Firefox", bundleID: "org.mozilla.firefox"))
        #expect(resNoURL.kind == .web)
        #expect(resNoURL.url == nil)
        #expect(resNoURL.title == "Rust Book")
        #expect(resNoURL.canonicalKey == "app:org.mozilla.firefox:Rust Book")

        let axEmpty = StubAX(windowTitle: nil, docPath: nil, firefoxURL: nil)
        let resolverEmpty = SourceResolver.makeDefault(ax: axEmpty, scriptRunner: StubScript(output: nil))
        let resEmpty = resolverEmpty.resolve(app: FrontmostAppInfo(pid: 13, name: "Firefox", bundleID: "org.mozilla.firefox"))
        #expect(resEmpty.kind == .web)
        #expect(resEmpty.url == nil)
        #expect(resEmpty.title == "Firefox")
        #expect(resEmpty.canonicalKey == "app:org.mozilla.firefox:Firefox")
    }

    @Test("PDF adapter routes Preview, Skim, Zotero, Adobe Reader, and Acrobat Pro and handles missing AXDocument")
    func pdfBundleRoutingAndMissingDocumentFallback() {
        let readers: [(name: String, bundleID: String)] = [
            ("Preview", "com.apple.Preview"),
            ("PDF Expert", "com.readdle.PDFExpert-Mac"),
            ("Skim", "net.sourceforge.skim-app.skim"),
            ("Zotero", "org.zotero.zotero"),
            ("Adobe Acrobat Reader", "com.adobe.Reader"),
            ("Adobe Acrobat", "com.adobe.Acrobat.Pro")
        ]

        for (index, reader) in readers.enumerated() {
            let axWithDoc = StubAX(
                windowTitle: "Paper \(index).pdf — \(reader.name)",
                docPath: "/Users/czen/Papers/Paper \(index).pdf",
                firefoxURL: nil
            )
            let resolver = SourceResolver.makeDefault(ax: axWithDoc, scriptRunner: StubScript(output: nil))
            let res = resolver.resolve(app: FrontmostAppInfo(pid: pid_t(30 + index), name: reader.name, bundleID: reader.bundleID))
            #expect(res.kind == .pdf)
            #expect(res.title == "Paper \(index).pdf")
            #expect(res.filePath == "/Users/czen/Papers/Paper \(index).pdf")
            #expect(res.canonicalKey == "file:/Users/czen/Papers/Paper \(index).pdf")
        }

        // Missing AXDocument falls back to app-scoped canonical key.
        let axNoDoc = StubAX(windowTitle: "Unsaved Draft.pdf - Preview", docPath: nil, firefoxURL: nil)
        let noDocResolver = SourceResolver.makeDefault(ax: axNoDoc, scriptRunner: StubScript(output: nil))
        let noDoc = noDocResolver.resolve(app: FrontmostAppInfo(pid: 40, name: "Preview", bundleID: "com.apple.Preview"))
        #expect(noDoc.kind == .pdf)
        #expect(noDoc.title == "Unsaved Draft.pdf")
        #expect(noDoc.filePath == nil)
        #expect(noDoc.canonicalKey == "app:com.apple.Preview:Unsaved Draft.pdf")

        // Missing window title with valid AXDocument falls back to file basename.
        let axNoTitle = StubAX(windowTitle: nil, docPath: "/Users/czen/Papers/Attention.pdf", firefoxURL: nil)
        let noTitleResolver = SourceResolver.makeDefault(ax: axNoTitle, scriptRunner: StubScript(output: nil))
        let noTitle = noTitleResolver.resolve(app: FrontmostAppInfo(pid: 41, name: "Preview", bundleID: "com.apple.Preview"))
        #expect(noTitle.kind == .pdf)
        #expect(noTitle.title == "Attention.pdf")
        #expect(noTitle.canonicalKey == "file:/Users/czen/Papers/Attention.pdf")
    }

    @Test("Title cleaning handles em-dash, en-dash, hyphen, whitespace, suffix-only titles, and unrelated dashes")
    func titleCleaningEdgeCases() {
        let resolverUnrelated = SourceResolver.makeDefault(
            ax: StubAX(windowTitle: "Chapter 1 - Overview", docPath: nil, firefoxURL: nil),
            scriptRunner: StubScript(output: nil)
        )
        let unrelated = resolverUnrelated.resolve(app: FrontmostAppInfo(pid: 50, name: "Books", bundleID: "com.apple.iBooksX"))
        #expect(unrelated.title == "Chapter 1 - Overview")
        #expect(unrelated.canonicalKey == "app:com.apple.iBooksX:Chapter 1 - Overview")

        let resolverSuffixOnly = SourceResolver.makeDefault(
            ax: StubAX(windowTitle: "   - Notes  ", docPath: nil, firefoxURL: nil),
            scriptRunner: StubScript(output: nil)
        )
        let suffixOnly = resolverSuffixOnly.resolve(app: FrontmostAppInfo(pid: 51, name: "Notes", bundleID: "com.apple.Notes"))
        #expect(suffixOnly.title == "Notes")

        let resolverEmDash = SourceResolver.makeDefault(
            ax: StubAX(windowTitle: "  Design Doc  — Notes  ", docPath: nil, firefoxURL: nil),
            scriptRunner: StubScript(output: nil)
        )
        let emDash = resolverEmDash.resolve(app: FrontmostAppInfo(pid: 52, name: "Notes", bundleID: "com.apple.Notes"))
        #expect(emDash.title == "Design Doc")

        let resolverEnDash = SourceResolver.makeDefault(
            ax: StubAX(windowTitle: "Roadmap – Notes", docPath: nil, firefoxURL: nil),
            scriptRunner: StubScript(output: nil)
        )
        let enDash = resolverEnDash.resolve(app: FrontmostAppInfo(pid: 53, name: "Notes", bundleID: "com.apple.Notes"))
        #expect(enDash.title == "Roadmap")
    }

    @Test("HotkeyService defines expected default shortcuts Option+Shift+H and Option+Shift+N")
    func hotkeyDefaultShortcuts() {
        #expect(
            KeyboardShortcuts.Name.captureSilent.defaultShortcut
                == KeyboardShortcuts.Shortcut(.h, modifiers: [.option, .shift])
        )
        #expect(
            KeyboardShortcuts.Name.captureWithNote.defaultShortcut
                == KeyboardShortcuts.Shortcut(.n, modifiers: [.option, .shift])
        )
        #expect(CaptureMode.silent != CaptureMode.withNote)
        let _: any HotkeyServicing = HotkeyService()
    }
}

private struct StubAX: AccessibilityClient, Sendable {
    let windowTitle: String?
    let docPath: String?
    let firefoxURL: String?

    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { windowTitle }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { docPath }
    func firefoxAddressBarURL(pid: pid_t) -> String? { firefoxURL }
}

private struct StubScript: AppleScriptRunner, Sendable {
    let output: String?

    func run(_ script: String) -> String? {
        output
    }
}

private final class RecordingScript: AppleScriptRunner, Sendable {
    private let output: String?
    private let recorded = OSAllocatedUnfairLock<String?>(initialState: nil)

    init(output: String?) {
        self.output = output
    }

    var lastScript: String? {
        recorded.withLock { $0 }
    }

    func run(_ script: String) -> String? {
        recorded.withLock { $0 = script }
        return output
    }
}
