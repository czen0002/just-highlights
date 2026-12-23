import AppLocalization
import Foundation
import Testing

@Suite("AppLocalization", .serialized)
struct AppLocalizationTests {
    @Test("All languages have identical non-empty keys and matching format specifiers")
    func allLanguagesHaveIdenticalNonEmptyKeysAndMatchingFormatSpecifiers() throws {
        let en = try #require(AppLocalization.stringsTable(for: .en), "Missing en.lproj/Localizable.strings")
        let zhHans = try #require(AppLocalization.stringsTable(for: .zhHans), "Missing zh-Hans.lproj/Localizable.strings")
        let zhHant = try #require(AppLocalization.stringsTable(for: .zhHant), "Missing zh-Hant.lproj/Localizable.strings")

        #expect(!en.isEmpty)
        #expect(Set(zhHans.keys) == Set(en.keys))
        #expect(Set(zhHant.keys) == Set(en.keys))

        let tables: [(ResolvedLanguage, [String: String])] = [
            (.en, en),
            (.zhHans, zhHans),
            (.zhHant, zhHant)
        ]

        for (language, table) in tables {
            for (key, value) in table {
                #expect(
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Empty value for key '\(key)' in \(language.rawValue)"
                )
            }
        }

        for key in en.keys.sorted() {
            let enValue = try #require(en[key])
            let zhHansValue = try #require(zhHans[key])
            let zhHantValue = try #require(zhHant[key])

            let enSignature = try extractFormatSignature(from: enValue, key: key, language: .en)
            let zhHansSignature = try extractFormatSignature(from: zhHansValue, key: key, language: .zhHans)
            let zhHantSignature = try extractFormatSignature(from: zhHantValue, key: key, language: .zhHant)

            #expect(
                zhHansSignature == enSignature,
                "Format specifier mismatch for '\(key)': en=\(enSignature), zh-Hans=\(zhHansSignature)"
            )
            #expect(
                zhHantSignature == enSignature,
                "Format specifier mismatch for '\(key)': en=\(enSignature), zh-Hant=\(zhHantSignature)"
            )
        }
    }

    @Test("System preferred languages resolve to zh-Hans, zh-Hant, or en fallback")
    func systemPreferredLanguagesResolutionAndFallback() {
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-Hans-CN"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-CN"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-SG"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh"]) == .zhHans)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh_CN"]) == .zhHans)

        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-Hant-TW"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-Hant-HK"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-TW"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-HK"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh-MO"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["zh_Hant_TW"]) == .zhHant)

        #expect(ResolvedLanguage.resolve(preferredLanguages: ["en-US"]) == .en)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["en-GB"]) == .en)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["ja-JP"]) == .en)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["fr-FR"]) == .en)
        #expect(ResolvedLanguage.resolve(preferredLanguages: []) == .en)

        #expect(ResolvedLanguage.resolve(preferredLanguages: ["ja-JP", "zh-Hant-HK"]) == .zhHant)
        #expect(ResolvedLanguage.resolve(preferredLanguages: ["ko-KR", "zh-Hans-SG", "en-US"]) == .zhHans)

        #expect(ResolvedLanguage.zhHans.keyboardShortcutsCode == "zh-Hans")
        #expect(ResolvedLanguage.zhHant.keyboardShortcutsCode == "zh-TW")
        #expect(ResolvedLanguage.en.keyboardShortcutsCode == "en")
    }

    @Test("Picker display names use native labels for explicit languages and localized Follow System")
    func pickerDisplayNamesUseNativeLabelsForExplicitLanguages() {
        for uiLanguage in ResolvedLanguage.allCases {
            #expect(AppLanguagePreference.zhHans.displayName(in: uiLanguage) == "简体中文")
            #expect(AppLanguagePreference.zhHant.displayName(in: uiLanguage) == "繁體中文")
            #expect(AppLanguagePreference.en.displayName(in: uiLanguage) == "English")
        }

        #expect(AppLanguagePreference.system.displayName(in: .zhHans) == "跟随系统")
        #expect(AppLanguagePreference.system.displayName(in: .zhHant) == "跟隨系統")
        #expect(AppLanguagePreference.system.displayName(in: .en) == "Follow System")
    }

    @Test("L10n spot checks confirmed terminology, pluralization, and withLanguage restore semantics")
    func l10nSpotChecksConfirmedTerminologyAndPluralization() {
        // MainWindow
        #expect(L10n.MainWindow.exportButton(language: .zhHans) == "导出 Markdown")
        #expect(L10n.MainWindow.exportButton(language: .zhHant) == "匯出 Markdown")
        #expect(L10n.MainWindow.exportButton(language: .en) == "Export Markdown")

        #expect(L10n.MainWindow.boardMode(language: .en) == "Board View")
        #expect(L10n.MainWindow.boardMode(language: .zhHans) == "看板视图")
        #expect(L10n.MainWindow.boardMode(language: .zhHant) == "看板檢視")

        #expect(L10n.MainWindow.listMode(language: .en) == "List View")
        #expect(L10n.MainWindow.listMode(language: .zhHans) == "列表视图")
        #expect(L10n.MainWindow.listMode(language: .zhHant) == "列表檢視")

        #expect(L10n.MainWindow.searchPlaceholder(language: .en) == "Search quotes, #tags…")
        #expect(L10n.MainWindow.searchPlaceholder(language: .zhHans) == "搜索摘录、#标签…")
        #expect(L10n.MainWindow.searchPlaceholder(language: .zhHant) == "搜尋摘錄、#標籤…")

        #expect(L10n.MainWindow.highlightCount(1, language: .zhHans) == "1 条高亮")
        #expect(L10n.MainWindow.highlightCount(1, language: .zhHant) == "1 則高亮")
        #expect(L10n.MainWindow.highlightCount(1, language: .en) == "1 highlight")
        #expect(L10n.MainWindow.highlightCount(0, language: .en) == "0 highlights")
        #expect(L10n.MainWindow.highlightCount(3, language: .zhHans) == "3 条高亮")
        #expect(L10n.MainWindow.highlightCount(3, language: .zhHant) == "3 則高亮")
        #expect(L10n.MainWindow.highlightCount(3, language: .en) == "3 highlights")

        // Sidebar
        #expect(L10n.Sidebar.sourcesSection(language: .zhHans) == "来源")
        #expect(L10n.Sidebar.sourcesSection(language: .zhHant) == "來源")
        #expect(L10n.Sidebar.sourcesSection(language: .en) == "SOURCES")

        #expect(L10n.Sidebar.tagsSection(language: .zhHans) == "标签")
        #expect(L10n.Sidebar.tagsSection(language: .zhHant) == "標籤")
        #expect(L10n.Sidebar.tagsSection(language: .en) == "TAGS")

        #expect(L10n.Sidebar.allHighlights(language: .zhHans) == "全部高亮")
        #expect(L10n.Sidebar.allHighlights(language: .zhHant) == "全部高亮")
        #expect(L10n.Sidebar.allHighlights(language: .en) == "All Highlights")

        #expect(L10n.Sidebar.annotated(language: .zhHans) == "已批注")
        #expect(L10n.Sidebar.annotated(language: .zhHant) == "已批註")
        #expect(L10n.Sidebar.annotated(language: .en) == "Annotated")

        #expect(L10n.Sidebar.unannotated(language: .zhHans) == "未批注")
        #expect(L10n.Sidebar.unannotated(language: .zhHant) == "未批註")
        #expect(L10n.Sidebar.unannotated(language: .en) == "Unannotated")

        // Inspector
        #expect(L10n.Inspector.copyText(language: .zhHans) == "复制正文")
        #expect(L10n.Inspector.copyText(language: .zhHant) == "複製內文")
        #expect(L10n.Inspector.copyText(language: .en) == "Copy Text")

        #expect(L10n.Inspector.copied(language: .zhHans) == "已复制")
        #expect(L10n.Inspector.copied(language: .zhHant) == "已複製")
        #expect(L10n.Inspector.copied(language: .en) == "Copied")

        #expect(L10n.Inspector.goToSource(language: .zhHans) == "前往来源")
        #expect(L10n.Inspector.goToSource(language: .zhHant) == "前往來源")
        #expect(L10n.Inspector.goToSource(language: .en) == "Go to Source")

        #expect(L10n.Inspector.quoteTitle(language: .zhHans) == "捕获摘录")
        #expect(L10n.Inspector.quoteTitle(language: .zhHant) == "擷取摘錄")
        #expect(L10n.Inspector.quoteTitle(language: .en) == "Captured Passage")

        #expect(L10n.Inspector.noteTitle(language: .zhHans) == "批注")
        #expect(L10n.Inspector.noteTitle(language: .zhHant) == "批註")
        #expect(L10n.Inspector.noteTitle(language: .en) == "Annotation")

        #expect(L10n.Inspector.tagsTitle(language: .zhHans) == "标签")
        #expect(L10n.Inspector.tagsTitle(language: .zhHant) == "標籤")
        #expect(L10n.Inspector.tagsTitle(language: .en) == "Tags")

        #expect(L10n.Inspector.sourceInfoTitle(language: .zhHans) == "来源信息")
        #expect(L10n.Inspector.sourceInfoTitle(language: .zhHant) == "來源資訊")
        #expect(L10n.Inspector.sourceInfoTitle(language: .en) == "Source Info")

        #expect(L10n.Inspector.sourceTitleFieldLabel(language: .zhHans) == "标题")
        #expect(L10n.Inspector.sourceTitleFieldLabel(language: .zhHant) == "標題")
        #expect(L10n.Inspector.sourceTitleFieldLabel(language: .en) == "Title")

        #expect(L10n.Inspector.openLink(language: .zhHans) == "打开链接")
        #expect(L10n.Inspector.openLink(language: .zhHant) == "開啟連結")
        #expect(L10n.Inspector.openLink(language: .en) == "Open Link")

        #expect(L10n.Inspector.localFileLabel(language: .zhHans) == "本地文件")
        #expect(L10n.Inspector.localFileLabel(language: .zhHant) == "本機檔案")
        #expect(L10n.Inspector.localFileLabel(language: .en) == "Local File")

        #expect(L10n.Inspector.openFile(language: .zhHans) == "打开文件")
        #expect(L10n.Inspector.openFile(language: .zhHant) == "開啟檔案")
        #expect(L10n.Inspector.openFile(language: .en) == "Open File")

        // Settings
        #expect(L10n.Settings.generalAndAppearanceSection(language: .zhHans) == "通用与外观")
        #expect(L10n.Settings.generalAndAppearanceSection(language: .zhHant) == "一般與外觀")
        #expect(L10n.Settings.generalAndAppearanceSection(language: .en) == "General & Appearance")

        #expect(L10n.Settings.languageLabel(language: .zhHans) == "界面语言")
        #expect(L10n.Settings.languageLabel(language: .zhHant) == "介面語言")
        #expect(L10n.Settings.languageLabel(language: .en) == "Language")

        #expect(L10n.Settings.restartButton(language: .zhHans) == "重新启动")
        #expect(L10n.Settings.restartButton(language: .zhHant) == "重新啟動")
        #expect(L10n.Settings.restartButton(language: .en) == "Restart")

        #expect(L10n.Settings.revealInFinder(language: .zhHans) == "在 Finder 中显示")
        #expect(L10n.Settings.revealInFinder(language: .zhHant) == "在 Finder 中顯示")
        #expect(L10n.Settings.revealInFinder(language: .en) == "Reveal in Finder")

        // Onboarding
        #expect(L10n.Onboarding.windowTitle(language: .zhHans) == "欢迎使用 JustHighlights")
        #expect(L10n.Onboarding.windowTitle(language: .zhHant) == "歡迎使用 JustHighlights")
        #expect(L10n.Onboarding.windowTitle(language: .en) == "Welcome to JustHighlights")

        #expect(L10n.Onboarding.stepAccessibility(language: .zhHans) == "1. 辅助功能权限")
        #expect(L10n.Onboarding.stepAccessibility(language: .zhHant) == "1. 輔助使用權限")
        #expect(L10n.Onboarding.stepAccessibility(language: .en) == "1. Accessibility")

        #expect(L10n.Onboarding.stepShortcutsAndPractice(language: .zhHans) == "2. 快捷键确认与试抓")
        #expect(L10n.Onboarding.stepShortcutsAndPractice(language: .zhHant) == "2. 快速鍵確認與試抓")
        #expect(L10n.Onboarding.stepShortcutsAndPractice(language: .en) == "2. Shortcuts & Practice")

        #expect(L10n.Onboarding.finishButton(language: .zhHans) == "完成并开始使用")
        #expect(L10n.Onboarding.finishButton(language: .zhHant) == "完成並開始使用")
        #expect(L10n.Onboarding.finishButton(language: .en) == "Finish & Get Started")

        // Multi-argument positional formatters & pluralization
        #expect(
            L10n.Sidebar.mergeSingleSubtitle(sourceTitle: "Book A", highlightCount: 1, language: .en)
                == "Move 1 highlight from \"Book A\" into the target source and delete the original source."
        )
        #expect(
            L10n.Sidebar.mergeSingleSubtitle(sourceTitle: "Book A", highlightCount: 4, language: .en)
                == "Move 4 highlights from \"Book A\" into the target source and delete the original source."
        )
        #expect(
            L10n.Sidebar.mergeSingleSubtitle(sourceTitle: "Book A", highlightCount: 4, language: .zhHans)
                == "将「Book A」中的 4 条高亮迁移到目标来源，并删除原来源。"
        )
        #expect(
            L10n.Sidebar.mergeSingleSubtitle(sourceTitle: "Book A", highlightCount: 4, language: .zhHant)
                == "將「Book A」中的 4 則高亮遷移到目標來源，並刪除原來源。"
        )
        #expect(
            L10n.Sidebar.mergeMultipleSubtitleSelected(movingSourceCount: 1, movingHighlightCount: 1, language: .en)
                == "Choose a target source to keep. 1 highlight from the other 1 source will be moved into it, and the original source will be deleted."
        )
        #expect(
            L10n.Sidebar.mergeMultipleSubtitleSelected(movingSourceCount: 2, movingHighlightCount: 5, language: .en)
                == "Choose a target source to keep. 5 highlights from the other 2 sources will be moved into it, and the original sources will be deleted."
        )
        #expect(
            L10n.Sidebar.deleteSingleSourceMessage(sourceTitle: "Paper", highlightCount: 1, language: .en)
                == "Are you sure you want to delete \"Paper\" and its 1 highlight? This action cannot be undone."
        )
        #expect(
            L10n.Sidebar.deleteMultipleSourcesMessage(sourceCount: 3, highlightCount: 2, language: .zhHant)
                == "確定要刪除所選的 3 個來源及其包含的 2 則高亮嗎？此動作無法復原。"
        )

        // Unknown key fallback returns key itself
        #expect(AppLocalization.string("nonexistent.test.key", language: .zhHans) == "nonexistent.test.key")

        // withLanguage temporary switch and restore semantics
        let original = AppLocalization.activeLanguage
        defer { AppLocalization.setActiveLanguage(original) }

        AppLocalization.setActiveLanguage(.zhHans)
        #expect(AppLocalization.activeLanguage == .zhHans)
        #expect(L10n.MainWindow.exportButton() == "导出 Markdown")

        let nestedResult = AppLocalization.withLanguage(.en) {
            #expect(AppLocalization.activeLanguage == .en)
            return L10n.MainWindow.exportButton()
        }
        #expect(nestedResult == "Export Markdown")
        #expect(AppLocalization.activeLanguage == .zhHans)
        #expect(L10n.MainWindow.exportButton() == "导出 Markdown")
    }

    @Test("Stitch Sage Archive aligned copy and all new tri-lingual keys resolve accurately")
    func stitchAlignedAndNewTriLingualKeys() {
        // Remaining aligned keys
        #expect(L10n.MenuBar.accessibilityGranted(language: .en) == "Ready")
        #expect(L10n.MenuBar.accessibilityGranted(language: .zhHans) == "已就绪")
        #expect(L10n.MenuBar.accessibilityGranted(language: .zhHant) == "已就緒")

        #expect(L10n.MenuBar.openMainWindow(language: .en) == "Open Library")
        #expect(L10n.MenuBar.openMainWindow(language: .zhHans) == "打开资料库")
        #expect(L10n.MenuBar.openMainWindow(language: .zhHant) == "開啟資料庫")

        #expect(L10n.QuickNote.windowTitle(language: .en) == "Quick Note")
        #expect(L10n.QuickNote.windowTitle(language: .zhHans) == "快捷批注")
        #expect(L10n.QuickNote.windowTitle(language: .zhHant) == "快速批註")

        #expect(L10n.Settings.quickSaveLabel(language: .en) == "Quick Save")
        #expect(L10n.Settings.quickSaveLabel(language: .zhHans) == "静默快存")
        #expect(L10n.Settings.quickSaveLabel(language: .zhHant) == "靜默快存")

        #expect(L10n.Settings.captureWithNoteLabel(language: .en) == "Capture with Note")
        #expect(L10n.Settings.captureWithNoteLabel(language: .zhHans) == "捕获并批注")
        #expect(L10n.Settings.captureWithNoteLabel(language: .zhHant) == "擷取並批註")

        // New App & Sidebar keys
        #expect(L10n.App.close(language: .en) == "Close")
        #expect(L10n.App.close(language: .zhHans) == "关闭")
        #expect(L10n.App.close(language: .zhHant) == "關閉")

        #expect(L10n.App.toggleSidebar(language: .en) == "Toggle Sidebar")
        #expect(L10n.App.toggleSidebar(language: .zhHans) == "切换侧边栏")
        #expect(L10n.App.toggleSidebar(language: .zhHant) == "切換側邊欄")

        #expect(L10n.App.searchHighlights(language: .en) == "Search Highlights…")
        #expect(L10n.App.searchHighlights(language: .zhHans) == "搜索摘录…")
        #expect(L10n.App.searchHighlights(language: .zhHant) == "搜尋摘錄…")

        #expect(L10n.Sidebar.librarySection(language: .en) == "Library")
        #expect(L10n.Sidebar.librarySection(language: .zhHans) == "资料库")
        #expect(L10n.Sidebar.librarySection(language: .zhHant) == "資料庫")

        #expect(L10n.Sidebar.filterPlaceholder(language: .en) == "Filter sources & tags…")
        #expect(L10n.Sidebar.filterPlaceholder(language: .zhHans) == "筛选来源与标签…")
        #expect(L10n.Sidebar.filterPlaceholder(language: .zhHant) == "篩選來源與標籤…")

        #expect(L10n.Sidebar.toggleHideHelp(language: .en) == "Hide Sidebar (⌘⌥S)")
        #expect(L10n.Sidebar.toggleHideHelp(language: .zhHans) == "隐藏侧边栏 (⌘⌥S)")
        #expect(L10n.Sidebar.toggleHideHelp(language: .zhHant) == "隱藏側邊欄 (⌘⌥S)")

        #expect(L10n.Sidebar.toggleShowHelp(language: .en) == "Show Sidebar (⌘⌥S)")
        #expect(L10n.Sidebar.toggleShowHelp(language: .zhHans) == "显示侧边栏 (⌘⌥S)")
        #expect(L10n.Sidebar.toggleShowHelp(language: .zhHant) == "顯示側邊欄 (⌘⌥S)")

        #expect(L10n.Sidebar.shortcutHint(language: .en) == "Sidebar: ⌘⌥S")
        #expect(L10n.Sidebar.shortcutHint(language: .zhHans) == "侧边栏：⌘⌥S")
        #expect(L10n.Sidebar.shortcutHint(language: .zhHant) == "側邊欄：⌘⌥S")

        #expect(L10n.Sidebar.footerCaptureShortcut("⌥⇧H", language: .en) == "Capture ⌥⇧H")
        #expect(L10n.Sidebar.footerCaptureShortcut("⌥⇧H", language: .zhHans) == "捕获 ⌥⇧H")
        #expect(L10n.Sidebar.footerCaptureShortcut("⌥⇧H", language: .zhHant) == "擷取 ⌥⇧H")

        #expect(L10n.Sidebar.sourceActionsHelp(language: .en) == "Source Actions")
        #expect(L10n.Sidebar.sourceActionsHelp(language: .zhHans) == "来源操作")
        #expect(L10n.Sidebar.sourceActionsHelp(language: .zhHant) == "來源操作")

        #expect(L10n.Sidebar.renameSubtitle(1, language: .en) == "Updates the display title across all 1 highlight from this source.")
        #expect(L10n.Sidebar.renameSubtitle(8, language: .en) == "Updates the display title across all 8 highlights from this source.")
        #expect(L10n.Sidebar.renameSubtitle(8, language: .zhHans) == "将同步更新该来源下全部 8 条高亮的显示标题。")
        #expect(L10n.Sidebar.renameSubtitle(8, language: .zhHant) == "將同步更新此來源下全部 8 則高亮的顯示標題。")

        // New MainWindow collapsed filter keys
        #expect(L10n.MainWindow.collapsedAllSources(language: .en) == "All Sources")
        #expect(L10n.MainWindow.collapsedAllSources(language: .zhHans) == "全部来源")
        #expect(L10n.MainWindow.collapsedAllSources(language: .zhHant) == "全部來源")

        #expect(L10n.MainWindow.collapsedFilterSourcesPlaceholder(language: .en) == "Filter sources…")
        #expect(L10n.MainWindow.collapsedFilterSourcesPlaceholder(language: .zhHans) == "筛选来源…")
        #expect(L10n.MainWindow.collapsedFilterSourcesPlaceholder(language: .zhHant) == "篩選來源…")

        #expect(L10n.MainWindow.collapsedAllTags(language: .en) == "All Tags")
        #expect(L10n.MainWindow.collapsedAllTags(language: .zhHans) == "全部标签")
        #expect(L10n.MainWindow.collapsedAllTags(language: .zhHant) == "全部標籤")

        // New Inspector keys
        #expect(L10n.Inspector.noteAutoSaved(language: .en) == "Auto-saved")
        #expect(L10n.Inspector.noteAutoSaved(language: .zhHans) == "自动保存")
        #expect(L10n.Inspector.noteAutoSaved(language: .zhHant) == "自動儲存")

        #expect(L10n.Inspector.addTagButton(language: .en) == "Add Tag")
        #expect(L10n.Inspector.addTagButton(language: .zhHans) == "添加标签")
        #expect(L10n.Inspector.addTagButton(language: .zhHant) == "新增標籤")

        // New Board keys
        #expect(L10n.Board.title(language: .en) == "Board View")
        #expect(L10n.Board.title(language: .zhHans) == "看板视图")
        #expect(L10n.Board.title(language: .zhHant) == "看板檢視")

        #expect(L10n.Board.cardCount(1, language: .en) == "1 card")
        #expect(L10n.Board.cardCount(3, language: .en) == "3 cards")
        #expect(L10n.Board.cardCount(3, language: .zhHans) == "3 张卡片")
        #expect(L10n.Board.cardCount(3, language: .zhHant) == "3 張卡片")

        #expect(L10n.Board.dragHintShort(language: .en) == "Drag same-source cards to merge · Double-click to quick edit")
        #expect(L10n.Board.dragHintShort(language: .zhHans) == "拖拽同来源卡片合并 · 双击快速编辑")
        #expect(L10n.Board.dragHintShort(language: .zhHant) == "拖曳同來源卡片合併 · 連按兩下快速編輯")

        #expect(L10n.Board.undoBadge(language: .en) == "Undo ⌘Z")
        #expect(L10n.Board.undoBadge(language: .zhHans) == "撤销 ⌘Z")
        #expect(L10n.Board.undoBadge(language: .zhHant) == "復原 ⌘Z")

        // New QuickEdit keys
        #expect(L10n.QuickEdit.noteOptional(language: .en) == "Optional")
        #expect(L10n.QuickEdit.noteOptional(language: .zhHans) == "可选")
        #expect(L10n.QuickEdit.noteOptional(language: .zhHant) == "選填")

        #expect(L10n.QuickEdit.tagsSuggestedLabel(language: .en) == "Suggested:")
        #expect(L10n.QuickEdit.tagsSuggestedLabel(language: .zhHans) == "推荐标签：")
        #expect(L10n.QuickEdit.tagsSuggestedLabel(language: .zhHant) == "推薦標籤：")

        #expect(L10n.QuickEdit.saveChanges(language: .en) == "Save Changes")
        #expect(L10n.QuickEdit.saveChanges(language: .zhHans) == "保存更改")
        #expect(L10n.QuickEdit.saveChanges(language: .zhHant) == "儲存變更")

        // New Toast & QuickNote keys
        #expect(L10n.Toast.savedTitle(language: .en) == "Highlight Saved")
        #expect(L10n.Toast.savedTitle(language: .zhHans) == "高亮已保存")
        #expect(L10n.Toast.savedTitle(language: .zhHant) == "高亮已儲存")

        #expect(L10n.Toast.noticeReveal(language: .en) == "Reveal")
        #expect(L10n.Toast.noticeReveal(language: .zhHans) == "查看")
        #expect(L10n.Toast.noticeReveal(language: .zhHant) == "檢視")

        #expect(L10n.QuickNote.quoteShowFull(language: .en) == "Show full")
        #expect(L10n.QuickNote.quoteShowFull(language: .zhHans) == "展开全文")
        #expect(L10n.QuickNote.quoteShowFull(language: .zhHant) == "展開全文")

        #expect(L10n.QuickNote.quoteCollapse(language: .en) == "Collapse")
        #expect(L10n.QuickNote.quoteCollapse(language: .zhHans) == "收起")
        #expect(L10n.QuickNote.quoteCollapse(language: .zhHant) == "收起")

        #expect(L10n.QuickNote.sourceTitleLabel(language: .en) == "Source Title")
        #expect(L10n.QuickNote.sourceTitleLabel(language: .zhHans) == "来源标题")
        #expect(L10n.QuickNote.sourceTitleLabel(language: .zhHant) == "來源標題")

        // New Settings keys
        #expect(L10n.Settings.headerTitle(language: .en) == "Settings")
        #expect(L10n.Settings.headerTitle(language: .zhHans) == "偏好设置")
        #expect(L10n.Settings.headerTitle(language: .zhHant) == "偏好設定")

        #expect(L10n.Settings.headerSubtitle(language: .en) == "JustHighlights · Preferences")
        #expect(L10n.Settings.headerSubtitle(language: .zhHans) == "JustHighlights · 偏好设置")
        #expect(L10n.Settings.headerSubtitle(language: .zhHant) == "JustHighlights · 偏好設定")

        #expect(L10n.Settings.backToLibrary(language: .en) == "Back to Library")
        #expect(L10n.Settings.backToLibrary(language: .zhHans) == "返回资料库")
        #expect(L10n.Settings.backToLibrary(language: .zhHant) == "返回資料庫")

        #expect(L10n.Settings.cleanPDFLineBreaksDescription(language: .en) == "Automatically unwrap hard line breaks and hyphenation from PDFs")
        #expect(L10n.Settings.cleanPDFLineBreaksDescription(language: .zhHans) == "自动合并 PDF 中的硬换行与断词连字符")
        #expect(L10n.Settings.cleanPDFLineBreaksDescription(language: .zhHant) == "自動合併 PDF 中的硬換行與斷詞連字號")

        #expect(L10n.Settings.showDockIconDescription(language: .en) == "Keep JustHighlights visible in the macOS Dock and Cmd+Tab switcher")
        #expect(L10n.Settings.showDockIconDescription(language: .zhHans) == "在 macOS 程序坞与 Command+Tab 切换器中显示图标")
        #expect(L10n.Settings.showDockIconDescription(language: .zhHant) == "在 macOS Dock 與 Command+Tab 切換器中顯示圖示")

        #expect(L10n.Settings.setupGuidePrompt(language: .en) == "Need to review the two-step permission walkthrough?")
        #expect(L10n.Settings.setupGuidePrompt(language: .zhHans) == "需要重新查看两步权限配置引导吗？")
        #expect(L10n.Settings.setupGuidePrompt(language: .zhHant) == "需要重新檢視兩步驟權限設定引導嗎？")

        #expect(L10n.Settings.storagePathLabel(language: .en) == "SQLite Library Path")
        #expect(L10n.Settings.storagePathLabel(language: .zhHans) == "SQLite 资料库路径")
        #expect(L10n.Settings.storagePathLabel(language: .zhHant) == "SQLite 資料庫路徑")
    }

    @Test("L10n exposes orthogonal filter and filtered empty-state strings across all languages")
    func orthogonalFilterAndFilteredEmptyStateStrings() {
        #expect(L10n.MainWindow.selectedTagsHeader(1, language: .en) == "1 Selected Tag")
        #expect(L10n.MainWindow.selectedTagsHeader(2, language: .en) == "2 Selected Tags")
        #expect(L10n.MainWindow.selectedTagsHeader(1, language: .zhHans) == "已选 1 个标签")
        #expect(L10n.MainWindow.selectedTagsHeader(2, language: .zhHans) == "已选 2 个标签")
        #expect(L10n.MainWindow.selectedTagsHeader(1, language: .zhHant) == "已選 1 個標籤")
        #expect(L10n.MainWindow.selectedTagsHeader(2, language: .zhHant) == "已選 2 個標籤")

        #expect(L10n.MainWindow.clearAllFilters(language: .en) == "Clear")
        #expect(L10n.MainWindow.clearAllFilters(language: .zhHans) == "清除")
        #expect(L10n.MainWindow.clearAllFilters(language: .zhHant) == "清除")

        #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .en) == "Remove filter #AI")
        #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .zhHans) == "移除筛选 #AI")
        #expect(L10n.MainWindow.removeFilterAccessibility("#AI", language: .zhHant) == "移除篩選 #AI")

        #expect(L10n.HighlightList.emptyFilteredTitle(language: .en) == "No Matching Highlights")
        #expect(L10n.HighlightList.emptyFilteredTitle(language: .zhHans) == "没有符合筛选条件的高亮")
        #expect(L10n.HighlightList.emptyFilteredTitle(language: .zhHant) == "沒有符合篩選條件的高亮")

        #expect(
            L10n.HighlightList.emptyFilteredDescription(language: .en)
                == "Try removing a source, tag, or annotation filter to see more highlights."
        )
        #expect(
            L10n.HighlightList.emptyFilteredDescription(language: .zhHans)
                == "尝试移除部分来源、标签或批注筛选条件以查看更多高亮。"
        )
        #expect(
            L10n.HighlightList.emptyFilteredDescription(language: .zhHant)
                == "請嘗試移除部分來源、標籤或批註篩選條件以檢視更多高亮。"
        )

        #expect(L10n.HighlightList.clearFiltersButton(language: .en) == "Clear Filters")
        #expect(L10n.HighlightList.clearFiltersButton(language: .zhHans) == "清除筛选条件")
        #expect(L10n.HighlightList.clearFiltersButton(language: .zhHant) == "清除篩選條件")
    }

    // MARK: - Helpers

    private func extractFormatSignature(
        from template: String,
        key: String,
        language: ResolvedLanguage
    ) throws -> [Int: String] {
        // Strip escaped literal percent signs first so "%%d" is not misclassified.
        let sanitized = template.replacingOccurrences(of: "%%", with: "")
        let regex = try NSRegularExpression(
            pattern: #"%(\d+\$)?((?:ll|l|h|hh|z|t)?[@dDuUxXoOfFeEgGcCsSp])"#
        )
        let range = NSRange(sanitized.startIndex..<sanitized.endIndex, in: sanitized)
        let matches = regex.matches(in: sanitized, range: range)

        var signature: [Int: String] = [:]
        var nextImplicitIndex = 1
        var sawPositional = false
        var sawImplicit = false

        for match in matches {
            let typeRange = try #require(Range(match.range(at: 2), in: sanitized))
            let typeToken = String(sanitized[typeRange])

            let index: Int
            if let posRange = Range(match.range(at: 1), in: sanitized) {
                sawPositional = true
                let posDigits = sanitized[posRange].dropLast() // drop "$"
                index = try #require(
                    Int(posDigits),
                    "Invalid positional index in '\(key)' (\(language.rawValue))"
                )
            } else {
                sawImplicit = true
                index = nextImplicitIndex
                nextImplicitIndex += 1
            }

            if let existing = signature[index] {
                #expect(
                    existing == typeToken,
                    "Conflicting format types at arg \(index) in '\(key)' (\(language.rawValue))"
                )
            } else {
                signature[index] = typeToken
            }
        }

        #expect(
            !(sawPositional && sawImplicit),
            "Mixed positional and implicit format specifiers in '\(key)' (\(language.rawValue))"
        )
        return signature
    }
}
