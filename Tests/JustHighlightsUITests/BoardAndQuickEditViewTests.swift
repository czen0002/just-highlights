import AppKit
import AppLocalization
import CoreModel
import Foundation
import Storage
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("BoardGridView & QuickEditHighlightSheet Sage Archive Redesign", .serialized)
@MainActor
struct BoardAndQuickEditViewTests {
    // MARK: - BoardGridView

    @Test("BoardGridView renders localized subheader, card counts, drag guidance, undo badge, and cards across all languages")
    func boardGridViewRendersLocalizedSubheaderAndCardsAcrossLanguages() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(
            kind: .web,
            title: "Tools for Thought & Quiet Margins",
            url: "https://example.com/tools",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/tools"
        )
        let sourceB = CapturedSource(
            kind: .pdf,
            title: "The Elements of Typographic Style",
            url: nil,
            filePath: "/books/elements.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/elements.pdf"
        )
        _ = try repo.saveCaptured(
            CapturedPayload(
                quote: "Good tools disappear into the rhythm of thought.",
                source: sourceA,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "Core capture principle",
            tagNames: ["workflow"]
        )
        let second = try repo.saveCaptured(
            CapturedPayload(
                quote: "Typography exists to honor content.",
                source: sourceB,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_200)
            ),
            note: "",
            tagNames: ["typography"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            vm.filter = .all
            vm.searchQuery = ""
            vm.reload()

            let board = BoardGridView(vm: vm)
            let window = makeHostedWindow(
                rootView: board
                    .frame(width: 980, height: 700)
                    .environment(\.appLanguage, lang),
                size: NSSize(width: 980, height: 700)
            )
            defer { window.close() }

            let rendered = collectSwiftUITextStrings(for: board, language: lang)
            #expect(rendered.contains(L10n.Board.title(language: lang)))
            #expect(rendered.contains(L10n.Board.cardCount(2, language: lang)))
            #expect(rendered.contains(L10n.Board.dragHintShort(language: lang)))
            #expect(rendered.contains(L10n.Board.undoBadge(language: lang)))
            #expect(rendered.contains("Tools for Thought & Quiet Margins"))
            #expect(rendered.contains("Good tools disappear into the rhythm of thought."))
            #expect(rendered.contains("Core capture principle"))
            #expect(rendered.contains("#workflow"))
            #expect(rendered.contains("#typography"))

            // Singular count check when filtered to one source
            vm.filter = .source(second.source.id)
            vm.reload()
            let singularRendered = collectSwiftUITextStrings(for: BoardGridView(vm: vm), language: lang)
            #expect(singularRendered.contains(L10n.Board.cardCount(1, language: lang)))
        }
    }

