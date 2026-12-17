import AppLocalization
import CoreModel
import Foundation
import Storage
import Testing
@testable import JustHighlightsUI

@Suite("Sidebar Multi-Select Sources")
@MainActor
struct SidebarMultiSelectTests {
    // MARK: - SidebarSelectionResolver

    @Test("items(for:) maps all HighlightFilter cases and normalizes empty sources to .all")
    func sidebarSelectionResolverMapsFilterToItemsAndHandlesEmptySources() {
        let a = UUID()
        let b = UUID()
        let t = UUID()

        #expect(SidebarSelectionResolver.items(for: .all) == [.all])
        #expect(SidebarSelectionResolver.items(for: .unannotated) == [.unannotated])
        #expect(SidebarSelectionResolver.items(for: .source(a)) == [.source(a)])
        #expect(SidebarSelectionResolver.items(for: .sources([a, b])) == [.source(a), .source(b)])
        #expect(SidebarSelectionResolver.items(for: .sources([])) == [.all])
        #expect(SidebarSelectionResolver.items(for: .tag(t)) == [.tag(t)])

        #expect(SidebarSelectionItem.all.sourceID == nil)
        #expect(SidebarSelectionItem.unannotated.sourceID == nil)
        #expect(SidebarSelectionItem.tag(t).sourceID == nil)
        #expect(SidebarSelectionItem.source(a).sourceID == a)
    }

