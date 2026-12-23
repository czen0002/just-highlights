import AppKit
import AppLocalization
import CoreModel
import Foundation
import KeyboardShortcuts
import Storage
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("Sidebar Sage Archive Redesign & Source Sheets", .serialized)
@MainActor
struct SidebarRedesignTests {
    // MARK: - SidebarSourceClickResolver

    @Test("Plain click sets clicked source preserving orthogonal dimensions and re-clicking sole source clears only sources")
    func plainClickSelectsSingleSourceAndSetsAnchor() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let t = UUID()
        let ordered = [a, b, c]

        for prior in [
            HighlightFilter.all,
            .annotated,
            .unannotated,
            .tag(t),
            .source(a),
            .sources([a, c]),
            HighlightFilter(annotationScope: .annotated, sourceIDs: [a], tagIDs: [t]),
            HighlightFilter(annotationScope: .unannotated, sourceIDs: [a], tagIDs: [t])
        ] {
            let result = SidebarSourceClickResolver.nextFilter(
                current: prior,
                clickedSourceID: b,
                orderedSourceIDs: ordered,
                modifiers: [],
                anchorSourceID: a
            )
            #expect(result.filter == prior.settingSources([b]))
            #expect(result.anchorSourceID == b)
        }

        // Re-clicking the sole selected source clears sourceIDs while preserving annotationScope & tagIDs
        let clearPure = SidebarSourceClickResolver.nextFilter(
            current: .source(b),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [],
            anchorSourceID: b
        )
        #expect(clearPure.filter == .all)
        #expect(clearPure.anchorSourceID == nil)

