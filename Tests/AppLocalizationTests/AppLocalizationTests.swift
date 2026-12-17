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
        #expect(L10n.MainWindow.exportButton(language: .zhHans) == "导出")
        #expect(L10n.MainWindow.exportButton(language: .zhHant) == "匯出")
        #expect(L10n.MainWindow.exportButton(language: .en) == "Export")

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

        #expect(L10n.Sidebar.unannotated(language: .zhHans) == "无批注")
        #expect(L10n.Sidebar.unannotated(language: .zhHant) == "無批註")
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

        #expect(L10n.Inspector.quoteTitle(language: .zhHans) == "高亮正文")
        #expect(L10n.Inspector.quoteTitle(language: .zhHant) == "高亮內文")
        #expect(L10n.Inspector.quoteTitle(language: .en) == "Highlight Text")

        #expect(L10n.Inspector.noteTitle(language: .zhHans) == "批注")
        #expect(L10n.Inspector.noteTitle(language: .zhHant) == "批註")
        #expect(L10n.Inspector.noteTitle(language: .en) == "Note")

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
        #expect(L10n.MainWindow.exportButton() == "导出")

        let nestedResult = AppLocalization.withLanguage(.en) {
            #expect(AppLocalization.activeLanguage == .en)
            return L10n.MainWindow.exportButton()
        }
        #expect(nestedResult == "Export")
        #expect(AppLocalization.activeLanguage == .zhHans)
        #expect(L10n.MainWindow.exportButton() == "导出")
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