    @Test("resolve(previous:next:) normalizes empty, single, multi-source, and cross-section selections deterministically")
    func sidebarSelectionResolverNormalizesSingleMultiAndCrossSectionSelections() {
        let a = UUID()
        let b = UUID()
        let tLow = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let tHigh = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!

        // Empty selection falls back to .all
        #expect(SidebarSelectionResolver.resolve(previous: [.source(a)], next: []) == .all)
        #expect(SidebarSelectionResolver.resolve(previous: [.all], next: []) == .all)

        // Single and multi-source selection
        #expect(SidebarSelectionResolver.resolve(previous: [.all], next: [.source(a)]) == .source(a))
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.source(a)],
                next: [.source(a), .source(b)]
            ) == .sources([a, b])
        )
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.source(a), .source(b)],
                next: [.source(b)]
            ) == .source(b)
        )

        // Cross-section from .all into sources (Cmd-click and Shift-click)
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.all],
                next: [.all, .source(a)]
            ) == .source(a)
        )
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.all],
                next: [.all, .unannotated, .source(a), .source(b)]
            ) == .sources([a, b])
        )

        // Cross-section from multiple sources to non-source (Cmd-click unannotated or #tag)
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.source(a), .source(b)],
                next: [.source(a), .source(b), .unannotated]
            ) == .unannotated
        )
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.source(a), .source(b)],
                next: [.source(a), .source(b), .tag(tLow)]
            ) == .tag(tLow)
        )

        // Non-source Shift-select stability: stays on previous single non-source instead of random jump
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.all],
                next: [.all, .unannotated, .tag(tLow), .tag(tHigh)]
            ) == .all
        )

        // Non-source Cmd-click to single added tag
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.all],
                next: [.all, .tag(tLow)]
            ) == .tag(tLow)
        )

        // Deterministic fallback order when ambiguous non-source set has no single added item or single preserved previous
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [],
                next: [.unannotated, .tag(tLow)]
            ) == .unannotated
        )
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [],
                next: [.tag(tHigh), .tag(tLow)]
            ) == .tag(tLow)
        )
        #expect(
            SidebarSelectionResolver.resolve(
                previous: [.source(a)],
                next: [.source(a), .unannotated, .tag(tLow)]
            ) == .unannotated
        )
    }

    @Test("contextMenuSourceIDs returns source IDs only for pure non-empty source selections")
    func contextMenuSourceIDsFiltersNonSourceItems() {
        let a = UUID()
        let b = UUID()
        let t = UUID()

        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: []) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.all]) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.unannotated]) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.tag(t)]) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.source(a), .unannotated]) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.source(a), .tag(t)]) == [])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.source(a)]) == [a])
        #expect(SidebarSelectionResolver.contextMenuSourceIDs(for: [.source(a), .source(b)]) == [a, b])
    }

    @Test("defaultMergeTargetID picks highest highlightCount and preserves earlier sidebar order on ties")
    func defaultMergeTargetPrefersHighestCountAndEarlierOrderOnTie() {
        #expect(SidebarSelectionResolver.defaultMergeTargetID(for: []) == nil)

        let a = makeSummary(title: "Alpha", count: 2, updatedAt: 300)
        let b = makeSummary(title: "Beta", count: 5, updatedAt: 200)
        let c = makeSummary(title: "Gamma", count: 3, updatedAt: 100)
        #expect(SidebarSelectionResolver.defaultMergeTargetID(for: [a, b, c]) == b.id)

        let tiedFirst = makeSummary(title: "Recent Tie", count: 4, updatedAt: 500)
        let tiedSecond = makeSummary(title: "Older Tie", count: 4, updatedAt: 400)
        let smaller = makeSummary(title: "Small", count: 1, updatedAt: 300)
        #expect(
            SidebarSelectionResolver.defaultMergeTargetID(for: [tiedFirst, tiedSecond, smaller]) == tiedFirst.id
        )
    }

    // MARK: - LibraryViewModel Multi-Source State & Batch Actions

    @Test("multi-source filter exposes selected summaries in sidebar order, header title, and scoped search")
    func multiSourceFilterStateHeaderAndSearchWorkTogether() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sourceA = makeCapturedSource(title: "Alpha Guide", key: "web:https://example.com/a")
        let sourceB = makeCapturedSource(title: "Beta Notes", key: "web:https://example.com/b")
        let sourceC = makeCapturedSource(title: "Gamma Paper", key: "web:https://example.com/c")

        let hA = try repo.saveCaptured(
            CapturedPayload(quote: "Swift concurrency sharedtoken alpha", source: sourceA, capturedAt: Date(timeIntervalSince1970: 100)),
            note: "",
            tagNames: []
        )
        let hB = try repo.saveCaptured(
            CapturedPayload(quote: "SQLite transaction beta", source: sourceB, capturedAt: Date(timeIntervalSince1970: 200)),
            note: "",
            tagNames: []
        )
        let hC = try repo.saveCaptured(
            CapturedPayload(quote: "Rust ownership sharedtoken gamma", source: sourceC, capturedAt: Date(timeIntervalSince1970: 300)),
            note: "",
            tagNames: []
        )

        let aID = hA.source.id
        let bID = hB.source.id
        let cID = hC.source.id

        let vm = LibraryViewModel(repository: repo)
        vm.filter = .sources([aID, bID])
        vm.reload()

        #expect(vm.isSingleSourceFilter == false)
        #expect(vm.activeSourceSummary == nil)
        AppLocalization.withLanguage(.zhHans) {
            #expect(vm.currentHeaderTitle == "已选 2 个来源")
        }

        let expectedSidebarOrder = vm.sources.map(\.id).filter { $0 == aID || $0 == bID }
        #expect(expectedSidebarOrder.count == 2)
        #expect(vm.selectedSourceSummaries.map(\.id) == expectedSidebarOrder)
        #expect(Set(vm.highlights.map(\.id)) == Set([hA.id, hB.id]))
        #expect(!vm.highlights.contains(where: { $0.source.id == cID }))

        vm.searchQuery = "sharedtoken"
        vm.reload()
        #expect(vm.highlights.map(\.id) == [hA.id])
    }

    @Test("reload prunes externally deleted sources and batch merge/delete converge filter and clear file statuses")
    func multiSourceReloadPrunesDeletedSourcesAndBatchActionsConvergeFilter() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        var mutationCount = 0
        let vm = LibraryViewModel(repository: repo, onMutation: {
            mutationCount += 1
        })

        // 1. External deletion pruning: {A, B, C} -> {A, C} -> .source(A) -> .all
        let extA = try savePDFHighlight(repo: repo, title: "ExtA.pdf", path: "/tmp/ext-a-\(UUID().uuidString).pdf", quote: "QA", ts: 10)
        let extB = try savePDFHighlight(repo: repo, title: "ExtB.pdf", path: "/tmp/ext-b-\(UUID().uuidString).pdf", quote: "QB", ts: 20)
        let extC = try savePDFHighlight(repo: repo, title: "ExtC.pdf", path: "/tmp/ext-c-\(UUID().uuidString).pdf", quote: "QC", ts: 30)

        vm.filter = .sources([extA.source.id, extB.source.id, extC.source.id])
        vm.reload()
        #expect(vm.filter == .sources([extA.source.id, extB.source.id, extC.source.id]))

        try repo.deleteSource(id: extB.source.id)
        vm.reload()
        #expect(vm.filter == .sources([extA.source.id, extC.source.id]))

        try repo.deleteSource(id: extC.source.id)
        vm.reload()
        #expect(vm.filter == .source(extA.source.id))

        try repo.deleteSource(id: extA.source.id)
        vm.reload()
        #expect(vm.filter == .all)

        // 2. Batch merge: {A, B, C} into A -> converges to .source(A), clears B & C file statuses, preserves A's status
        let mA = try savePDFHighlight(repo: repo, title: "MergeA.pdf", path: "/tmp/merge-a-\(UUID().uuidString).pdf", quote: "MA", ts: 100)
        let mB = try savePDFHighlight(repo: repo, title: "MergeB.pdf", path: "/tmp/merge-b-\(UUID().uuidString).pdf", quote: "MB", ts: 110)
        let mC = try savePDFHighlight(repo: repo, title: "MergeC.pdf", path: "/tmp/merge-c-\(UUID().uuidString).pdf", quote: "MC", ts: 120)

        vm.filter = .sources([mA.source.id, mB.source.id, mC.source.id])
        vm.reload()
        vm.refreshLocalFileStatus(for: mA.source.id)
        vm.refreshLocalFileStatus(for: mB.source.id)
        vm.refreshLocalFileStatus(for: mC.source.id)
        #expect(vm.sourceFileStatuses[mA.source.id] != nil)
        #expect(vm.sourceFileStatuses[mB.source.id] != nil)
        #expect(vm.sourceFileStatuses[mC.source.id] != nil)

        vm.mergeSources(from: [mA.source.id, mB.source.id, mC.source.id], into: mA.source.id)
        #expect(mutationCount == 1)
        #expect(vm.filter == .source(mA.source.id))
        #expect(vm.sourceFileStatuses[mA.source.id] != nil)
        #expect(vm.sourceFileStatuses[mB.source.id] == nil)
        #expect(vm.sourceFileStatuses[mC.source.id] == nil)
        #expect(vm.highlights.count == 3)
        #expect(vm.highlights.allSatisfy { $0.source.id == mA.source.id })

        // Self-only merge is a no-op
        vm.mergeSources(from: [mA.source.id], into: mA.source.id)
        #expect(mutationCount == 1)

        // 3. Batch delete all selected: {D, E} -> converges to .all, clears file statuses, preserves F
        let dH = try savePDFHighlight(repo: repo, title: "DelD.pdf", path: "/tmp/del-d-\(UUID().uuidString).pdf", quote: "QD", ts: 200)
        let eH = try savePDFHighlight(repo: repo, title: "DelE.pdf", path: "/tmp/del-e-\(UUID().uuidString).pdf", quote: "QE", ts: 210)
        let fH = try savePDFHighlight(repo: repo, title: "KeepF.pdf", path: "/tmp/keep-f-\(UUID().uuidString).pdf", quote: "QF", ts: 220)

        vm.filter = .sources([dH.source.id, eH.source.id])
        vm.reload()
        vm.refreshLocalFileStatus(for: dH.source.id)
        vm.refreshLocalFileStatus(for: eH.source.id)
        vm.refreshLocalFileStatus(for: fH.source.id)

        vm.deleteSources(ids: [dH.source.id, eH.source.id])
        #expect(mutationCount == 2)
        #expect(vm.filter == .all)
        #expect(vm.sourceFileStatuses[dH.source.id] == nil)
        #expect(vm.sourceFileStatuses[eH.source.id] == nil)
        #expect(vm.sources.contains(where: { $0.id == fH.source.id }))
        #expect(!vm.sources.contains(where: { $0.id == dH.source.id || $0.id == eH.source.id }))

        // Empty delete is a no-op
        vm.deleteSources(ids: [])
        #expect(mutationCount == 2)

        // 4. Partial deletion of active multi-source filter: {X, Y, Z} delete {X, Y} -> .source(Z)
        let xH = try savePDFHighlight(repo: repo, title: "PartX.pdf", path: "/tmp/part-x-\(UUID().uuidString).pdf", quote: "QX", ts: 300)
        let yH = try savePDFHighlight(repo: repo, title: "PartY.pdf", path: "/tmp/part-y-\(UUID().uuidString).pdf", quote: "QY", ts: 310)
        let zH = try savePDFHighlight(repo: repo, title: "PartZ.pdf", path: "/tmp/part-z-\(UUID().uuidString).pdf", quote: "QZ", ts: 320)

        vm.filter = .sources([xH.source.id, yH.source.id, zH.source.id])
        vm.reload()
        vm.deleteSources(ids: [xH.source.id, yH.source.id])
        #expect(mutationCount == 3)
        #expect(vm.filter == .source(zH.source.id))
        #expect(vm.highlights.map(\.id) == [zH.id])
    }

    @Test("batch source merge and delete failures preserve filter, file statuses, and set error banner without mutating")
    func batchSourceMutationFailuresPreserveFilterAndSetErrorBanner() throws {
        let inner = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let aH = try savePDFHighlight(repo: inner, title: "FailA.pdf", path: "/tmp/fail-a-\(UUID().uuidString).pdf", quote: "FA", ts: 10)
        let bH = try savePDFHighlight(repo: inner, title: "FailB.pdf", path: "/tmp/fail-b-\(UUID().uuidString).pdf", quote: "FB", ts: 20)

        let failingRepo = FailingBatchSourceRepository(inner: inner)
        var mutationCount = 0
        let vm = LibraryViewModel(repository: failingRepo, onMutation: {
            mutationCount += 1
        })

        let activeFilter: HighlightFilter = .sources([aH.source.id, bH.source.id])
        vm.filter = activeFilter
        vm.reload()
        vm.refreshLocalFileStatus(for: aH.source.id)
        vm.refreshLocalFileStatus(for: bH.source.id)
        let initialStatuses = vm.sourceFileStatuses

        AppLocalization.withLanguage(.zhHans) {
            vm.mergeSources(from: [aH.source.id, bH.source.id], into: aH.source.id)
            #expect(vm.filter == activeFilter)
            #expect(vm.sourceFileStatuses == initialStatuses)
            #expect(mutationCount == 0)
            #expect(vm.bannerNotice?.hasPrefix("合并来源失败：") == true)
            #expect(vm.pendingNotice?.isError == true)

            vm.deleteSources(ids: [aH.source.id, bH.source.id])
            #expect(vm.filter == activeFilter)
            #expect(vm.sourceFileStatuses == initialStatuses)
            #expect(mutationCount == 0)
            #expect(vm.bannerNotice?.hasPrefix("删除来源失败：") == true)
            #expect(vm.pendingNotice?.isError == true)
        }
    }

    @Test("exportSources emits clickable v1.6.0 export notices for multi, single, empty, and error cases")
    func exportSourcesProducesClickableExportNoticesMatchingV16Contract() throws {
        let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
        let sA = makeCapturedSource(title: "Alpha Export", key: "web:https://example.com/exp-a")
        let sB = makeCapturedSource(title: "Beta Export", key: "web:https://example.com/exp-b")
        let sC = makeCapturedSource(title: "Gamma Export", key: "web:https://example.com/exp-c")

        let hA = try repo.saveCaptured(CapturedPayload(quote: "Quote A", source: sA, capturedAt: Date(timeIntervalSince1970: 10)), note: "", tagNames: [])
        let hB = try repo.saveCaptured(CapturedPayload(quote: "Quote B", source: sB, capturedAt: Date(timeIntervalSince1970: 20)), note: "", tagNames: [])
        _ = try repo.saveCaptured(CapturedPayload(quote: "Quote C", source: sC, capturedAt: Date(timeIntervalSince1970: 30)), note: "", tagNames: [])

        var openedURLs: [URL] = []
        let vm = LibraryViewModel(repository: repo, onOpenURL: { openedURLs.append($0) })

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("justhighlights-multi-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        try AppLocalization.withLanguage(.zhHans) {
            // Multiple sources -> clickable directory notice
            let multiDir = tempRoot.appendingPathComponent("multi", isDirectory: true)
            vm.exportSources([hA.source.id, hB.source.id], to: multiDir)
            let multiNotice = try #require(vm.pendingNotice)
            #expect(multiNotice.message == "已导出 2 个 Markdown 文件")
            #expect(multiNotice.subtitle == "点击打开文件夹")
            #expect(multiNotice.isError == false)
            #expect(multiNotice.autoDismissDuration == ToastPanelController.exportNoticeAutoDismissDuration)
            #expect(multiNotice.openTarget == .directory(multiDir))
            #expect(vm.openExportedTarget(try #require(multiNotice.openTarget)) == true)
            #expect(openedURLs == [multiDir])

            // Single valid source -> clickable file notice
            let singleDir = tempRoot.appendingPathComponent("single", isDirectory: true)
            vm.exportSources([hA.source.id], to: singleDir)
            let singleNotice = try #require(vm.pendingNotice)
            let expectedSingleFile = singleDir.appendingPathComponent("Alpha Export.md", isDirectory: false)
            #expect(singleNotice.message == "已导出 1 个 Markdown 文件")
            #expect(singleNotice.subtitle == "点击打开文件")
            #expect(singleNotice.isError == false)
            #expect(singleNotice.autoDismissDuration == ToastPanelController.exportNoticeAutoDismissDuration)
            #expect(singleNotice.openTarget == .file(expectedSingleFile))
            #expect(vm.openExportedTarget(try #require(singleNotice.openTarget)) == true)
            #expect(openedURLs == [multiDir, expectedSingleFile])

            // Empty selection -> non-clickable error notice
            let emptyDir = tempRoot.appendingPathComponent("empty", isDirectory: true)
            vm.exportSources([], to: emptyDir)
            let emptyNotice = try #require(vm.pendingNotice)
            #expect(emptyNotice.message == "当前没有可导出的来源")
            #expect(emptyNotice.subtitle == nil)
            #expect(emptyNotice.isError == true)
            #expect(emptyNotice.openTarget == nil)
            #expect(emptyNotice.autoDismissDuration == nil)

            // All invalid source IDs -> non-clickable error notice
            vm.exportSources([UUID()], to: emptyDir)
            let invalidNotice = try #require(vm.pendingNotice)
            #expect(invalidNotice.message == "当前没有可导出的来源")
            #expect(invalidNotice.subtitle == nil)
            #expect(invalidNotice.isError == true)
            #expect(invalidNotice.openTarget == nil)
            #expect(invalidNotice.autoDismissDuration == nil)

            // Failure case (target directory path is an existing regular file)
            let blockingFile = tempRoot.appendingPathComponent("not-a-dir", isDirectory: false)
            try Data("block".utf8).write(to: blockingFile)
            vm.exportSources([hA.source.id], to: blockingFile)
            let failureNotice = try #require(vm.pendingNotice)
            #expect(failureNotice.message.hasPrefix("导出失败："))
            #expect(failureNotice.subtitle == nil)
            #expect(failureNotice.isError == true)
            #expect(failureNotice.openTarget == nil)
            #expect(failureNotice.autoDismissDuration == nil)
        }
    }

    // MARK: - MainWindowView Toolbar Export Routing & SidebarView Construction

    @Test("MainWindowContentView toolbar export mode and help text match active filter")
    func mainWindowExportModeAndHelpTextMatchActiveFilter() throws {
        try AppLocalization.withLanguage(.zhHans) {
            let repo = SQLiteHighlightRepository(dbWriter: try DatabaseManager.openInMemory().dbWriter)
            let sourceA = makeCapturedSource(title: "Alpha Toolbar", key: "web:https://example.com/toolbar-a")
            let sourceB = makeCapturedSource(title: "Beta Toolbar", key: "web:https://example.com/toolbar-b")

            let hA = try repo.saveCaptured(
                CapturedPayload(quote: "Quote A", source: sourceA, capturedAt: Date(timeIntervalSince1970: 100)),
                note: "",
                tagNames: ["swift"]
            )
            let hB = try repo.saveCaptured(
                CapturedPayload(quote: "Quote B", source: sourceB, capturedAt: Date(timeIntervalSince1970: 200)),
                note: "",
                tagNames: []
            )

            let aID = hA.source.id
            let bID = hB.source.id

            let vm = LibraryViewModel(repository: repo)
            vm.reload()

            let summaryA = try #require(vm.sources.first(where: { $0.id == aID }))
            let tagID = try #require(vm.tags.first(where: { $0.tag.name == "swift" })?.id)

            // .all -> .all
            vm.filter = .all
            vm.reload()
            let allMode = MainWindowContentView.toolbarExportMode(for: vm)
            #expect(allMode == .all)
            #expect(MainWindowContentView.toolbarExportHelpText(for: allMode) == "导出全部来源为 Markdown")

            // .unannotated -> .all
            vm.filter = .unannotated
            vm.reload()
            let unannotatedMode = MainWindowContentView.toolbarExportMode(for: vm)
            #expect(unannotatedMode == .all)
            #expect(MainWindowContentView.toolbarExportHelpText(for: unannotatedMode) == "导出全部来源为 Markdown")

            // .tag -> .all
            vm.filter = .tag(tagID)
            vm.reload()
            let tagMode = MainWindowContentView.toolbarExportMode(for: vm)
            #expect(tagMode == .all)
            #expect(MainWindowContentView.toolbarExportHelpText(for: tagMode) == "导出全部来源为 Markdown")

            // .source(aID) -> .single(summaryA)
            vm.filter = .source(aID)
            vm.reload()
            let singleMode = MainWindowContentView.toolbarExportMode(for: vm)
            #expect(singleMode == .single(summaryA))
            #expect(MainWindowContentView.toolbarExportHelpText(for: singleMode) == "导出当前来源为 Markdown")

            // .sources([aID, bID]) -> .multiple(selectedSourceSummaries)
            vm.filter = .sources([aID, bID])
            vm.reload()
            let multiMode = MainWindowContentView.toolbarExportMode(for: vm)
            #expect(vm.selectedSourceSummaries.count == 2)
            #expect(multiMode == .multiple(vm.selectedSourceSummaries))
            #expect(MainWindowContentView.toolbarExportHelpText(for: multiMode) == "导出所选来源为 Markdown")

            // SidebarView constructs cleanly under multi-source filter state
            let sidebar = SidebarView(vm: vm)
            _ = sidebar.body
        }
    }

    // MARK: - Helpers

    private func makeSummary(title: String, count: Int, updatedAt: TimeInterval) -> SourceSummary {
        let date = Date(timeIntervalSince1970: updatedAt)
        let source = Source(
            id: UUID(),
            kind: .web,
            canonicalKey: "web:https://example.com/\(UUID().uuidString)",
            title: title,
            url: "https://example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            createdAt: date,
            updatedAt: date
        )
        return SourceSummary(source: source, highlightCount: count)
    }

    private func makeCapturedSource(title: String, key: String) -> CapturedSource {
        CapturedSource(
            kind: .web,
            title: title,
            url: "https://example.com",
            filePath: nil,
            appName: "Safari",
            appBundleID: "com.apple.Safari",
            canonicalKey: key
        )
    }

    private func savePDFHighlight(
        repo: SQLiteHighlightRepository,
        title: String,
        path: String,
        quote: String,
        ts: TimeInterval
    ) throws -> HighlightDetail {
        let source = CapturedSource(
            kind: .pdf,
            title: title,
            url: nil,
            filePath: path,
            appName: "Preview",
            appBundleID: "com.apple.Preview",
            canonicalKey: "file:\(path)"
        )
        return try repo.saveCaptured(
            CapturedPayload(quote: quote, source: source, capturedAt: Date(timeIntervalSince1970: ts)),
            note: "",
            tagNames: []
        )
    }
}

