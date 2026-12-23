import Foundation

public enum L10n {
    // MARK: - App & Common Actions

    public enum App {
        public static func openMainWindow(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.open_main_window", language: language)
        }

        public static func toggleSidebar(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.menu.toggle_sidebar", language: language)
        }

        public static func searchHighlights(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.menu.search_highlights", language: language)
        }

        public static func followSystem(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.language.follow_system", language: language)
        }

        public static func cancel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.action.cancel", language: language)
        }

        public static func save(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.action.save", language: language)
        }

        public static func delete(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.action.delete", language: language)
        }

        public static func merge(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.action.merge", language: language)
        }

        public static func close(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("app.action.close", language: language)
        }
    }

    // MARK: - Settings

    public enum Settings {
        public static func headerTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.header.title", language: language)
        }

        public static func headerSubtitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.header.subtitle", language: language)
        }

        public static func backToLibrary(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.header.back_to_library", language: language)
        }

        public static func globalShortcutsSection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.section.global_shortcuts", language: language)
        }

        public static func quickSaveLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.shortcut.quick_save", language: language)
        }

        public static func captureWithNoteLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.shortcut.capture_with_note", language: language)
        }

        public static func generalAndAppearanceSection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.section.general_and_appearance", language: language)
        }

        public static func languageLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.language.label", language: language)
        }

        public static func restartHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.language.restart_hint", language: language)
        }

        public static func restartButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.language.restart_button", language: language)
        }

        public static func cleanPDFLineBreaksToggle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.toggle.clean_pdf_line_breaks", language: language)
        }

        public static func cleanPDFLineBreaksDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.toggle.clean_pdf_line_breaks_description", language: language)
        }

        public static func showDockIconToggle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.toggle.show_dock_icon", language: language)
        }

        public static func showDockIconDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.toggle.show_dock_icon_description", language: language)
        }

        public static func accessibilitySection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.section.accessibility", language: language)
        }

        public static func accessibilityGranted(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.granted", language: language)
        }

        public static func accessibilityNotGranted(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.not_granted", language: language)
        }

        public static func accessibilityGrantedDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.granted_description", language: language)
        }

        public static func accessibilityNotGrantedDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.not_granted_description", language: language)
        }

        public static func openSystemSettingsButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.open_system_settings", language: language)
        }

        public static func openSetupGuideButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.open_setup_guide", language: language)
        }

        public static func setupGuidePrompt(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.accessibility.setup_guide_prompt", language: language)
        }

        public static func localStorageSection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.section.local_storage", language: language)
        }

        public static func storagePathLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.storage.path_label", language: language)
        }

        public static func revealInFinder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("settings.storage.reveal_in_finder", language: language)
        }
    }

    // MARK: - Onboarding

    public enum Onboarding {
        public static func windowTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.window_title", language: language)
        }

        public static func subtitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.subtitle", language: language)
        }

        public static func stepAccessibility(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.step.accessibility", language: language)
        }

        public static func stepShortcutsAndPractice(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.step.shortcuts_and_practice", language: language)
        }

        public static func accessibilityTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.title", language: language)
        }

        public static func accessibilityDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.description", language: language)
        }

        public static func accessibilityGrantedTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.granted_title", language: language)
        }

        public static func accessibilityGrantedDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.granted_description", language: language)
        }

        public static func accessibilityNotGrantedTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.not_granted_title", language: language)
        }

        public static func accessibilityNotGrantedDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.not_granted_description", language: language)
        }

        public static func openSystemSettingsButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.open_system_settings", language: language)
        }

        public static func automationTip(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.accessibility.automation_tip", language: language)
        }

        public static func shortcutsTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.shortcuts.title", language: language)
        }

        public static func quickSaveTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.shortcuts.quick_save_title", language: language)
        }

        public static func quickSaveDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.shortcuts.quick_save_description", language: language)
        }

        public static func captureWithNoteTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.shortcuts.capture_with_note_title", language: language)
        }

        public static func captureWithNoteDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.shortcuts.capture_with_note_description", language: language)
        }

        public static func samplePrompt(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.practice.prompt", language: language)
        }

        public static func capturedBadge(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.practice.captured_badge", language: language)
        }

        public static func samplePassage(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.practice.sample_passage", language: language)
        }

        public static func backButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.button.back", language: language)
        }

        public static func nextButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.button.next", language: language)
        }

        public static func finishButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.button.finish", language: language)
        }

        public static func languageMenuTooltip(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("onboarding.language.tooltip", language: language)
        }
    }

    // MARK: - Menu Bar

    public enum MenuBar {
        public static func accessibilityGranted(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.accessibility.granted", language: language)
        }

        public static func accessibilityNotGranted(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.accessibility.not_granted", language: language)
        }

        public static func accessibilityNotGrantedHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.accessibility.not_granted_help", language: language)
        }

        public static func recentHighlightsTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.recent.title", language: language)
        }

        public static func clickToCopyHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.recent.click_to_copy", language: language)
        }

        public static func recentHighlightsEmpty(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.recent.empty", language: language)
        }

        public static func copied(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.copied", language: language)
        }

        public static func openMainWindow(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.action.open_main_window", language: language)
        }

        public static func settings(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.action.settings", language: language)
        }

        public static func quit(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("menubar.action.quit", language: language)
        }
    }

    // MARK: - Main Window

    public enum MainWindow {
        public static func highlightCount(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1 ? "main_window.highlight_count_one" : "main_window.highlight_count_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func listMode(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.view_mode.list", language: language)
        }

        public static func boardMode(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.view_mode.board", language: language)
        }

        public static func toggleViewModeHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.view_mode.toggle_help", language: language)
        }

        public static func exportButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.export.button", language: language)
        }

        public static func exportHelpSingle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.export.help.single", language: language)
        }

        public static func exportHelpMultiple(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.export.help.multiple", language: language)
        }

        public static func exportHelpAll(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.export.help.all", language: language)
        }

        public static func hideInspectorHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.inspector.hide_help", language: language)
        }

        public static func showInspectorHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.inspector.show_help", language: language)
        }

        public static func searchPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.search.placeholder", language: language)
        }

        public static func sourceHeaderFallback(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.header.source_fallback", language: language)
        }

        public static func tagHeaderFallback(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.header.tag_fallback", language: language)
        }

        public static func selectedSourcesHeader(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "main_window.header.selected_sources_one"
                : "main_window.header.selected_sources_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func selectedTagsHeader(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "main_window.header.selected_tags_one"
                : "main_window.header.selected_tags_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func clearAllFilters(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.filter.clear_all", language: language)
        }

        public static func removeFilterAccessibility(_ label: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("main_window.filter.remove_accessibility", language: language, label)
        }

        public static func collapsedAllSources(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.collapsed.all_sources", language: language)
        }

        public static func collapsedFilterSourcesPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.collapsed.filter_sources_placeholder", language: language)
        }

        public static func collapsedAllTags(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("main_window.collapsed.all_tags", language: language)
        }
    }

    // MARK: - Sidebar

    public enum Sidebar {
        public static func librarySection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.section.library", language: language)
        }

        public static func filterPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.filter.placeholder", language: language)
        }

        public static func toggleHideHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.toggle.hide_help", language: language)
        }

        public static func toggleShowHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.toggle.show_help", language: language)
        }

        public static func shortcutHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.shortcut_hint", language: language)
        }

        public static func footerCaptureShortcut(_ shortcut: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("sidebar.footer.capture_shortcut", language: language, shortcut)
        }

        public static func sourceActionsHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.source_actions.help", language: language)
        }

        public static func allHighlights(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.all_highlights", language: language)
        }

        public static func annotated(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.annotated", language: language)
        }

        public static func unannotated(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.unannotated", language: language)
        }

        public static func sourcesSection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.section.sources", language: language)
        }

        public static func tagsSection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.section.tags", language: language)
        }

        public static func emptySources(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.empty.sources", language: language)
        }

        public static func emptyTags(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.empty.tags", language: language)
        }

        public static func renameSource(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.rename_source", language: language)
        }

        public static func mergeIntoOther(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.merge_into_other", language: language)
        }

        public static func exportMarkdown(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.export_markdown", language: language)
        }

        public static func deleteSource(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.delete_source", language: language)
        }

        public static func mergeSelectedSources(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.merge_selected_sources", language: language)
        }

        public static func exportSelectedMarkdown(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.export_selected_markdown", language: language)
        }

        public static func deleteSelectedSources(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.menu.delete_selected_sources", language: language)
        }

        public static func renameSheetTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.rename.title", language: language)
        }

        public static func renameSubtitle(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "sidebar.rename.subtitle_one"
                : "sidebar.rename.subtitle_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func sourceTitlePlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.rename.placeholder", language: language)
        }

        public static func mergeSingleSheetTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.merge_single.title", language: language)
        }

        public static func mergeSingleSubtitle(
            sourceTitle: String,
            highlightCount: Int,
            language: ResolvedLanguage? = nil
        ) -> String {
            let key = highlightCount == 1
                ? "sidebar.merge_single.subtitle_one"
                : "sidebar.merge_single.subtitle_other"
            return AppLocalization.formatted(key, language: language, sourceTitle, highlightCount)
        }

        public static func candidateHighlightCount(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "sidebar.merge.candidate_count_one"
                : "sidebar.merge.candidate_count_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func mergeMultipleSheetTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.merge_multiple.title", language: language)
        }

        public static func mergeMultipleSubtitleUnselected(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.merge_multiple.subtitle_unselected", language: language)
        }

        public static func mergeMultipleSubtitleSelected(
            movingSourceCount: Int,
            movingHighlightCount: Int,
            language: ResolvedLanguage? = nil
        ) -> String {
            let key: String
            switch (movingSourceCount == 1, movingHighlightCount == 1) {
            case (true, true):
                key = "sidebar.merge_multiple.subtitle_s1_h1"
            case (true, false):
                key = "sidebar.merge_multiple.subtitle_s1_hother"
            case (false, true):
                key = "sidebar.merge_multiple.subtitle_sother_h1"
            case (false, false):
                key = "sidebar.merge_multiple.subtitle_sother_hother"
            }
            return AppLocalization.formatted(key, language: language, movingSourceCount, movingHighlightCount)
        }

        public static func deleteSourceAlertTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.delete_source.title", language: language)
        }

        public static func deleteSourcesAlertTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("sidebar.delete_sources.title", language: language)
        }

        public static func deleteSingleSourceMessage(
            sourceTitle: String,
            highlightCount: Int,
            language: ResolvedLanguage? = nil
        ) -> String {
            let key = highlightCount == 1
                ? "sidebar.delete_source.message_one"
                : "sidebar.delete_source.message_other"
            return AppLocalization.formatted(key, language: language, sourceTitle, highlightCount)
        }

        public static func deleteMultipleSourcesMessage(
            sourceCount: Int,
            highlightCount: Int,
            language: ResolvedLanguage? = nil
        ) -> String {
            let key = highlightCount == 1
                ? "sidebar.delete_sources.message_one"
                : "sidebar.delete_sources.message_other"
            return AppLocalization.formatted(key, language: language, sourceCount, highlightCount)
        }
    }

    // MARK: - Highlight List

    public enum HighlightList {
        public static func mergeSelected(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.menu.merge_selected", language: language)
        }

        public static func copyText(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.menu.copy_text", language: language)
        }

        public static func deleteHighlight(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.menu.delete_highlight", language: language)
        }

        public static func deleteSelectedHighlights(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.menu.delete_selected", language: language)
        }

        public static func deleteSingleMessage(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.delete_single.message", language: language)
        }

        public static func deleteMultipleMessage(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "highlight_list.delete_multiple.message_one"
                : "highlight_list.delete_multiple.message_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func emptySearchTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.search_title", language: language)
        }

        public static func emptyTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.title", language: language)
        }

        public static func emptySearchDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.search_description", language: language)
        }

        public static func emptyDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.description", language: language)
        }

        public static func clearSearchButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.clear_search", language: language)
        }

        public static func emptyFilteredTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.filtered_title", language: language)
        }

        public static func emptyFilteredDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.filtered_description", language: language)
        }

        public static func clearFiltersButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("highlight_list.empty.clear_filters", language: language)
        }
    }

    // MARK: - Board

    public enum Board {
        public static func title(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.title", language: language)
        }

        public static func cardCount(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "board.card_count_one"
                : "board.card_count_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func dragHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.hint", language: language)
        }

        public static func dragHintShort(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.drag_hint_short", language: language)
        }

        public static func undoBadge(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.undo_badge", language: language)
        }

        public static func quickEdit(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.menu.quick_edit", language: language)
        }

        public static func dropToMergeBadge(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.drop_badge", language: language)
        }

        public static func emptyTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.empty.title", language: language)
        }

        public static func emptySearchDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.empty.search_description", language: language)
        }

        public static func returnToListButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("board.empty.return_to_list", language: language)
        }
    }

    // MARK: - Inspector

    public enum Inspector {
        public static func emptyTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.empty.title", language: language)
        }

        public static func emptyDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.empty.description", language: language)
        }

        public static func multiSelectedCount(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "inspector.multi.selected_count_one"
                : "inspector.multi.selected_count_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func multiMergeDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.multi.merge_description", language: language)
        }

        public static func copyText(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.copy_text", language: language)
        }

        public static func copied(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.copied", language: language)
        }

        public static func goToSource(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.go_to_source", language: language)
        }

        public static func goToSourceHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.go_to_source_help", language: language)
        }

        public static func deleteHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.delete_help", language: language)
        }

        public static func deleteAccessibilityLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.action.delete_accessibility_label", language: language)
        }

        public static func quoteTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.section.quote", language: language)
        }

        public static func noteTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.section.note", language: language)
        }

        public static func noteAutoSaved(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.note.auto_saved", language: language)
        }

        public static func notePlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.note.placeholder", language: language)
        }

        public static func tagsTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.section.tags", language: language)
        }

        public static func addTagPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.tags.placeholder", language: language)
        }

        public static func addTagButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.tags.add_button", language: language)
        }

        public static func sourceInfoTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.section.source_info", language: language)
        }

        public static func sourceTitleFieldLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.title_label", language: language)
        }

        public static func sourceTitlePlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.title_placeholder", language: language)
        }

        public static func urlLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.url_label", language: language)
        }

        public static func urlPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.url_placeholder", language: language)
        }

        public static func openLink(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.open_link", language: language)
        }

        public static func localFileLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.local_file_label", language: language)
        }

        public static func fileMissingBadge(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.file_missing_badge", language: language)
        }

        public static func relocateFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.relocate_file", language: language)
        }

        public static func linkFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.link_file", language: language)
        }

        public static func openFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.open_file", language: language)
        }

        public static func localFilePathPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.file_path_placeholder", language: language)
        }

        public static func fileMissingDescription(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("inspector.source.file_missing_description", language: language)
        }
    }

    // MARK: - Quick Edit Sheet

    public enum QuickEdit {
        public static func title(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.title", language: language)
        }

        public static func noteOptional(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.note.optional", language: language)
        }

        public static func tagsPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.tags.placeholder", language: language)
        }

        public static func tagsSuggestedLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.tags.suggested_label", language: language)
        }

        public static func saveChanges(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.action.save_changes", language: language)
        }

        public static func footerHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_edit.footer.hint", language: language)
        }
    }

    // MARK: - Quick Note Panel

    public enum QuickNote {
        public static func windowTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.window_title", language: language)
        }

        public static func sourceTitleLabel(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.section.source_title", language: language)
        }

        public static func sourceTitlePlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.source_title_placeholder", language: language)
        }

        public static func quoteShowFull(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.quote.show_full", language: language)
        }

        public static func quoteCollapse(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.quote.collapse", language: language)
        }

        public static func notePlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.note_placeholder", language: language)
        }

        public static func tagsPlaceholder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.tags_placeholder", language: language)
        }

        public static func footerHint(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.footer.hint", language: language)
        }

        public static func saveAndViewButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.action.save_and_view", language: language)
        }

        public static func saveAndViewHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("quick_note.action.save_and_view_help", language: language)
        }
    }

    // MARK: - Toast Panel

    public enum Toast {
        public static func savedTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("toast.saved.title", language: language)
        }

        public static func noticeReveal(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("toast.notice.reveal", language: language)
        }

        public static func openHighlightHelp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("toast.saved.open_help", language: language)
        }

        public static func undoButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("toast.saved.undo", language: language)
        }

        public static func addNoteButton(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("toast.saved.add_note", language: language)
        }
    }

    // MARK: - Notices & Errors

    public enum Notice {
        public static func emptySelection(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.empty_selection", language: language)
        }

        public static func duplicateSkipped(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.duplicate_skipped", language: language)
        }

        public static func differentSourcesMergeRejected(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.different_sources_merge_rejected", language: language)
        }

        public static func databaseFallbackInMemory(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.database_fallback_in_memory", language: language, detail)
        }

        public static func missingLocalFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.missing_local_file", language: language)
        }

        public static func relocatedLocalFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.relocated_local_file", language: language)
        }

        public static func exportedPrefix(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.exported_prefix", language: language)
        }

        public static func exportedFile(_ fileName: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.exported_file", language: language, fileName)
        }

        public static func exportedMarkdownFiles(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "notice.exported_markdown_files_one"
                : "notice.exported_markdown_files_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func clickToOpenFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.click_to_open_file", language: language)
        }

        public static func clickToOpenFolder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.click_to_open_folder", language: language)
        }

        public static func noSourcesToExport(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.no_sources_to_export", language: language)
        }

        public static func cannotOpenExportedFile(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.cannot_open_exported_file", language: language)
        }

        public static func cannotOpenExportedFolder(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("notice.cannot_open_exported_folder", language: language)
        }

        public static func loadHighlightsFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.load_highlights", language: language, detail)
        }

        public static func focusHighlightFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.focus_highlight", language: language, detail)
        }

        public static func saveHighlightFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.save_highlight", language: language, detail)
        }

        public static func deleteHighlightFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.delete_highlight", language: language, detail)
        }

        public static func renameSourceFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.rename_source", language: language, detail)
        }

        public static func updateSourceMetadataFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.update_source_metadata", language: language, detail)
        }

        public static func openLocalFileFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.open_local_file", language: language, detail)
        }

        public static func revealLocalFileFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.reveal_local_file", language: language, detail)
        }

        public static func relocateLocalFileFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.relocate_local_file", language: language, detail)
        }

        public static func mergeSourcesFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.merge_sources", language: language, detail)
        }

        public static func deleteSourcesFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.delete_sources", language: language, detail)
        }

        public static func exportFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.export_failed", language: language, detail)
        }

        public static func mergeHighlightsFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.merge_highlights", language: language, detail)
        }

        public static func undoMergeFailed(_ detail: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("notice.error.undo_merge", language: language, detail)
        }
    }

    // MARK: - Save / Open Panels

    public enum Panels {
        public static func exportSourceTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_source.title", language: language)
        }

        public static func exportSourcePrompt(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_source.prompt", language: language)
        }

        public static func exportAllTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_all.title", language: language)
        }

        public static func exportAllMessage(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_all.message", language: language)
        }

        public static func exportSelectedTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_selected.title", language: language)
        }

        public static func exportSelectedMessage(_ count: Int, language: ResolvedLanguage? = nil) -> String {
            let key = count == 1
                ? "panels.export_selected.message_one"
                : "panels.export_selected.message_other"
            return AppLocalization.formatted(key, language: language, count)
        }

        public static func exportHerePrompt(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.export_directory.prompt", language: language)
        }

        public static func choosePDFTitle(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.choose_pdf.title", language: language)
        }

        public static func choosePrompt(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("panels.choose_pdf.prompt", language: language)
        }
    }

    // MARK: - Storage Errors

    public enum StorageError {
        public static func highlightNotFound(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("storage_error.highlight_not_found", language: language)
        }

        public static func sourceNotFound(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("storage_error.source_not_found", language: language)
        }

        public static func invalidUUID(_ raw: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("storage_error.invalid_uuid", language: language, raw)
        }

        public static func invalidSourceKind(_ raw: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("storage_error.invalid_source_kind", language: language, raw)
        }

        public static func duplicateSourceCanonicalKey(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("storage_error.duplicate_source_canonical_key", language: language)
        }

        public static func invalidLocalFilePath(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("storage_error.invalid_local_file_path", language: language)
        }

        public static func notImplemented(_ feature: String, language: ResolvedLanguage? = nil) -> String {
            AppLocalization.formatted("storage_error.not_implemented", language: language, feature)
        }
    }

    // MARK: - Undo

    public enum Undo {
        public static func mergeHighlights(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("undo.merge_highlights", language: language)
        }
    }

    // MARK: - Capture

    public enum Capture {
        public static func unknownApp(language: ResolvedLanguage? = nil) -> String {
            AppLocalization.string("capture.unknown_app", language: language)
        }
    }
}