        let clearCombined = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .unannotated, sourceIDs: [b], tagIDs: [t]),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [],
            anchorSourceID: b
        )
        #expect(clearCombined.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [], tagIDs: [t]))
        #expect(clearCombined.anchorSourceID == nil)

        let clearCombinedAnnotated = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .annotated, sourceIDs: [b], tagIDs: [t]),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [],
            anchorSourceID: b
        )
        #expect(clearCombinedAnnotated.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [], tagIDs: [t]))
        #expect(clearCombinedAnnotated.anchorSourceID == nil)
    }

    @Test("Command-click toggles sources in and out preserving orthogonal dimensions and updates anchor")
    func commandClickTogglesSourcesAndNormalizesSingleOrEmpty() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let t = UUID()
        let ordered = [a, b, c]

        // From non-source filters (.all, .annotated, .unannotated, .tag, combined) -> adds source while preserving other dimensions
        for prior in [
            HighlightFilter.all,
            .annotated,
            .unannotated,
            .tag(t),
            HighlightFilter(annotationScope: .annotated, tagIDs: [t]),
            HighlightFilter(annotationScope: .unannotated, tagIDs: [t])
        ] {
            let result = SidebarSourceClickResolver.nextFilter(
                current: prior,
                clickedSourceID: a,
                orderedSourceIDs: ordered,
                modifiers: [.command],
                anchorSourceID: nil
            )
            #expect(result.filter == prior.settingSources([a]))
            #expect(result.anchorSourceID == a)
        }

        // From combined filter with source a + Cmd-click b -> sources [a, b], preserves .unannotated & tag t
        let startCombined = HighlightFilter(annotationScope: .unannotated, sourceIDs: [a], tagIDs: [t])
        let addB = SidebarSourceClickResolver.nextFilter(
            current: startCombined,
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: a
        )
        #expect(addB.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, b], tagIDs: [t]))
        #expect(addB.anchorSourceID == b)

        // Add c -> [a, b, c]
        let addC = SidebarSourceClickResolver.nextFilter(
            current: addB.filter,
            clickedSourceID: c,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: addB.anchorSourceID
        )
        #expect(addC.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, b, c], tagIDs: [t]))
        #expect(addC.anchorSourceID == c)

        // Toggle off non-anchor (b) -> keeps anchor c
        let removeB = SidebarSourceClickResolver.nextFilter(
            current: addC.filter,
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: addC.anchorSourceID
        )
        #expect(removeB.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, c], tagIDs: [t]))
        #expect(removeB.anchorSourceID == c)

        // Toggle off anchor (c) when one source remains -> [a] and updates anchor to a
        let removeC = SidebarSourceClickResolver.nextFilter(
            current: removeB.filter,
            clickedSourceID: c,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: removeB.anchorSourceID
        )
        #expect(removeC.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a], tagIDs: [t]))
        #expect(removeC.anchorSourceID == a)

        // Toggle off sole remaining source (a) -> clears only sourceIDs, keeps .unannotated & tag t, clears anchor
        let removeLast = SidebarSourceClickResolver.nextFilter(
            current: removeC.filter,
            clickedSourceID: a,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: removeC.anchorSourceID
        )
        #expect(removeLast.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [], tagIDs: [t]))
        #expect(removeLast.anchorSourceID == nil)

        // Repeat Cmd-click add/remove under .annotated -> preserves .annotated & tagIDs
        let annotatedStart = HighlightFilter(annotationScope: .annotated, sourceIDs: [a], tagIDs: [t])
        let annotatedAddB = SidebarSourceClickResolver.nextFilter(
            current: annotatedStart,
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: a
        )
        #expect(annotatedAddB.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [a, b], tagIDs: [t]))
        #expect(annotatedAddB.anchorSourceID == b)

        let annotatedRemoveA = SidebarSourceClickResolver.nextFilter(
            current: annotatedAddB.filter,
            clickedSourceID: a,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: annotatedAddB.anchorSourceID
        )
        #expect(annotatedRemoveA.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [b], tagIDs: [t]))
        #expect(annotatedRemoveA.anchorSourceID == b)

        let annotatedRemoveLast = SidebarSourceClickResolver.nextFilter(
            current: annotatedRemoveA.filter,
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.command],
            anchorSourceID: annotatedRemoveA.anchorSourceID
        )
        #expect(annotatedRemoveLast.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [], tagIDs: [t]))
        #expect(annotatedRemoveLast.anchorSourceID == nil)
    }

    @Test("Shift-click selects contiguous forward or reverse range preserving orthogonal dimensions and falls back cleanly when anchor is missing")
    func shiftClickSelectsContiguousRangeAndHandlesEdgeCases() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let d = UUID()
        let missing = UUID()
        let t = UUID()
        let ordered = [a, b, c, d]

        // Forward range: a -> c preserving .unannotated & tag t
        let forward = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .unannotated, sourceIDs: [a], tagIDs: [t]),
            clickedSourceID: c,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: a
        )
        #expect(forward.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, b, c], tagIDs: [t]))
        #expect(forward.anchorSourceID == a)

        // Reverse range: d -> b
        let reverse = SidebarSourceClickResolver.nextFilter(
            current: .source(d),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: d
        )
        #expect(reverse.filter == .sources([b, c, d]))
        #expect(reverse.anchorSourceID == d)

        // Same anchor and clicked -> single source b preserving orthogonal tag
        let same = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(sourceIDs: [a, b, c], tagIDs: [t]),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: b
        )
        #expect(same.filter == HighlightFilter(sourceIDs: [b], tagIDs: [t]))
        #expect(same.anchorSourceID == b)

        // Nil anchor -> fallback to single selection preserving .unannotated & tag t
        let nilAnchor = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .unannotated, tagIDs: [t]),
            clickedSourceID: c,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: nil
        )
        #expect(nilAnchor.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [c], tagIDs: [t]))
        #expect(nilAnchor.anchorSourceID == c)

        // Stale anchor not in orderedSourceIDs -> fallback to single selection preserving .unannotated
        let staleAnchor = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .unannotated, sourceIDs: [missing]),
            clickedSourceID: b,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: missing
        )
        #expect(staleAnchor.filter == HighlightFilter(annotationScope: .unannotated, sourceIDs: [b]))
        #expect(staleAnchor.anchorSourceID == b)

        // Shift+Command additive range: existing selection {a, c} union range [c...d] -> {a, c, d} preserving tag t
        let additiveRange = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(sourceIDs: [a, c], tagIDs: [t]),
            clickedSourceID: d,
            orderedSourceIDs: ordered,
            modifiers: [.shift, .command],
            anchorSourceID: c
        )
        #expect(additiveRange.filter == HighlightFilter(sourceIDs: [a, c, d], tagIDs: [t]))
        #expect(additiveRange.anchorSourceID == c)

        // Shift-click range under .annotated preserves .annotated & tagIDs
        let annotatedForward = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .annotated, sourceIDs: [a], tagIDs: [t]),
            clickedSourceID: c,
            orderedSourceIDs: ordered,
            modifiers: [.shift],
            anchorSourceID: a
        )
        #expect(annotatedForward.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [a, b, c], tagIDs: [t]))
        #expect(annotatedForward.anchorSourceID == a)

        let annotatedAdditive = SidebarSourceClickResolver.nextFilter(
            current: HighlightFilter(annotationScope: .annotated, sourceIDs: [a, c], tagIDs: [t]),
            clickedSourceID: d,
            orderedSourceIDs: ordered,
            modifiers: [.shift, .command],
            anchorSourceID: c
        )
        #expect(annotatedAdditive.filter == HighlightFilter(annotationScope: .annotated, sourceIDs: [a, c, d], tagIDs: [t]))
        #expect(annotatedAdditive.anchorSourceID == c)
    }

    @Test("Direct annotated <-> unannotated toggling preserves sourceIDs and tagIDs")
    func directAnnotatedUnannotatedSwitchingPreservesOrthogonalDimensions() {
        let a = UUID()
        let b = UUID()
        let t1 = UUID()
        let t2 = UUID()

        let base = HighlightFilter(sourceIDs: [a, b], tagIDs: [t1, t2])
        let annotated = base.togglingAnnotated()
        #expect(annotated == HighlightFilter(annotationScope: .annotated, sourceIDs: [a, b], tagIDs: [t1, t2]))

        // Direct switch .annotated -> .unannotated preserves sourceIDs & tagIDs
        let switchedToUnannotated = annotated.togglingUnannotated()
        #expect(switchedToUnannotated == HighlightFilter(annotationScope: .unannotated, sourceIDs: [a, b], tagIDs: [t1, t2]))

        // Direct switch .unannotated -> .annotated preserves sourceIDs & tagIDs
        let switchedBackToAnnotated = switchedToUnannotated.togglingAnnotated()
        #expect(switchedBackToAnnotated == HighlightFilter(annotationScope: .annotated, sourceIDs: [a, b], tagIDs: [t1, t2]))

        // Re-toggling .annotated clears back to .all while preserving sourceIDs & tagIDs
        let clearedToAllScope = switchedBackToAnnotated.togglingAnnotated()
        #expect(clearedToAllScope == base)
    }

    @Test("syncedAnchorSourceID initializes anchor on fresh multi-source reopen and updates on stale or empty filters")
    func syncedAnchorSourceIDHandlesFreshMultiSourceReopenAndStaleAnchors() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let stale = UUID()
        let ordered = [a, b, c]

        // Fresh mount with nil anchor and multi-source filter (e.g. reopened after collapsed topbar selection)
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: nil,
                for: .sources([b, c]),
                orderedSourceIDs: ordered
            ) == b
        )

        // Preserves valid existing anchor inside multi-source selection
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: c,
                for: .sources([b, c]),
                orderedSourceIDs: ordered
            ) == c
        )

        // Replaces stale anchor no longer in multi-source selection
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: stale,
                for: .sources([b, c]),
                orderedSourceIDs: ordered
            ) == b
        )

        // Single source -> that source; non-source filter -> nil
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: nil,
                for: .source(c),
                orderedSourceIDs: ordered
            ) == c
        )
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: a,
                for: .all,
                orderedSourceIDs: ordered
            ) == nil
        )

        // Orthogonal filter with sources keeps valid anchor; orthogonal filter without sources returns nil
        let t = UUID()
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: c,
                for: HighlightFilter(annotationScope: .unannotated, sourceIDs: [b, c], tagIDs: [t]),
                orderedSourceIDs: ordered
            ) == c
        )
        #expect(
            SidebarSourceClickResolver.syncedAnchorSourceID(
                currentAnchor: a,
                for: HighlightFilter(annotationScope: .unannotated, tagIDs: [t]),
                orderedSourceIDs: ordered
            ) == nil
        )
    }

    @Test("Context menu target preserves multi-source selection when right-clicking a selected source")
    func contextMenuTargetPreservesMultiSelectAndRoutesSingleOtherwise() {
        let sA = makeSummary(title: "Alpha", count: 2)
        let sB = makeSummary(title: "Beta", count: 4)
        let sC = makeSummary(title: "Gamma", count: 1)
        let all = [sA, sB, sC]

        // Right-clicking A while {A, B} selected -> multi-source menu for [A, B]
        let multiTarget = SidebarSourceClickResolver.contextMenuTarget(
            forClickedSource: sA,
            activeFilter: .sources([sA.id, sB.id]),
            allSources: all
        )
        #expect(multiTarget == .multiple([sA, sB]))

        // Right-clicking unselected C while {A, B} selected -> single menu for C
        let unselectedTarget = SidebarSourceClickResolver.contextMenuTarget(
            forClickedSource: sC,
            activeFilter: .sources([sA.id, sB.id]),
            allSources: all
        )
        #expect(unselectedTarget == .single(sC))

        // Right-clicking single selected A -> single menu for A
        let singleTarget = SidebarSourceClickResolver.contextMenuTarget(
            forClickedSource: sA,
            activeFilter: .source(sA.id),
            allSources: all
        )
        #expect(singleTarget == .single(sA))

        // Right-clicking when .all active -> single menu for B
        let allFilterTarget = SidebarSourceClickResolver.contextMenuTarget(
            forClickedSource: sB,
            activeFilter: .all,
            allSources: all
        )
        #expect(allFilterTarget == .single(sB))

        // Orthogonal combined filter with multi-source selection still routes multi-source menu for selected sources
        let t = UUID()
        let combinedFilter = HighlightFilter(
            annotationScope: .unannotated,
            sourceIDs: [sA.id, sB.id],
            tagIDs: [t]
        )
        #expect(
            SidebarSourceClickResolver.contextMenuTarget(
                forClickedSource: sA,
                activeFilter: combinedFilter,
                allSources: all
            ) == .multiple([sA, sB])
        )
        #expect(
            SidebarSourceClickResolver.contextMenuTarget(
                forClickedSource: sC,
                activeFilter: combinedFilter,
                allSources: all
            ) == .single(sC)
        )
    }

    // MARK: - Dynamic Capture Shortcut Display

    @Test("Sidebar footer capture shortcut formats custom KeyboardShortcuts.Shortcut and falls back to ⌥⇧H when nil")
    func footerCaptureShortcutDisplayResolvesAndFallsBack() {
        #expect(SidebarView.resolvedCaptureShortcutDisplay(shortcut: nil) == "⌥⇧H")

        let custom = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .shift])
        #expect(SidebarView.resolvedCaptureShortcutDisplay(shortcut: custom) == custom.description)
        #expect(!SidebarView.resolvedCaptureShortcutDisplay(shortcut: custom).isEmpty)
    }

    // MARK: - Hosted SidebarView Rendering & Localization

    @Test("SidebarView renders brand identity, localized sections, footer shortcut, and empty-filter feedback across en, zh-Hans, and zh-Hant")
    func sidebarViewRendersLocalizedSectionsBrandAndEmptyFilterState() throws {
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
            title: "Elements of Typographic Style",
            url: nil,
            filePath: "/books/elements.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:/books/elements.pdf"
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Quote A", source: sourceA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: ["workflow"]
        )
        _ = try repo.saveCaptured(
            CapturedPayload(quote: "Quote B", source: sourceB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "Annotated note",
            tagNames: ["typography"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()

        let expectedShortcut = SidebarView.resolvedCaptureShortcutDisplay()

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            vm.sidebarSearchQuery = ""

            let sidebar = SidebarView(vm: vm)
            let window = makeHostedWindow(
                rootView: sidebar
                    .frame(width: MainWindowLayout.sidebarWidth, height: 720)
                    .environment(\.appLanguage, lang),
                size: NSSize(width: MainWindowLayout.sidebarWidth, height: 720)
            )
            defer { window.close() }

            let renderedStrings = collectSwiftUITextStrings(for: sidebar, language: lang)
                .union(collectSwiftUITextStrings(for: sidebar.scrollBodyContent, language: lang))

            #expect(renderedStrings.contains("JustHighlights"))
            #expect(!renderedStrings.contains("just-highlights"))
            #expect(renderedStrings.contains(L10n.Sidebar.librarySection(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.sourcesSection(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.tagsSection(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.allHighlights(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.annotated(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.unannotated(language: lang)))
            #expect(renderedStrings.contains(L10n.Sidebar.footerCaptureShortcut(expectedShortcut, language: lang)))
            #expect(renderedStrings.contains("⌘,"))
            #expect(renderedStrings.contains("Tools for Thought & Quiet Margins"))
            #expect(renderedStrings.contains("#workflow"))

            // Non-matching filter query shows muted empty-filter feedback instead of a blank void
            vm.sidebarSearchQuery = "zzz-no-matching-item"
            renderWindow(window)
            let filteredStrings = collectSwiftUITextStrings(for: sidebar.scrollBodyContent, language: lang)
            #expect(filteredStrings.contains(L10n.Sidebar.emptySources(language: lang)))
            #expect(filteredStrings.contains(L10n.Sidebar.emptyTags(language: lang)))
        }
    }

    // MARK: - Source Management Sheets

    @Test("RenameSourceSheet renders localized heading, singular/plural highlight subtitle, and buttons across all languages")
    func renameSourceSheetRendersLocalizedSubtitleAcrossLanguages() {
        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            for count in [1, 3] {
                let sheet = RenameSourceSheet(
                    originalTitle: "Tools for Thought",
                    highlightCount: count,
                    titleDraft: .constant("Tools for Thought"),
                    onCancel: {},
                    onConfirm: {}
                )

                let window = makeHostedWindow(
                    rootView: sheet.environment(\.appLanguage, lang),
                    size: NSSize(width: 420, height: 260)
                )
                defer { window.close() }

                let strings = collectSwiftUITextStrings(for: sheet, language: lang)
                #expect(strings.contains(L10n.Sidebar.renameSheetTitle(language: lang)))
                #expect(strings.contains(L10n.Sidebar.renameSubtitle(count, language: lang)))
                #expect(strings.contains(L10n.App.cancel(language: lang)))
                #expect(strings.contains(L10n.App.save(language: lang)))
            }
        }
    }

    @Test("MergeSourceSheet and MergeMultipleSourcesSheet render localized headers, subtitles, and candidate rows across all languages")
    func mergeSourceSheetsRenderLocalizedContentAcrossLanguages() {
        let sourceA = makeSummary(title: "Tools for Thought & Quiet Margins", count: 8)
        let sourceB = makeSummary(title: "The Elements of Typographic Style", count: 4)
        let sourceC = makeSummary(title: "How to Take Smart Notes", count: 1)

        for lang in [ResolvedLanguage.en, .zhHans, .zhHant] {
            // Single source merge sheet
            let singleSheet = MergeSourceSheet(
                source: sourceA,
                candidates: [sourceB, sourceC],
                selectedTargetID: .constant(sourceB.id),
                onCancel: {},
                onConfirm: { _ in }
            )
            let singleWindow = makeHostedWindow(
                rootView: singleSheet.environment(\.appLanguage, lang),
                size: NSSize(width: 480, height: 380)
            )
            defer { singleWindow.close() }

            let singleStrings = collectSwiftUITextStrings(for: singleSheet, language: lang)
            #expect(singleStrings.contains(L10n.Sidebar.mergeSingleSheetTitle(language: lang)))
            #expect(
                singleStrings.contains(
                    L10n.Sidebar.mergeSingleSubtitle(
                        sourceTitle: sourceA.source.title,
                        highlightCount: sourceA.highlightCount,
                        language: lang
                    )
                )
            )
            #expect(singleStrings.contains(sourceB.source.title))
            #expect(singleStrings.contains(L10n.Sidebar.candidateHighlightCount(sourceB.highlightCount, language: lang)))
            #expect(singleStrings.contains(L10n.App.cancel(language: lang)))
            #expect(singleStrings.contains(L10n.App.merge(language: lang)))

            // Multiple sources merge sheet (selected target)
            let multiSelectedSheet = MergeMultipleSourcesSheet(
                sources: [sourceA, sourceB, sourceC],
                selectedTargetID: .constant(sourceA.id),
                onCancel: {},
                onConfirm: { _ in }
            )
            let multiWindow = makeHostedWindow(
                rootView: multiSelectedSheet.environment(\.appLanguage, lang),
                size: NSSize(width: 480, height: 380)
            )
            defer { multiWindow.close() }

            let multiSelectedStrings = collectSwiftUITextStrings(for: multiSelectedSheet, language: lang)
            #expect(multiSelectedStrings.contains(L10n.Sidebar.mergeMultipleSheetTitle(language: lang)))
            #expect(
                multiSelectedStrings.contains(
                    L10n.Sidebar.mergeMultipleSubtitleSelected(
                        movingSourceCount: 2,
                        movingHighlightCount: 5,
                        language: lang
                    )
                )
            )
            #expect(multiSelectedStrings.contains(sourceA.source.title))
            #expect(multiSelectedStrings.contains(sourceC.source.title))

            // Multiple sources merge sheet (no target selected)
            let multiUnselectedSheet = MergeMultipleSourcesSheet(
                sources: [sourceA, sourceB],
                selectedTargetID: .constant(nil),
                onCancel: {},
                onConfirm: { _ in }
            )
            let multiUnselectedWindow = makeHostedWindow(
                rootView: multiUnselectedSheet.environment(\.appLanguage, lang),
                size: NSSize(width: 480, height: 380)
            )
            defer { multiUnselectedWindow.close() }

            let multiUnselectedStrings = collectSwiftUITextStrings(for: multiUnselectedSheet, language: lang)
            #expect(
                multiUnselectedStrings.contains(
                    L10n.Sidebar.mergeMultipleSubtitleUnselected(language: lang)
                )
            )
        }
    }

    @Test("MergeSourceSheet guards against stale or nil target IDs outside candidates")
    func mergeSourceSheetGuardsStaleTargetIDs() {
        let sourceA = makeSummary(title: "Alpha", count: 3)
        let sourceB = makeSummary(title: "Beta", count: 2)
        let staleID = UUID()

        let validSheet = MergeSourceSheet(
            source: sourceA,
            candidates: [sourceB],
            selectedTargetID: .constant(sourceB.id),
            onCancel: {},
            onConfirm: { _ in }
        )
        #expect(validSheet.validSelectedTargetID == sourceB.id)

        let staleSheet = MergeSourceSheet(
            source: sourceA,
            candidates: [sourceB],
            selectedTargetID: .constant(staleID),
            onCancel: {},
            onConfirm: { _ in }
        )
        #expect(staleSheet.validSelectedTargetID == nil)

        let nilSheet = MergeSourceSheet(
            source: sourceA,
            candidates: [sourceB],
            selectedTargetID: .constant(nil),
            onCancel: {},
            onConfirm: { _ in }
        )
        #expect(nilSheet.validSelectedTargetID == nil)
    }

    // MARK: - Helpers

    private func makeSummary(title: String, count: Int) -> SourceSummary {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://example.com/\(UUID().uuidString)",
            title: title,
            url: "https://example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: now,
            updatedAt: now
        )
        return SourceSummary(source: source, highlightCount: count)
    }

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

        if let forEach = value as? any ForEachInspectable {
            forEach.inspectElements { elementView in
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
                || child.label == "onSelect"
                || child.label == "onTap"
                || child.label == "onRemove"
                || child.label == "onDismiss"
                || child.label == "onCancel"
                || child.label == "onConfirm" {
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
}

private protocol ForEachInspectable {
    @MainActor func inspectElements(into visitor: (Any) -> Void)
}

extension ForEach: ForEachInspectable {
    @MainActor func inspectElements(into visitor: (Any) -> Void) {
        for element in data {
            visitor(content(element))
        }
    }
}