private struct FailingBatchSourceRepository: HighlightRepository, Sendable {
    private enum SimulatedError: Error, LocalizedError, Sendable {
        case mergeFailed
        case deleteFailed

        var errorDescription: String? {
            switch self {
            case .mergeFailed:
                return "模拟批量合并失败"
            case .deleteFailed:
                return "模拟批量删除失败"
            }
        }
    }

    let inner: any HighlightRepository

    func hasDuplicateHighlight(for source: CapturedSource, quote: String) throws -> Bool {
        try inner.hasDuplicateHighlight(for: source, quote: quote)
    }

    func saveCaptured(_ payload: CapturedPayload, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.saveCaptured(payload, note: note, tagNames: tagNames)
    }

    func fetchHighlights(filter: HighlightFilter, searchQuery: String) throws -> [HighlightDetail] {
        try inner.fetchHighlights(filter: filter, searchQuery: searchQuery)
    }

    func fetchHighlight(id: UUID) throws -> HighlightDetail? {
        try inner.fetchHighlight(id: id)
    }

    func fetchRecentHighlights(limit: Int) throws -> [HighlightDetail] {
        try inner.fetchRecentHighlights(limit: limit)
    }

    func updateHighlight(id: UUID, quote: String, note: String, tagNames: [String]) throws -> HighlightDetail {
        try inner.updateHighlight(id: id, quote: quote, note: note, tagNames: tagNames)
    }