    @Test("BoardGridView renders localized 3-state empty views across all languages with independent clearing")
    func boardGridViewRendersLocalizedEmptyStatesAcrossLanguages() throws {
        let populatedRepo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = CapturedSource(
            kind: .web,
            title: "Local-First Software",
            url: "https://example.com/local-first",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/local-first"
        )
        let sourceB = CapturedSource(
            kind: .pdf,
            title: "Quiet Margins",
            url: nil,
            filePath: "/books/quiet-margins.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/quiet-margins.pdf"
        )
        _ = try populatedRepo.saveCaptured(
            CapturedPayload(
                quote: "Ownership means your notes live on your own machine.",
                source: sourceA,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Annotated",
            tagNames: ["workflow"]
        )
        let savedB = try populatedRepo.saveCaptured(
            CapturedPayload(
                quote: "Margins invite contemplation.",
                source: sourceB,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "",
            tagNames: ["typography"]
        )

        let vm = LibraryViewModel(repository: populatedRepo)
        vm.reload()
        let workflowTagID = try #require(vm.tags.first(where: { $0.tag.normalizedName == "workflow" })?.id)
        let zeroResultFilter = HighlightFilter(
            annotationScope: .unannotated,
            sourceIDs: [savedB.source.id],
            tagIDs: [workflowTagID]
        )

        let emptyRepo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let emptyLibraryVM = LibraryViewModel(repository: emptyRepo)
        emptyLibraryVM.reload()

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            // 1. Truly empty library state
            let emptyView = BoardGridView(vm: emptyLibraryVM)
            let emptyWindow = makeHostedWindow(
                rootView: emptyView
                    .frame(width: 900, height: 640)
                    .environment(\.appLanguage, lang),
                size: NSSize(width: 900, height: 640)
            )
            defer { emptyWindow.close() }

            let emptyStrings = collectSwiftUITextStrings(for: emptyView, language: lang)
            #expect(emptyStrings.contains(L10n.Board.title(language: lang)))
            #expect(emptyStrings.contains(L10n.Board.cardCount(0, language: lang)))
            #expect(emptyStrings.contains(L10n.Board.emptyTitle(language: lang)))
            #expect(emptyStrings.contains(L10n.HighlightList.emptyDescription(language: lang)))
            #expect(emptyStrings.contains(L10n.Board.returnToListButton(language: lang)))
            #expect(!emptyStrings.contains(L10n.HighlightList.emptyFilteredTitle(language: lang)))
            #expect(!emptyStrings.contains(L10n.HighlightList.clearFiltersButton(language: lang)))
            #expect(!emptyStrings.contains(L10n.HighlightList.clearSearchButton(language: lang)))

            // 2. Active orthogonal filter with 0 results (no search query)
            vm.searchQuery = ""
            vm.filter = zeroResultFilter
            vm.reload()
            #expect(vm.highlights.isEmpty)
            let filteredView = BoardGridView(vm: vm)
            let filteredWindow = makeHostedWindow(
                rootView: filteredView
                    .frame(width: 900, height: 640)
                    .environment(\.appLanguage, lang),
                size: NSSize(width: 900, height: 640)
            )
            defer { filteredWindow.close() }

            let filteredStrings = collectSwiftUITextStrings(for: filteredView, language: lang)
            #expect(filteredStrings.contains(L10n.Board.title(language: lang)))
            #expect(filteredStrings.contains(L10n.Board.cardCount(0, language: lang)))
            #expect(filteredStrings.contains(L10n.HighlightList.emptyFilteredTitle(language: lang)))
            #expect(filteredStrings.contains(L10n.HighlightList.emptyFilteredDescription(language: lang)))
            #expect(filteredStrings.contains(L10n.HighlightList.clearFiltersButton(language: lang)))
            #expect(filteredStrings.contains(L10n.Board.returnToListButton(language: lang)))
            #expect(!filteredStrings.contains(L10n.Board.emptyTitle(language: lang)))
            #expect(!filteredStrings.contains(L10n.HighlightList.clearSearchButton(language: lang)))

            // 3. Active search + active filter with 0 results -> BOTH Clear Search & Clear Filters rendered
            vm.searchQuery = "no-such-match-xyz"
            vm.filter = zeroResultFilter
            vm.reload()
            let searchAndFilterView = BoardGridView(vm: vm)
            let searchAndFilterWindow = makeHostedWindow(
                rootView: searchAndFilterView
                    .frame(width: 900, height: 640)
                    .environment(\.appLanguage, lang),
                size: NSSize(width: 900, height: 640)
            )
            defer { searchAndFilterWindow.close() }

            let searchAndFilterStrings = collectSwiftUITextStrings(for: searchAndFilterView, language: lang)
            #expect(searchAndFilterStrings.contains(L10n.Board.title(language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.Board.cardCount(0, language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.HighlightList.emptySearchTitle(language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.Board.emptySearchDescription(language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.HighlightList.clearSearchButton(language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.HighlightList.clearFiltersButton(language: lang)))
            #expect(searchAndFilterStrings.contains(L10n.Board.returnToListButton(language: lang)))

            // Independent clearing: clearing search preserves active filter
            vm.searchQuery = ""
            vm.reload()
            #expect(vm.filter == zeroResultFilter)
            #expect(LibraryEmptyStateKind.resolve(searchQuery: vm.searchQuery, filter: vm.filter) == .emptyFiltered)

            // Independent clearing: clearing filters preserves search query (search-only empty state)
            vm.searchQuery = "no-such-match-xyz"
            vm.filter = zeroResultFilter
            vm.reload()
            vm.filter = .all
            vm.reload()
            #expect(vm.searchQuery == "no-such-match-xyz")
            let searchOnlyStrings = collectSwiftUITextStrings(for: BoardGridView(vm: vm), language: lang)
            #expect(searchOnlyStrings.contains(L10n.HighlightList.emptySearchTitle(language: lang)))
            #expect(searchOnlyStrings.contains(L10n.Board.emptySearchDescription(language: lang)))
            #expect(searchOnlyStrings.contains(L10n.HighlightList.clearSearchButton(language: lang)))
            #expect(searchOnlyStrings.contains(L10n.Board.returnToListButton(language: lang)))
            #expect(!searchOnlyStrings.contains(L10n.HighlightList.clearFiltersButton(language: lang)))
        }
    }

    // MARK: - QuickEditHighlightSheet

    @Test("QuickEditHighlightSheet renders 560pt modal with localized header, optional note badge, suggestions, and Save Changes across all languages")
    func quickEditHighlightSheetRendersLocalizedCopyAnd560WidthAcrossLanguages() {
        let (detail, availableTags) = makeSampleDetailAndTags()

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let sheet = QuickEditHighlightSheet(
                detail: detail,
                availableTags: availableTags
            ) { _, _, _ in }

            let hostingController = NSHostingController(
                rootView: sheet.environment(\.appLanguage, lang)
            )
            hostingController.sceneBridgingOptions = .all
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 680),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentViewController = hostingController
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderBack(nil)
            renderWindow(window)
            defer { window.close() }

            let fittingWidth = hostingController.view.fittingSize.width
            #expect(
                abs(fittingWidth - 560) <= 2,
                "Expected QuickEditHighlightSheet width to be 560pt, got \(fittingWidth)pt"
            )

