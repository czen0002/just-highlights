import AppKit
import AppLocalization
import Foundation
import SwiftUI
import Testing
@testable import CaptureCoordinator
@testable import CaptureEngine
@testable import CoreModel
@testable import JustHighlightsUI
@testable import Storage

@Suite("List SplitView & Inspector Adaptive Layout", .serialized)
@MainActor
struct ListSplitViewAndInspectorLayoutTests {
    @Test("Large screen (2560pt) HSplitView defaults balanced (~50/50), supports bidirectional drag past 560pt, and preserves balance on sidebar toggle")
    func largeScreenSplitViewDefaultsBalancedAndSupportsBidirectionalDrag() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let largeSize = NSSize(width: 2560, height: 780)

        // 1. Expanded sidebar at 2560 × 780: initial split is balanced (~50/50) and strictly > 560pt (> 1000pt)
        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        session.vm.isSidebarCollapsed = false

        let window = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: largeSize
        )
        defer { window.close() }

        let splitView = try #require(
            locateMasterDetailSplitView(in: window),
            "Expected Master-Detail HSplitView at 2560 × 780"
        )
        #expect(splitView.arrangedSubviews.count == 2)

        let initialListWidth = splitView.arrangedSubviews[0].bounds.width
        let initialInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            abs(initialListWidth - initialInspectorWidth) <= 4,
            "Expected ~50/50 default split at 2560pt expanded, got list=\(initialListWidth)pt inspector=\(initialInspectorWidth)pt"
        )
        #expect(
            initialListWidth > 560 && initialListWidth > 1000,
            "Expected initial list pane > 1000pt (unlocked from 560pt cap), got \(initialListWidth)pt"
        )

        // 2. Drag divider right to 1600pt -> list pane widens >= 1580pt while inspector >= inspectorMinWidth
        splitView.setPosition(1600, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let widenedListWidth = splitView.arrangedSubviews[0].bounds.width
        let narrowedInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            widenedListWidth >= 1580,
            "Expected list pane >= 1580pt after dragging divider to 1600pt, got \(widenedListWidth)pt"
        )
        #expect(
            narrowedInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt, got \(narrowedInspectorWidth)pt"
        )

        // 3. Drag divider right past max -> inspector clamps cleanly to >= inspectorMinWidth (420pt)
        splitView.setPosition(splitView.bounds.width - 100, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let maxDragInspectorWidth = splitView.arrangedSubviews[1].bounds.width
        #expect(
            maxDragInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector clamped >= \(MainWindowLayout.inspectorMinWidth)pt on over-drag right, got \(maxDragInspectorWidth)pt"
        )

        // 4. Drag divider left past min -> list pane clamps cleanly to [320, 330]
        splitView.setPosition(200, ofDividerAt: 0)
        splitView.layoutSubtreeIfNeeded()
        relayout(window)

        let minDragListWidth = splitView.arrangedSubviews[0].bounds.width
        #expect(
            minDragListWidth >= MainWindowLayout.highlightListMinWidth && minDragListWidth <= 330,
            "Expected list pane clamped in [\(MainWindowLayout.highlightListMinWidth), 330]pt on over-drag left, got \(minDragListWidth)pt"
        )

        // 5. Fresh 2560 × 780 window: toggling sidebar collapsed widens split symmetrically (~50/50, both > 1200pt)
        // and dragging right to 1750pt widens list >= 1730pt while keeping inspector >= 420pt
        let freshSession = MainWindowSession(appState: appState)
        freshSession.vm.reload()
        freshSession.vm.isSidebarCollapsed = false

        let freshWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: freshSession.vm,
                revisionBridge: freshSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: largeSize
        )
        defer { freshWindow.close() }

        let freshExpandedSplit = try #require(locateMasterDetailSplitView(in: freshWindow))
        let freshExpandedListWidth = freshExpandedSplit.arrangedSubviews[0].bounds.width
        let freshExpandedInspectorWidth = freshExpandedSplit.arrangedSubviews[1].bounds.width
        let freshExpandedSplitWidth = freshExpandedSplit.bounds.width
        #expect(abs(freshExpandedListWidth - freshExpandedInspectorWidth) <= 4)

        freshSession.vm.toggleSidebar()
        #expect(freshSession.vm.isSidebarCollapsed == true)
        relayout(freshWindow)

        let freshCollapsedSplit = try #require(locateMasterDetailSplitView(in: freshWindow))
        #expect(freshCollapsedSplit.bounds.width > freshExpandedSplitWidth + 200)
        let collapsedListWidth = freshCollapsedSplit.arrangedSubviews[0].bounds.width
        let collapsedInspectorWidth = freshCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(collapsedListWidth - collapsedInspectorWidth) <= 4,
            "Expected ~50/50 split after collapsing sidebar at 2560pt, got list=\(collapsedListWidth)pt inspector=\(collapsedInspectorWidth)pt"
        )
        #expect(
            collapsedListWidth > 1200 && collapsedInspectorWidth > 1200,
            "Expected both panes > 1200pt when sidebar collapsed at 2560pt, got list=\(collapsedListWidth)pt inspector=\(collapsedInspectorWidth)pt"
        )

        freshCollapsedSplit.setPosition(1750, ofDividerAt: 0)
        freshCollapsedSplit.layoutSubtreeIfNeeded()
        relayout(freshWindow)

        let collapsedDraggedListWidth = freshCollapsedSplit.arrangedSubviews[0].bounds.width
        let collapsedDraggedInspectorWidth = freshCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            collapsedDraggedListWidth >= 1730,
            "Expected list pane >= 1730pt after dragging divider to 1750pt when collapsed, got \(collapsedDraggedListWidth)pt"
        )
        #expect(
            collapsedDraggedInspectorWidth >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt after collapsed drag, got \(collapsedDraggedInspectorWidth)pt"
        )
    }

    @Test("MacBook (1440pt) and minimum (1000pt) widths support bidirectional drag, balanced sidebar toggle, and inspectorMinWidth protection")
    func macBookAndMinimumWidthSplitViewSupportBidirectionalDragAndSidebarToggle() throws {
        let (appState, _, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        // MARK: 1440 × 780 (MacBook width)
        let macBookSize = NSSize(width: 1440, height: 780)
        let macBookSession = MainWindowSession(appState: appState)
        macBookSession.vm.reload()
        macBookSession.vm.isSidebarCollapsed = false

        let macBookWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: macBookSession.vm,
                revisionBridge: macBookSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: macBookSize
        )
        defer { macBookWindow.close() }

        let macBookSplit = try #require(
            locateMasterDetailSplitView(in: macBookWindow),
            "Expected Master-Detail HSplitView at 1440 × 780"
        )
        #expect(macBookSplit.arrangedSubviews.count == 2)

        let macBookInitList = macBookSplit.arrangedSubviews[0].bounds.width
        let macBookInitInspector = macBookSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookInitList - macBookInitInspector) <= 4,
            "Expected ~50/50 split at 1440pt expanded, got list=\(macBookInitList)pt inspector=\(macBookInitInspector)pt"
        )
        #expect(
            macBookInitList > 560 && macBookInitInspector > 560,
            "Expected both panes > 560pt at 1440pt expanded, got list=\(macBookInitList)pt inspector=\(macBookInitInspector)pt"
        )

        // Drag right to 720 -> list >= 700, inspector >= 420
        macBookSplit.setPosition(720, ofDividerAt: 0)
        macBookSplit.layoutSubtreeIfNeeded()
        relayout(macBookWindow)

        let macBookDragRightList = macBookSplit.arrangedSubviews[0].bounds.width
        let macBookDragRightInspector = macBookSplit.arrangedSubviews[1].bounds.width
        #expect(
            macBookDragRightList >= 700,
            "Expected list pane >= 700pt after dragging to 720pt at 1440pt, got \(macBookDragRightList)pt"
        )
        #expect(
            macBookDragRightInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt at 1440pt drag right, got \(macBookDragRightInspector)pt"
        )

        // Drag left to 360 -> list <= 380 and >= 320
        macBookSplit.setPosition(360, ofDividerAt: 0)
        macBookSplit.layoutSubtreeIfNeeded()
        relayout(macBookWindow)

        let macBookDragLeftList = macBookSplit.arrangedSubviews[0].bounds.width
        #expect(
            macBookDragLeftList >= MainWindowLayout.highlightListMinWidth && macBookDragLeftList <= 380,
            "Expected list pane in [\(MainWindowLayout.highlightListMinWidth), 380]pt after dragging to 360pt, got \(macBookDragLeftList)pt"
        )

        // Fresh 1440 × 780 window for clean sidebar toggle balance verification
        let freshMacBookSession = MainWindowSession(appState: appState)
        freshMacBookSession.vm.reload()
        freshMacBookSession.vm.isSidebarCollapsed = false

        let freshMacBookWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: freshMacBookSession.vm,
                revisionBridge: freshMacBookSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: macBookSize
        )
        defer { freshMacBookWindow.close() }

        freshMacBookSession.vm.toggleSidebar()
        #expect(freshMacBookSession.vm.isSidebarCollapsed == true)
        relayout(freshMacBookWindow)

        let macBookCollapsedSplit = try #require(locateMasterDetailSplitView(in: freshMacBookWindow))
        let macBookCollapsedList = macBookCollapsedSplit.arrangedSubviews[0].bounds.width
        let macBookCollapsedInspector = macBookCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookCollapsedList - macBookCollapsedInspector) <= 4,
            "Expected ~50/50 split when collapsed at 1440pt, got list=\(macBookCollapsedList)pt inspector=\(macBookCollapsedInspector)pt"
        )
        #expect(
            macBookCollapsedList > 700 && macBookCollapsedInspector > 700,
            "Expected both panes > 700pt when collapsed at 1440pt, got list=\(macBookCollapsedList)pt inspector=\(macBookCollapsedInspector)pt"
        )

        freshMacBookSession.vm.toggleSidebar()
        #expect(freshMacBookSession.vm.isSidebarCollapsed == false)
        relayout(freshMacBookWindow)

        let macBookReexpandedSplit = try #require(locateMasterDetailSplitView(in: freshMacBookWindow))
        let macBookReexpandedList = macBookReexpandedSplit.arrangedSubviews[0].bounds.width
        let macBookReexpandedInspector = macBookReexpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(macBookReexpandedList - macBookReexpandedInspector) <= 4,
            "Expected ~50/50 split when re-expanded at 1440pt, got list=\(macBookReexpandedList)pt inspector=\(macBookReexpandedInspector)pt"
        )
        #expect(
            macBookReexpandedList > 560 && macBookReexpandedInspector > 560,
            "Expected both panes > 560pt when re-expanded at 1440pt, got list=\(macBookReexpandedList)pt inspector=\(macBookReexpandedInspector)pt"
        )

        // MARK: 1000 × 600 (Minimum window width)
        let minSize = NSSize(
            width: MainWindowView.minimumWindowWidth,
            height: MainWindowView.minimumWindowHeight
        )
        let minSession = MainWindowSession(appState: appState)
        minSession.vm.reload()
        minSession.vm.isSidebarCollapsed = false

        let minWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: minSession.vm,
                revisionBridge: minSession.revisionBridge
            )
            .environment(\.appLanguage, .en),
            size: minSize
        )
        defer { minWindow.close() }
        minWindow.setContentSize(minSize)
        relayout(minWindow)

        let minExpandedSplit = try #require(
            locateMasterDetailSplitView(in: minWindow),
            "Expected Master-Detail HSplitView at 1000 × 600"
        )
        let minExpandedList = minExpandedSplit.arrangedSubviews[0].bounds.width
        let minExpandedInspector = minExpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            minExpandedList >= MainWindowLayout.highlightListMinWidth,
            "Expected list >= \(MainWindowLayout.highlightListMinWidth)pt at 1000pt expanded, got \(minExpandedList)pt"
        )
        #expect(
            minExpandedInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt at 1000pt expanded, got \(minExpandedInspector)pt"
        )

        // Collapse sidebar at 1000pt -> balances panes at ~500 / ~500
        minSession.vm.toggleSidebar()
        #expect(minSession.vm.isSidebarCollapsed == true)
        relayout(minWindow)

        let minCollapsedSplit = try #require(locateMasterDetailSplitView(in: minWindow))
        let minCollapsedList = minCollapsedSplit.arrangedSubviews[0].bounds.width
        let minCollapsedInspector = minCollapsedSplit.arrangedSubviews[1].bounds.width
        #expect(
            abs(minCollapsedList - minCollapsedInspector) <= 4,
            "Expected ~500/~500 balanced split when collapsed at 1000pt, got list=\(minCollapsedList)pt inspector=\(minCollapsedInspector)pt"
        )

        // Expand sidebar back at 1000pt -> does not snap window wider, protects list >= 320 & inspector >= 420
        minSession.vm.toggleSidebar()
        #expect(minSession.vm.isSidebarCollapsed == false)
        relayout(minWindow)

        #expect(
            minWindow.contentLayoutRect.width <= MainWindowView.minimumWindowWidth + 1,
            "Expanding sidebar at 1000pt snapped window wider to \(minWindow.contentLayoutRect.width)pt"
        )
        let minReexpandedSplit = try #require(locateMasterDetailSplitView(in: minWindow))
        let minReexpandedList = minReexpandedSplit.arrangedSubviews[0].bounds.width
        let minReexpandedInspector = minReexpandedSplit.arrangedSubviews[1].bounds.width
        #expect(
            minReexpandedList >= MainWindowLayout.highlightListMinWidth,
            "Expected list >= \(MainWindowLayout.highlightListMinWidth)pt after re-expanding at 1000pt, got \(minReexpandedList)pt"
        )
        #expect(
            minReexpandedInspector >= MainWindowLayout.inspectorMinWidth,
            "Expected inspector >= \(MainWindowLayout.inspectorMinWidth)pt after re-expanding at 1000pt, got \(minReexpandedInspector)pt"
        )
    }

    // MARK: - Task 2: Inspector Full-Width & 5:3:2 Adaptive Vertical Layout

    @Test("resolvedVerticalSectionLayout enforces strict 5:3:2 ratio, 400pt floor, non-finite clamping, and source-card threshold shifts")
    func resolvedVerticalSectionLayoutComputesStrict532AndWholePageScrollThreshold() {
        #expect(InspectorVerticalLayoutMetrics.baseSectionsTotalHeight == 400)
        #expect(InspectorVerticalLayoutMetrics.quoteWeight == 5)
        #expect(InspectorVerticalLayoutMetrics.noteWeight == 3)
        #expect(InspectorVerticalLayoutMetrics.tagsWeight == 2)
        #expect(InspectorVerticalLayoutMetrics.totalWeight == 10)
        #expect(InspectorVerticalLayoutMetrics.verticalPadding == SageSpacing.section)
        #expect(InspectorVerticalLayoutMetrics.sectionSpacing == SageSpacing.section)
        #expect(InspectorVerticalLayoutMetrics.scrollVerticalChrome == 160)

        let expectedBaseCompact = InspectorVerticalSectionLayout(
            totalSectionsHeight: 400,
            quoteHeight: 200,
            noteHeight: 120,
            tagsHeight: 80,
            isCompactWholePageScroll: true
        )

        // 1. Non-finite, zero, and negative viewport heights clamp cleanly to 400 / 200 / 120 / 80 (compact)
        let invalidInputs: [CGFloat] = [.nan, .infinity, -.infinity, -100, 0]
        for badViewport in invalidInputs {
            let layout = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: badViewport,
                sourceCardHeight: 108
            )
            #expect(layout == expectedBaseCompact)
            #expect(layout.quoteHeight + layout.noteHeight + layout.tagsHeight == layout.totalSectionsHeight)
        }

        // 2. Non-finite, zero, and negative sourceCardHeight sanitize to 0
        for badSourceHeight in invalidInputs {
            let compactLayout = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: 486,
                sourceCardHeight: badSourceHeight
            )
            #expect(compactLayout == expectedBaseCompact)
            #expect(compactLayout.quoteHeight + compactLayout.noteHeight + compactLayout.tagsHeight == compactLayout.totalSectionsHeight)

            let expandedLayout = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: 786,
                sourceCardHeight: badSourceHeight
            )
            #expect(expandedLayout.isCompactWholePageScroll == false)
            #expect(expandedLayout.totalSectionsHeight == 626)
            #expect(abs(expandedLayout.quoteHeight - 313) <= 0.001)
            #expect(abs(expandedLayout.noteHeight - 187.8) <= 0.001)
            #expect(abs(expandedLayout.tagsHeight - 125.2) <= 0.001)
            #expect(expandedLayout.quoteHeight + expandedLayout.noteHeight + expandedLayout.tagsHeight == expandedLayout.totalSectionsHeight)
        }

        // 3. Compact viewport (486pt with 108pt source card) -> compact whole-page scroll at 400pt floor
        let compactWeb = HighlightInspectorView.resolvedVerticalSectionLayout(
            availableViewportHeight: 486,
            sourceCardHeight: 108
        )
        #expect(compactWeb == expectedBaseCompact)

        // 4. Exact threshold (668pt with 108pt source card) -> 400 / 200 / 120 / 80 and NOT compact
        let exactThreshold = HighlightInspectorView.resolvedVerticalSectionLayout(
            availableViewportHeight: 668,
            sourceCardHeight: 108
        )
        #expect(
            exactThreshold == InspectorVerticalSectionLayout(
                totalSectionsHeight: 400,
                quoteHeight: 200,
                noteHeight: 120,
                tagsHeight: 80,
                isCompactWholePageScroll: false
            )
        )

        // 5. Expanded viewports (786pt & 1286pt with 108pt source card) -> strict 5:3:2
        let macBookExpanded = HighlightInspectorView.resolvedVerticalSectionLayout(
            availableViewportHeight: 786,
            sourceCardHeight: 108
        )
        #expect(macBookExpanded.isCompactWholePageScroll == false)
        #expect(macBookExpanded.totalSectionsHeight == 518)
        #expect(abs(macBookExpanded.quoteHeight - 259.0) <= 0.001)
        #expect(abs(macBookExpanded.noteHeight - 155.4) <= 0.001)
        #expect(abs(macBookExpanded.tagsHeight - 103.6) <= 0.001)
        #expect(macBookExpanded.quoteHeight + macBookExpanded.noteHeight + macBookExpanded.tagsHeight == macBookExpanded.totalSectionsHeight)

        let largeExpanded = HighlightInspectorView.resolvedVerticalSectionLayout(
            availableViewportHeight: 1286,
            sourceCardHeight: 108
        )
        #expect(largeExpanded.isCompactWholePageScroll == false)
        #expect(largeExpanded.totalSectionsHeight == 1018)
        #expect(abs(largeExpanded.quoteHeight - 509.0) <= 0.001)
        #expect(abs(largeExpanded.noteHeight - 305.4) <= 0.001)
        #expect(abs(largeExpanded.tagsHeight - 203.6) <= 0.001)
        #expect(largeExpanded.quoteHeight + largeExpanded.noteHeight + largeExpanded.tagsHeight == largeExpanded.totalSectionsHeight)

        // 6. Source-card height variants (App 58pt, Web/PDF 108pt, Missing-PDF 175pt) shift exact threshold
        let sourceVariants: [(sourceHeight: CGFloat, expectedBoundary: CGFloat)] = [
            (58, 618),
            (108, 668),
            (175, 735),
        ]
        for variant in sourceVariants {
            let below = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: variant.expectedBoundary - 1,
                sourceCardHeight: variant.sourceHeight
            )
            #expect(below.isCompactWholePageScroll == true)
            #expect(below.totalSectionsHeight == 400)

            let atBoundary = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: variant.expectedBoundary,
                sourceCardHeight: variant.sourceHeight
            )
            #expect(atBoundary.isCompactWholePageScroll == false)
            #expect(atBoundary.totalSectionsHeight == 400)

            let above = HighlightInspectorView.resolvedVerticalSectionLayout(
                availableViewportHeight: variant.expectedBoundary + 100,
                sourceCardHeight: variant.sourceHeight
            )
            #expect(above.isCompactWholePageScroll == false)
            #expect(above.totalSectionsHeight == 500)
            #expect(above.quoteHeight == 250)
            #expect(above.noteHeight == 150)
            #expect(above.tagsHeight == 100)
        }
    }

    @Test("Wide & tall inspector viewport fills full width, allocates strict 5:3:2 heights, and aligns source card to bottom")
    func inspectorWideAndTallViewportFillsWidthAllocates532AndAlignsSourceCardToBottom() throws {
        let (appState, detail, cleanup) = try makeAppStateAndDetail()
        defer { cleanup() }

        let vm = LibraryViewModel(repository: appState.repository)
        vm.reload()
        vm.selectedHighlightIDs = [detail.id]

        let regionBox = InspectorRegionFrameBox()
        let windowSize = NSSize(width: 1100, height: 1100)
        let window = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm)
                .environment(\.appLanguage, .en)
                .onPreferenceChange(InspectorLayoutRegionFramesKey.self) { frames in
                    regionBox.frames = frames
                },
            size: windowSize,
            styleMask: [.borderless]
        )
        defer { window.close() }
        relayout(window)
        relayout(window)

        let quoteFrame = try #require(regionBox.frames[.quoteSection], "Expected .quoteSection frame")
        let noteFrame = try #require(regionBox.frames[.noteSection], "Expected .noteSection frame")
        let tagsFrame = try #require(regionBox.frames[.tagsSection], "Expected .tagsSection frame")
        let sourceFrame = try #require(regionBox.frames[.sourceMetadataCard], "Expected .sourceMetadataCard frame")

        // 1. All 4 regions span full width (1100 - 32 * 2 = 1036pt, strictly > 900pt) with aligned horizontal edges
        let expectedWidth = windowSize.width - SageSpacing.section * 2
        for (name, frame) in [
            ("quote", quoteFrame),
            ("note", noteFrame),
            ("tags", tagsFrame),
            ("source", sourceFrame),
        ] {
            #expect(
                abs(frame.width - expectedWidth) <= 3,
                "Expected \(name) width ≈ \(expectedWidth)pt, got \(frame.width)pt"
            )
            #expect(
                frame.width > 900,
                "Expected \(name) width > 900pt (unlocked from 640pt cap), got \(frame.width)pt"
            )
            #expect(
                abs(frame.minX - quoteFrame.minX) <= 2,
                "Expected \(name) minX (\(frame.minX)pt) aligned with quote minX (\(quoteFrame.minX)pt)"
            )
            #expect(
                abs(frame.maxX - quoteFrame.maxX) <= 2,
                "Expected \(name) maxX (\(frame.maxX)pt) aligned with quote maxX (\(quoteFrame.maxX)pt)"
            )
        }

        // 2. Quote / Note / Tags expand above base floor and strictly satisfy 5:3:2
        #expect(quoteFrame.height > 250, "Expected quote height > 250pt, got \(quoteFrame.height)pt")
        #expect(noteFrame.height > 150, "Expected note height > 150pt, got \(noteFrame.height)pt")
        #expect(tagsFrame.height > 100, "Expected tags height > 100pt, got \(tagsFrame.height)pt")

        let totalSectionsHeight = quoteFrame.height + noteFrame.height + tagsFrame.height
        #expect(
            abs(quoteFrame.height / totalSectionsHeight - 0.5) <= 0.01,
            "Expected quote ratio ≈ 0.5, got \(quoteFrame.height / totalSectionsHeight)"
        )
        #expect(
            abs(noteFrame.height / totalSectionsHeight - 0.3) <= 0.01,
            "Expected note ratio ≈ 0.3, got \(noteFrame.height / totalSectionsHeight)"
        )
        #expect(
            abs(tagsFrame.height / totalSectionsHeight - 0.2) <= 0.01,
            "Expected tags ratio ≈ 0.2, got \(tagsFrame.height / totalSectionsHeight)"
        )

        // 3. Source metadata card sits cleanly at the bottom (32pt above bottom edge)
        let bottomInset = windowSize.height - sourceFrame.maxY
        #expect(
            abs(bottomInset - SageSpacing.section) <= 3,
            "Expected sourceMetadataCard bottom inset ≈ \(SageSpacing.section)pt, got \(bottomInset)pt (sourceFrame=\(sourceFrame))"
        )
    }

    @Test("Compact viewport degrades to whole-page scroll while holding 400pt base 5:3:2 and bounding overflow tags")
    func inspectorCompactViewportDegradesToWholePageScrollWhileHolding400ptBase532AndBoundingOverflowTags() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "Dense Tag Taxonomy Reference",
            url: "https://example.com/tag-taxonomy",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/tag-taxonomy"
        )
        let assignedTags = (1...12).map { String(format: "assigned-tag-%02d", $0) }
        let suggestionTags = (1...8).map { String(format: "suggested-topic-%02d", $0) }

        let primary = try repo.saveCaptured(
            CapturedPayload(
                quote: "Compact viewports preserve readable section floors and scroll seamlessly as one page.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Compact scroll and overflow tag containment test",
            tagNames: assignedTags
        )
        _ = try repo.saveCaptured(
            CapturedPayload(
                quote: "Secondary highlight seeding suggestion tags.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "",
            tagNames: suggestionTags
        )

        // Part A: Standalone HighlightInspectorView at compact 700 × 520
        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [primary.id]

        let standaloneRegionBox = InspectorRegionFrameBox()
        let compactWindow = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm)
                .environment(\.appLanguage, .en)
                .onPreferenceChange(InspectorLayoutRegionFramesKey.self) { frames in
                    standaloneRegionBox.frames = frames
                },
            size: NSSize(width: 700, height: 520),
            styleMask: [.borderless]
        )
        defer { compactWindow.close() }
        relayout(compactWindow)
        relayout(compactWindow)

        let quoteFrame = try #require(standaloneRegionBox.frames[.quoteSection])
        let noteFrame = try #require(standaloneRegionBox.frames[.noteSection])
        let tagsFrame = try #require(standaloneRegionBox.frames[.tagsSection])
        let sourceFrame = try #require(standaloneRegionBox.frames[.sourceMetadataCard])

        #expect(abs(quoteFrame.height - 200) <= 2, "Expected compact quote height ≈ 200pt, got \(quoteFrame.height)pt")
        #expect(abs(noteFrame.height - 120) <= 2, "Expected compact note height ≈ 120pt, got \(noteFrame.height)pt")
        #expect(
            abs(tagsFrame.height - 80) <= 2,
            "Expected overflowing tags section bounded at ≈ 80pt, got \(tagsFrame.height)pt"
        )
        let tagsToSourceGap = sourceFrame.minY - tagsFrame.maxY
        #expect(
            abs(tagsToSourceGap - SageSpacing.section) <= 3,
            "Expected source card \(SageSpacing.section)pt below tags section, got \(tagsToSourceGap)pt"
        )

        let compactContentView = try #require(compactWindow.contentView)
        let outerScrollView = try #require(
            locateInspectorOuterScrollView(in: compactContentView),
            "Expected outer inspector NSScrollView at 700 × 520"
        )
        let outerDocHeight = try #require(outerScrollView.documentView?.bounds.height)
        let outerClipHeight = outerScrollView.contentView.bounds.height
        #expect(
            outerDocHeight > outerClipHeight + 20,
            "Expected whole-page scroll active at 700 × 520 (docHeight=\(outerDocHeight)pt <= clipHeight=\(outerClipHeight)pt)"
        )

        let innerTagsScrollView = try #require(
            locateInnerTagsScrollView(
                in: compactContentView,
                excluding: outerScrollView,
                tagsFrame: tagsFrame
            ),
            "Expected inner tags NSScrollView bounded inside tagsSection"
        )
        let innerTagsDocHeight = try #require(innerTagsScrollView.documentView?.bounds.height)
        let innerTagsClipHeight = innerTagsScrollView.contentView.bounds.height
        #expect(
            innerTagsDocHeight > innerTagsClipHeight,
            "Expected internal tags ScrollView overflow scrolling active (docHeight=\(innerTagsDocHeight)pt <= clipHeight=\(innerTagsClipHeight)pt)"
        )

        // Part B: Hosted inside MainWindowContentView at minimum window size 1000 × 600
        let suiteName = "justhighlights.tests.compactinspector.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)
        let stubAX = SplitInspectorStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: SplitInspectorStubFrontmostAppProvider(),
            textExtractor: SplitInspectorStubTextExtractor(),
            sourceResolver: SplitInspectorStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/compact-inspector-layout-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: SplitInspectorStubHotkeyService()
        )
        let session = MainWindowSession(appState: appState)
        session.vm.reload()
        session.vm.selectedHighlightIDs = [primary.id]

        let mainRegionBox = InspectorRegionFrameBox()
        let minSize = NSSize(
            width: MainWindowView.minimumWindowWidth,
            height: MainWindowView.minimumWindowHeight
        )
        let mainWindow = makeHostedWindow(
            rootView: MainWindowContentView(
                appState: appState,
                vm: session.vm,
                revisionBridge: session.revisionBridge
            )
            .environment(\.appLanguage, .en)
            .onPreferenceChange(InspectorLayoutRegionFramesKey.self) { frames in
                mainRegionBox.frames = frames
            },
            size: minSize
        )
        defer { mainWindow.close() }
        mainWindow.setContentSize(minSize)
        relayout(mainWindow)
        relayout(mainWindow)

        let mainQuote = try #require(mainRegionBox.frames[.quoteSection])
        let mainNote = try #require(mainRegionBox.frames[.noteSection])
        let mainTags = try #require(mainRegionBox.frames[.tagsSection])
        let mainSource = try #require(mainRegionBox.frames[.sourceMetadataCard])

        #expect(abs(mainQuote.height - 200) <= 2, "Expected 1000×600 quote height ≈ 200pt, got \(mainQuote.height)pt")
        #expect(abs(mainNote.height - 120) <= 2, "Expected 1000×600 note height ≈ 120pt, got \(mainNote.height)pt")
        #expect(abs(mainTags.height - 80) <= 2, "Expected 1000×600 tags height ≈ 80pt, got \(mainTags.height)pt")
        #expect(abs((mainSource.minY - mainTags.maxY) - SageSpacing.section) <= 3)

        let splitView = try #require(locateMasterDetailSplitView(in: mainWindow))
        let inspectorPane = splitView.arrangedSubviews[1]
        let mainOuterScroll = try #require(locateInspectorOuterScrollView(in: inspectorPane))
        let mainDocHeight = try #require(mainOuterScroll.documentView?.bounds.height)
        let mainClipHeight = mainOuterScroll.contentView.bounds.height
        #expect(
            mainDocHeight > mainClipHeight + 20,
            "Expected whole-page scroll active in MainWindow 1000×600 (docHeight=\(mainDocHeight)pt <= clipHeight=\(mainClipHeight)pt)"
        )
    }

    @Test("Missing-PDF warning card dynamically recomputes 5:3:2 allocation, bottom alignment, and compact scroll threshold")
    func inspectorMissingPDFWarningDynamicallyRecomputes532AndBottomAlignment() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let missingPath = "/tmp/justhighlights-missing-pdf-\(UUID().uuidString).pdf"
        let pdfSource = CapturedSource(
            kind: .pdf,
            title: "Relocated Monograph.pdf",
            url: nil,
            filePath: missingPath,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:\(missingPath)"
        )
        let appSource = CapturedSource(
            kind: .app,
            title: "Standalone Notes Scratchpad",
            url: nil,
            filePath: nil,
            appName: "Notes",
            appBundleID: "com.apple.Notes",
            canonicalKey: "app:com.apple.Notes:Standalone Notes Scratchpad"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Live source-card height measurement keeps missing-file warnings cleanly anchored.",
                source: pdfSource,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Missing PDF layout check",
            tagNames: ["pdf", "archive"]
        )
        let savedApp = try repo.saveCaptured(
            CapturedPayload(
                quote: "Switching to a compact app-only source shrinks measuredSourceCardHeight and expands sections.",
                source: appSource,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            note: "App-only source card shrink check",
            tagNames: ["notes"]
        )

        let vm = LibraryViewModel(repository: repo)
        vm.reload()
        vm.selectedHighlightIDs = [saved.id]
        vm.refreshLocalFileStatus(for: saved.source.id)

        let regionBox = InspectorRegionFrameBox()
        let tallSize = NSSize(width: 900, height: 1100)
        let window = makeHostedWindow(
            rootView: HighlightInspectorView(vm: vm)
                .environment(\.appLanguage, .en)
                .onPreferenceChange(InspectorLayoutRegionFramesKey.self) { frames in
                    regionBox.frames = frames
                },
            size: tallSize,
            styleMask: [.borderless]
        )
        defer { window.close() }
        relayout(window)
        relayout(window)

        // 1. Tall viewport (900 × 1100): taller Missing-PDF card stays bottom-aligned and 5:3:2 recalculates above it
        let tallQuote = try #require(regionBox.frames[.quoteSection])
        let tallNote = try #require(regionBox.frames[.noteSection])
        let tallTags = try #require(regionBox.frames[.tagsSection])
        let tallSource = try #require(regionBox.frames[.sourceMetadataCard])

        #expect(
            tallSource.height > 140,
            "Expected taller Missing-PDF warning card (> 140pt), got \(tallSource.height)pt"
        )
        let tallBottomInset = tallSize.height - tallSource.maxY
        #expect(
            abs(tallBottomInset - SageSpacing.section) <= 3,
            "Expected Missing-PDF source card bottom inset ≈ \(SageSpacing.section)pt at 900×1100, got \(tallBottomInset)pt"
        )
        let tallTotal = tallQuote.height + tallNote.height + tallTags.height
        #expect(tallTotal > 400, "Expected expanded sections total > 400pt at 900×1100, got \(tallTotal)pt")
        #expect(abs(tallQuote.height / tallTotal - 0.5) <= 0.01)
        #expect(abs(tallNote.height / tallTotal - 0.3) <= 0.01)
        #expect(abs(tallTags.height / tallTotal - 0.2) <= 0.01)

        // 2. Live selection switch at 900 × 1100 from Missing-PDF (~175pt) to App-only (~58pt):
        // measuredSourceCardHeight shrinks cleanly without stale height, expanding 5:3:2 sections & staying bottom-aligned
        vm.selectedHighlightIDs = [savedApp.id]
        relayout(window)
        relayout(window)

        let tallAppQuote = try #require(regionBox.frames[.quoteSection])
        let tallAppNote = try #require(regionBox.frames[.noteSection])
        let tallAppTags = try #require(regionBox.frames[.tagsSection])
        let tallAppSource = try #require(regionBox.frames[.sourceMetadataCard])

        #expect(
            tallAppSource.height < tallSource.height - 50,
            "Expected App-only source card to shrink significantly below Missing-PDF (\(tallSource.height)pt), got \(tallAppSource.height)pt"
        )
        let tallAppTotal = tallAppQuote.height + tallAppNote.height + tallAppTags.height
        #expect(
            tallAppTotal > tallTotal + 40,
            "Expected sections total to reclaim height after shrinking source card (\(tallTotal)pt -> \(tallAppTotal)pt)"
        )
        #expect(abs(tallAppQuote.height / tallAppTotal - 0.5) <= 0.01)
        #expect(abs(tallAppNote.height / tallAppTotal - 0.3) <= 0.01)
        #expect(abs(tallAppTags.height / tallAppTotal - 0.2) <= 0.01)
        let tallAppBottomInset = tallSize.height - tallAppSource.maxY
        #expect(
            abs(tallAppBottomInset - SageSpacing.section) <= 3,
            "Expected App-only source card bottom inset ≈ \(SageSpacing.section)pt at 900×1100, got \(tallAppBottomInset)pt"
        )

        // 3. Switch back to Missing-PDF and resize to 900 × 700 (below the taller Missing-PDF threshold):
        // clamps to 200/120/80 and scrolls whole page
        vm.selectedHighlightIDs = [saved.id]
        let compactSize = NSSize(width: 900, height: 700)
        window.setContentSize(compactSize)
        relayout(window)
        relayout(window)

        let compactQuote = try #require(regionBox.frames[.quoteSection])
        let compactNote = try #require(regionBox.frames[.noteSection])
        let compactTags = try #require(regionBox.frames[.tagsSection])
        let compactSource = try #require(regionBox.frames[.sourceMetadataCard])

        #expect(abs(compactQuote.height - 200) <= 2, "Expected clamped quote ≈ 200pt at 900×700, got \(compactQuote.height)pt")
        #expect(abs(compactNote.height - 120) <= 2, "Expected clamped note ≈ 120pt at 900×700, got \(compactNote.height)pt")
        #expect(abs(compactTags.height - 80) <= 2, "Expected clamped tags ≈ 80pt at 900×700, got \(compactTags.height)pt")
        #expect(abs((compactSource.minY - compactTags.maxY) - SageSpacing.section) <= 3)

        let missingPDFContentView = try #require(window.contentView)
        let outerScrollView = try #require(
            locateInspectorOuterScrollView(in: missingPDFContentView),
            "Expected outer inspector NSScrollView at 900 × 700"
        )
        let docHeight = try #require(outerScrollView.documentView?.bounds.height)
        let clipHeight = outerScrollView.contentView.bounds.height
        #expect(
            docHeight > clipHeight + 20,
            "Expected whole-page scroll active for Missing-PDF at 900×700 (docHeight=\(docHeight)pt <= clipHeight=\(clipHeight)pt)"
        )

        // 4. At 900 × 700, switching live to App-only (~58pt) dynamically exits compact mode into bottom-aligned 5:3:2
        vm.selectedHighlightIDs = [savedApp.id]
        relayout(window)
        relayout(window)

        let compactAppQuote = try #require(regionBox.frames[.quoteSection])
        let compactAppNote = try #require(regionBox.frames[.noteSection])
        let compactAppTags = try #require(regionBox.frames[.tagsSection])
        let compactAppSource = try #require(regionBox.frames[.sourceMetadataCard])

        let compactAppTotal = compactAppQuote.height + compactAppNote.height + compactAppTags.height
        #expect(
            compactAppTotal > 400,
            "Expected App-only source at 900×700 to exit compact floor (> 400pt), got \(compactAppTotal)pt"
        )
        #expect(abs(compactAppQuote.height / compactAppTotal - 0.5) <= 0.01)
        #expect(abs(compactAppNote.height / compactAppTotal - 0.3) <= 0.01)
        #expect(abs(compactAppTags.height / compactAppTotal - 0.2) <= 0.01)
        let compactAppBottomInset = compactSize.height - compactAppSource.maxY
        #expect(
            abs(compactAppBottomInset - SageSpacing.section) <= 3,
            "Expected App-only source card bottom inset ≈ \(SageSpacing.section)pt at 900×700, got \(compactAppBottomInset)pt"
        )
    }

    // MARK: - Reusable Hosting & Measurement Helpers

    @MainActor
    private final class InspectorRegionFrameBox {
        var frames: [InspectorLayoutRegionID: CGRect] = [:]
    }

    private func locateInspectorOuterScrollView(in rootView: NSView) -> NSScrollView? {
        descendants(of: rootView, matching: NSScrollView.self).max { lhs, rhs in
            lhs.convert(lhs.bounds, to: nil).maxY < rhs.convert(rhs.bounds, to: nil).maxY
        }
    }

    private func locateInnerTagsScrollView(
        in rootView: NSView,
        excluding outerScrollView: NSScrollView,
        tagsFrame: CGRect
    ) -> NSScrollView? {
        let rootHeight = rootView.bounds.height
        return descendants(of: rootView, matching: NSScrollView.self).first { scrollView in
            guard scrollView !== outerScrollView,
                  !(scrollView.documentView is NSTextView) else {
                return false
            }
            let windowRect = scrollView.convert(scrollView.bounds, to: nil)
            let topDownRect = CGRect(
                x: windowRect.minX,
                y: rootHeight - windowRect.maxY,
                width: windowRect.width,
                height: windowRect.height
            )
            return topDownRect.intersects(tagsFrame)
        }
    }

    private func makeHostedWindow<Content: View>(
        rootView: Content,
        size: NSSize,
        styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    ) -> NSWindow {
        _ = NSApplication.shared
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sceneBridgingOptions = .all
        let window = UnconstrainedTestWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.setContentSize(size)
        window.orderBack(nil)
        window.layoutIfNeeded()
        pumpMainRunLoop()
        window.layoutIfNeeded()
        pumpMainRunLoop()
        return window
    }

    private func pumpMainRunLoop(duration: TimeInterval = 0.08) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }

    private func relayout(_ window: NSWindow) {
        window.layoutIfNeeded()
        pumpMainRunLoop()
        if let contentView = window.contentView,
           let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
            contentView.cacheDisplay(in: contentView.bounds, to: rep)
        }
        window.layoutIfNeeded()
        pumpMainRunLoop()
    }

    private func locateMasterDetailSplitView(in window: NSWindow) -> NSSplitView? {
        guard let rootView = window.contentView else { return nil }
        let splitViews = descendants(of: rootView, matching: NSSplitView.self)
        return splitViews.first(where: { $0.arrangedSubviews.count == 2 })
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

    // MARK: - Fixtures

    private func makeAppStateAndDetail() throws -> (AppState, HighlightDetail, () -> Void) {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let source = CapturedSource(
            kind: .web,
            title: "SwiftUI Adaptive Layout Architecture",
            url: "https://example.com/adaptive-layout",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: "web:https://example.com/adaptive-layout"
        )
        let saved = try repo.saveCaptured(
            CapturedPayload(
                quote: "Balanced split columns adapt smoothly from compact laptops to ultra-wide displays.",
                source: source,
                capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            note: "Split view and inspector adaptive layout fixture",
            tagNames: ["layout", "ui"]
        )
        let detail = try #require(
            try repo.fetchHighlights(filter: .all, searchQuery: "").first(where: { $0.id == saved.id })
        )

        let suiteName = "justhighlights.tests.splitinspector.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(defaults: defaults)
        let stubAX = SplitInspectorStubAccessibilityClient()
        let coordinator = CaptureCoordinator(
            repository: repo,
            accessibility: stubAX,
            frontmostAppProvider: SplitInspectorStubFrontmostAppProvider(),
            textExtractor: SplitInspectorStubTextExtractor(),
            sourceResolver: SplitInspectorStubSourceResolver(),
            settings: settings
        )
        let appState = AppState(
            repository: repo,
            coordinator: coordinator,
            settings: settings,
            databaseURL: URL(fileURLWithPath: "/tmp/split-inspector-layout-test.sqlite"),
            accessibility: stubAX,
            hotkeyService: SplitInspectorStubHotkeyService()
        )
        return (appState, detail, { defaults.removePersistentDomain(forName: suiteName) })
    }
}