    func deleteHighlight(id: UUID) throws {
        try inner.deleteHighlight(id: id)
    }

    func deleteHighlights(ids: Set<UUID>) throws {
        try inner.deleteHighlights(ids: ids)
    }

    func deleteHighlightAndPruneEmptySource(id: UUID) throws {
        try inner.deleteHighlightAndPruneEmptySource(id: id)
    }

    func fetchSourceSummaries() throws -> [SourceSummary] {
        try inner.fetchSourceSummaries()
    }

    func fetchTagSummaries() throws -> [TagSummary] {
        try inner.fetchTagSummaries()
    }

    func fetchCounts() throws -> (all: Int, unannotated: Int) {
        try inner.fetchCounts()
    }

    func renameSource(id: UUID, newTitle: String) throws {
        try inner.renameSource(id: id, newTitle: newTitle)
    }

    func updateSourceMetadata(id: UUID, title: String, url: String?, filePath: String?) throws {
        try inner.updateSourceMetadata(id: id, title: title, url: url, filePath: filePath)
    }

    func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution {
        try inner.resolveLocalFile(sourceID: sourceID)
    }

    func relocateSourceFile(id: UUID, newPath: String) throws -> Source {
        try inner.relocateSourceFile(id: id, newPath: newPath)
    }

    func mergeSources(from sourceID: UUID, into targetSourceID: UUID) throws {
        throw SimulatedError.mergeFailed
    }

    func mergeSources(from sourceIDs: Set<UUID>, into targetSourceID: UUID) throws {
        throw SimulatedError.mergeFailed
    }

    func deleteSource(id: UUID) throws {
        throw SimulatedError.deleteFailed
    }

    func deleteSources(ids: Set<UUID>) throws {
        throw SimulatedError.deleteFailed
    }

    func mergeHighlightsDrag(targetID: UUID, droppedID: UUID) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsDrag(targetID: targetID, droppedID: droppedID)
    }

    func mergeHighlightsSelection(ids: [UUID]) throws -> (merged: HighlightDetail, snapshot: HighlightMergeSnapshot) {
        try inner.mergeHighlightsSelection(ids: ids)
    }

    func restoreMergeSnapshot(_ snapshot: HighlightMergeSnapshot) throws -> [HighlightDetail] {
        try inner.restoreMergeSnapshot(snapshot)
    }
}