            let rendered = collectSwiftUITextStrings(for: sheet, language: lang)
            #expect(rendered.contains(L10n.QuickEdit.title(language: lang)))
            #expect(rendered.contains(detail.source.title))
            #expect(rendered.contains(L10n.Inspector.quoteTitle(language: lang)))
            #expect(rendered.contains(L10n.Inspector.noteTitle(language: lang)))
            #expect(rendered.contains(L10n.QuickEdit.noteOptional(language: lang)))
            #expect(rendered.contains(L10n.Inspector.tagsTitle(language: lang)))
            #expect(rendered.contains(L10n.QuickEdit.tagsSuggestedLabel(language: lang)))
            #expect(rendered.contains(L10n.QuickEdit.footerHint(language: lang)))
            #expect(rendered.contains(L10n.App.cancel(language: lang)))
            #expect(rendered.contains(L10n.QuickEdit.saveChanges(language: lang)))
            #expect(rendered.contains("#workflow"))
            #expect(rendered.contains("#typography"))
        }
    }

    @Test("QuickEditHighlightSheet commits pending tag input on Save across all languages")
    func quickEditHighlightSheetCommitsPendingTagInputOnSaveAcrossLanguages() throws {
        let (detail, availableTags) = makeSampleDetailAndTags()

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            var savedPayload: (quote: String, note: String, tagNames: [String])?

            let sheet = QuickEditHighlightSheet(
                detail: detail,
                availableTags: availableTags
            ) { quote, note, tagNames in
                savedPayload = (quote, note, tagNames)
            }

            let window = makeHostedWindow(
                rootView: sheet.environment(\.appLanguage, lang),
                size: NSSize(width: 560, height: 640)
            )
            defer { window.close() }

            let rootView = try #require(window.contentView)

            // Enter an unsubmitted tag into the tag NSTextField (without pressing Return or comma)
            let tagField = try #require(
                descendants(of: rootView, matching: NSTextField.self).first(where: { $0.isEditable }),
                "Expected editable tag NSTextField in hosted QuickEditHighlightSheet"
            )
            tagField.stringValue = "archival"
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: tagField)
            renderWindow(window)

            // Trigger Save Changes button (bottom-right action in footer)
            let saveButtonProxy = try #require(
                hostedBottomRightActionProxy(in: window),
                "Expected Save Changes button proxy in hosted QuickEditHighlightSheet footer"
            )
            clickViewCenter(saveButtonProxy, in: window)
            renderWindow(window)

            let payload = try #require(
                savedPayload,
                "Expected onSave to be invoked when clicking Save Changes in language \(lang.rawValue)"
            )
            #expect(payload.quote == detail.highlight.quote)
            #expect(payload.note == detail.highlight.note)
            #expect(payload.tagNames == ["workflow", "archival"])
        }
    }

    @Test("BoardCardView maintains identical card height when toggling isDropTargeted and stretches evenly across a grid row")
    func boardCardViewDropTargetHeightStabilityAndEqualRowStretch() throws {
        let (detail, _) = makeSampleDetailAndTags()

        // 1. Toggling isDropTargeted must not shift card height, and renders localized Drop to Merge badge
        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            let normalCard = BoardCardView(detail: detail, isDropTargeted: false)
                .frame(width: 320)
                .environment(\.appLanguage, lang)
            let targetedCard = BoardCardView(detail: detail, isDropTargeted: true)
                .frame(width: 320)
                .environment(\.appLanguage, lang)

            let normalController = NSHostingController(rootView: normalCard)
            let targetedController = NSHostingController(rootView: targetedCard)
            let normalHeight = normalController.view.fittingSize.height
            let targetedHeight = targetedController.view.fittingSize.height

            #expect(normalHeight >= 168, "Expected BoardCardView minHeight >= 168pt, got \(normalHeight)pt")
            #expect(
                abs(targetedHeight - normalHeight) <= 0.5,
                "Toggling isDropTargeted shifted BoardCardView height from \(normalHeight)pt to \(targetedHeight)pt in \(lang.rawValue)"
            )

            let targetedStrings = collectSwiftUITextStrings(
                for: BoardCardView(detail: detail, isDropTargeted: true),
                language: lang
            )
            #expect(targetedStrings.contains(L10n.Board.dropToMergeBadge(language: lang)))
        }

        // 2. Short card and tall card in the same LazyVGrid row stretch to identical height
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let shortDetail = HighlightDetail(
            highlight: Highlight(
                id: UUID(),
                sourceID: detail.source.id,
                quote: "Short quote.",
                note: "",
                createdAt: now,
                updatedAt: now
            ),
            source: detail.source,
            tags: []
        )
        let tallDetail = HighlightDetail(
            highlight: Highlight(
                id: UUID(),
                sourceID: detail.source.id,
                quote: "Good tools disappear into the rhythm of thought; they preserve the spark of a passage without demanding your attention or polluting your clipboard across long reading sessions and deep archival curation workflows.",
                note: "Detailed personal annotation attached to the taller card in the row.",
                createdAt: now,
                updatedAt: now
            ),
            source: detail.source,
            tags: [
                CoreModel.Tag(id: UUID(), name: "workflow", normalizedName: "workflow"),
                CoreModel.Tag(id: UUID(), name: "calm-ui", normalizedName: "calm-ui"),
                CoreModel.Tag(id: UUID(), name: "archival", normalizedName: "archival"),
            ]
        )

        let heightBox = CardHeightBox()
        let gridView = LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: SageSpacing.gutterLG)],
            alignment: .leading,
            spacing: SageSpacing.gutterLG
        ) {
            ForEach([shortDetail, tallDetail]) { item in
                BoardCardView(detail: item, isDropTargeted: false)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: CardHeightsPreferenceKey.self,
                                value: [item.id: proxy.size.height]
                            )
                        }
                    )
            }
        }
        .padding(SageSpacing.pageMargin)
        .frame(width: 720, alignment: .topLeading)
        .onPreferenceChange(CardHeightsPreferenceKey.self) { heights in
            heightBox.heights = heights
        }

        let window = makeHostedWindow(rootView: gridView, size: NSSize(width: 720, height: 420))
        defer { window.close() }

        let shortHeight = try #require(heightBox.heights[shortDetail.id])
        let tallHeight = try #require(heightBox.heights[tallDetail.id])
        #expect(shortHeight >= 168)
        #expect(tallHeight >= 168)
        #expect(
            abs(shortHeight - tallHeight) <= 1.0,
            "Expected short card (\(shortHeight)pt) and tall card (\(tallHeight)pt) in the same row to stretch evenly"
        )
    }

    @Test("QuickEditHighlightSheet renders removable tag chips, guards blank quote, and normalizes tag commits")
    func quickEditHighlightSheetRendersRemovableTagChipsGuardsBlankQuoteAndNormalizesTags() throws {
        // 1. Tag merge helper handles English/Chinese commas, newlines, # prefixes, and case-insensitive dedup
        let merged = QuickEditHighlightSheet.mergePendingTagInput(
            " #Archival, calm-ui，WORKFLOW\nreading ",
            into: ["workflow"]
        )
        #expect(merged == ["workflow", "Archival", "calm-ui", "reading"])

        // 2. Hosted sheet with active tags renders removable SageTagChip (onRemove != nil) and focuses Note field
        let (detail, availableTags) = makeSampleDetailAndTags()
        var saveCallCount = 0
        let sheet = QuickEditHighlightSheet(
            detail: detail,
            availableTags: availableTags
        ) { _, _, _ in
            saveCallCount += 1
        }
        let hasRemovableTagChip = containsRemovableTagChip(in: sheet)
        #expect(hasRemovableTagChip == true)

        let window = makeHostedWindow(
            rootView: sheet.environment(\.appLanguage, .en),
            size: NSSize(width: 560, height: 640)
        )
        defer { window.close() }

        // Blank quote disables Save Changes and prevents onSave invocation
        let rootView = try #require(window.contentView)
        let textViews = descendants(of: rootView, matching: NSTextView.self)
        let quoteTextView = try #require(
            textViews.first(where: { $0.isEditable && $0.string == detail.highlight.quote }),
            "Expected editable Quote NSTextView in hosted QuickEditHighlightSheet"
        )
        quoteTextView.string = "   \n  "
        quoteTextView.didChangeText()
        renderWindow(window)

        let saveButtonProxy = try #require(hostedBottomRightActionProxy(in: window))
        clickViewCenter(saveButtonProxy, in: window)
        renderWindow(window)
        #expect(saveCallCount == 0)
    }

    // MARK: - Fixtures

    private func makeSampleDetailAndTags() -> (HighlightDetail, [CoreModel.Tag]) {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://example.com/tools",
            title: "Tools for Thought & Quiet Margins",
            url: "https://example.com/tools",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        let highlight = Highlight(
            id: UUID(),
            sourceID: source.id,
            quote: "Good tools disappear into the rhythm of thought.",
            note: "Silent by default, reviewable later.",
            createdAt: now,
            updatedAt: now
        )
        let workflowTag = CoreModel.Tag(id: UUID(), name: "workflow", normalizedName: "workflow")
        let typographyTag = CoreModel.Tag(id: UUID(), name: "typography", normalizedName: "typography")
        let zettelkastenTag = CoreModel.Tag(id: UUID(), name: "zettelkasten", normalizedName: "zettelkasten")

        let detail = HighlightDetail(
            highlight: highlight,
            source: source,
            tags: [workflowTag]
        )
        return (detail, [workflowTag, typographyTag, zettelkastenTag])
    }

    // MARK: - Hosting & Inspection Helpers

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.setContentSize(size)
        window.orderBack(nil)
        renderWindow(window)
        return window
    }

    private func renderWindow(_ window: NSWindow) {
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
    }

    private func descendants<T: NSView>(of view: NSView, matching type: T.Type) -> [T] {
        var result: [T] = []
        if let typed = view as? T {
            result.append(typed)
        }
        for subview in view.subviews {
            result.append(contentsOf: descendants(of: subview, matching: type))
        }
        return result
    }

    private func hostedBottomRightActionProxy(in window: NSWindow) -> NSView? {
        guard let rootView = window.contentView else { return nil }
        return descendants(of: rootView, matching: NSView.self)
            .filter { view in
                (String(describing: type(of: view)).contains("KeyViewProxy") || view is NSButton)
                    && view.bounds.width > 0
                    && view.bounds.height > 0
            }
            .max { lhs, rhs in
                let lhsFrame = lhs.convert(lhs.bounds, to: nil)
                let rhsFrame = rhs.convert(rhs.bounds, to: nil)
                if abs(lhsFrame.minY - rhsFrame.minY) > 10 {
                    return lhsFrame.minY > rhsFrame.minY
                }
                return lhsFrame.maxX < rhsFrame.maxX
            }
    }

    private func clickViewCenter(_ view: NSView, in window: NSWindow) {
        let centerInView = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let pointInWindow = view.convert(centerInView, to: nil)
        let timestamp = ProcessInfo.processInfo.systemUptime
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: pointInWindow,
            modifierFlags: [],
            timestamp: timestamp,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) {
            window.sendEvent(down)
        }
        if let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: pointInWindow,
            modifierFlags: [],
            timestamp: timestamp + 0.01,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) {
            window.sendEvent(up)
        }
    }

    private func collectSwiftUITextStrings<V: View>(
        for view: @autoclosure () -> V,
        language: ResolvedLanguage
    ) -> Set<String> {
        AppLocalization.withLanguage(language) {
            var result = Set<String>()
            walkSwiftUIValue(view(), depth: 0, into: &result)
            return result
        }
    }

    private func walkSwiftUIValue(_ value: Any, depth: Int, into result: inout Set<String>) {
        guard depth < 120 else { return }

        if value is Text {
            extractStringsInsideText(value, depth: 0, into: &result)
            return
        }

        if value is LibraryViewModel || value is Image || value is Color {
            return
        }

        if let forEach = value as? any BoardTestForEachInspectable {
            forEach.inspectBoardElements { elementView in
                walkSwiftUIValue(elementView, depth: depth + 1, into: &result)
            }
            return
        }

        if let view = value as? any View {
            if expandCompositeViewIfNeeded(view, depth: depth, into: &result) {
                return
            }
        }

        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            if child.label == "action"
                || child.label == "onSave"
                || child.label == "onRemove"
                || child.label == "onTap" {
                continue
            }
            walkSwiftUIValue(child.value, depth: depth + 1, into: &result)
        }
    }

    private func expandCompositeViewIfNeeded<V: View>(
        _ view: V,
        depth: Int,
        into result: inout Set<String>
    ) -> Bool {
        guard V.Body.self != Never.self else { return false }
        let typeName = String(reflecting: V.self)
        guard typeName.hasPrefix("JustHighlightsUI.") else { return false }
        walkSwiftUIValue(view.body, depth: depth + 1, into: &result)
        return true
    }

    private func extractStringsInsideText(_ value: Any, depth: Int, into result: inout Set<String>) {
        guard depth < 24 else { return }
        if let text = value as? String, !text.isEmpty {
            result.insert(text)
            return
        }
        for child in Mirror(reflecting: value).children {
            extractStringsInsideText(child.value, depth: depth + 1, into: &result)
        }
    }

    private func containsRemovableTagChip<V: View>(in view: V) -> Bool {
        var found = false
        findRemovableTagChip(view, depth: 0, found: &found)
        return found
    }

    private func findRemovableTagChip(_ value: Any, depth: Int, found: inout Bool) {
        guard depth < 120, !found else { return }
        if let chip = value as? SageTagChip {
            if chip.onRemove != nil {
                found = true
            }
            return
        }
        if value is LibraryViewModel || value is Image || value is Color || value is Text {
            return
        }
        if let forEach = value as? any BoardTestForEachInspectable {
            forEach.inspectBoardElements { elementView in
                findRemovableTagChip(elementView, depth: depth + 1, found: &found)
            }
            return
        }
        if let view = value as? any View {
            if expandForTagChipSearch(view, depth: depth, found: &found) {
                return
            }
        }
        for child in Mirror(reflecting: value).children {
            if child.label == "action" || child.label == "onSave" {
                continue
            }
            findRemovableTagChip(child.value, depth: depth + 1, found: &found)
        }
    }

    private func expandForTagChipSearch<V: View>(_ view: V, depth: Int, found: inout Bool) -> Bool {
        guard V.Body.self != Never.self else { return false }
        let typeName = String(reflecting: V.self)
        guard typeName.hasPrefix("JustHighlightsUI.") else { return false }
        findRemovableTagChip(view.body, depth: depth + 1, found: &found)
        return true
    }
}

@MainActor
private final class CardHeightBox {
    var heights: [UUID: CGFloat] = [:]
}

private struct CardHeightsPreferenceKey: PreferenceKey {
    static let defaultValue: [UUID: CGFloat] = [:]

    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private protocol BoardTestForEachInspectable {
    @MainActor func inspectBoardElements(into visitor: (Any) -> Void)
}

extension ForEach: BoardTestForEachInspectable {
    @MainActor func inspectBoardElements(into visitor: (Any) -> Void) {
        for element in data {
            visitor(content(element))
        }
    }
}