private struct SplitInspectorStubAccessibilityClient: AccessibilityClient, Sendable {
    func isTrusted() -> Bool { true }
    func requestTrustPrompt() -> Bool { true }
    func focusedSelectedText(pid: pid_t) -> String? { nil }
    func focusedWindowTitle(pid: pid_t) -> String? { nil }
    func focusedWindowDocumentPath(pid: pid_t) -> String? { nil }
    func firefoxAddressBarURL(pid: pid_t) -> String? { nil }
}

private struct SplitInspectorStubFrontmostAppProvider: FrontmostAppProviding, Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo? { nil }
}

private struct SplitInspectorStubTextExtractor: TextExtracting, Sendable {
    func extractSelectedText(pid: pid_t) async -> String? { nil }
}

private struct SplitInspectorStubSourceResolver: SourceResolving, Sendable {
    func resolve(app: FrontmostAppInfo) -> CapturedSource {
        CapturedSource(
            kind: .app,
            title: app.name,
            url: nil,
            filePath: nil,
            appName: app.name,
            appBundleID: app.bundleID,
            canonicalKey: "app:\(app.bundleID):\(app.name)"
        )
    }
}

private struct SplitInspectorStubHotkeyService: HotkeyServicing, Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {}
}

/// Prevents AppKit from clamping wide test windows (e.g., 1440pt or 2560pt) down to the host
/// machine's physical display width when running UI layout tests against a live WindowServer.
@MainActor
private final class UnconstrainedTestWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
