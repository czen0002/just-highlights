# JustHighlights Tri-Lingual App Localization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Follow `.agents/rules/rules.md` (strictly serial Task 1 → Task 5, isolated worktree `.worktrees/app-localization` on branch `feat/app-localization`, dual independent subagents per Task using `Model: inherit`, pause after each completed & reviewed Task for user confirmation, and final whole-branch global review). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Eliminate mixed Chinese/English UI copy across JustHighlights by introducing an extensible `.lproj/Localizable.strings` localization system supporting Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), and English (`en`), with Follow System default, Settings + Onboarding language switchers, instant live in-app updates (including `KeyboardShortcuts`), optional safe relaunch for macOS system chrome, and localized `.app` bundle resources.

**Architecture:** Introduce a zero-dependency `AppLocalization` SwiftPM module holding `AppLanguagePreference`, `ResolvedLanguage`, a lock-protected active runtime language + cached `.lproj` sub-bundle lookup, strongly typed `L10n` namespaces, and `en.lproj` / `zh-Hans.lproj` / `zh-Hant.lproj` `Localizable.strings` resources. Wire `AppSettings` (`languagePreference` + `AppleLanguages` sync + post-write `languagePreferenceDidChange` publisher + `launchResolvedLanguage`), `KeyboardShortcuts` runtime language override, `AppState` (`@Published resolvedLanguage` + `relaunchApplication()`), SwiftUI `@Environment(\.appLanguage)`, all views/panels/ViewModels/`StorageError`, and `AppSupport/Info.plist` + `InfoPlist.strings` + `scripts/bundle-app.sh`.

**Tech Stack:** Swift 5.10+ (`-Xswiftc -strict-concurrency=complete`), SwiftPM (`defaultLocalization: "en"`, `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`), SwiftUI + AppKit (`NSWorkspace`, `NSHostingView`, `NSPanel`, `NSSavePanel`, `NSOpenPanel`), Combine, vendored `KeyboardShortcuts`, Swift Testing (`import Testing`).

**Spec:** `docs/superpowers/specs/2026-12-17-app-localization-design.md`

---

## Global Constraints

- **Platform & toolchain:** macOS 14.0+ minimum; non-sandboxed standalone distribution; **must not** use `.xcstrings` (must build cleanly on Apple Command Line Tools without Xcode.app).
- **Build & test verification:** Every task must pass `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` with **0 Swift compiler warnings** in project targets (`Sources/` and `Tests/`), and `./scripts/bundle-app.sh` must succeed.
- **Exact language options & defaults:**
  - `AppLanguagePreference`: `.system` (`"system"`, default), `.zhHans` (`"zh-Hans"`), `.zhHant` (`"zh-Hant"`), `.en` (`"en"`).
  - Picker option labels: `.zhHans` always `"简体中文"`, `.zhHant` always `"繁體中文"`, `.en` always `"English"`; `.system` localized (`"跟随系统"` / `"跟隨系統"` / `"Follow System"`).
  - System resolution: `zh-Hant*`/`zh-TW`/`zh-HK`/`zh-MO` → `.zhHant`; `zh-Hans*`/`zh-CN`/`zh-SG`/`zh` → `.zhHans`; `en*` or any other/empty → `.en`.
  - `.system` must resolve from macOS global domain (`UserDefaults.globalDomain` `"AppleLanguages"`) before falling back to `Locale.preferredLanguages`, so switching back to `.system` mid-session ignores the app's own previous `AppleLanguages` override.
- **Terminology & copy invariants:**
  - Keep `JustHighlights`, `Markdown`, `PDF`, `URL`, `Finder`, and shortcut symbols (`⌥⇧H`, `⌥⇧N`, `⌘Z`, `⌘0`, `⌘2`, `⌘,`, `⌘↩`, `⇧⌘↩`, `Esc`) untranslated.
  - Keep `MarkdownExporter` output format completely unchanged (English YAML keys, `**Note:**`, `# Untitled`, `Untitled.md`) and keep `CoreModel` zero-dependency.
  - Settings section 2 renamed to `通用与外观` / `一般與外觀` / `General & Appearance`.
  - All confirmed terminology in Spec Sections 6.1–6.4 (`导出`/`匯出`/`Export`, `复制正文`/`複製內文`/`Copy Text`, `前往来源`/`前往來源`/`Go to Source`, `高亮正文`/`高亮內文`/`Highlight Text`, `批注`/`批註`/`Note`, `标签`/`標籤`/`Tags`, `来源信息`/`來源資訊`/`Source Info`, `标题`/`標題`/`Title`, `打开链接`/`開啟連結`/`Open Link`, `本地文件`/`本機檔案`/`Local File`, `打开文件`/`開啟檔案`/`Open File`, `在 Finder 中显示`/`在 Finder 中顯示`/`Reveal in Finder`, `zh-Hant` measure word `則` e.g. `%d 則高亮`, etc.) must match verbatim.
  - All English singular/plural count keys use paired `*_one` and `*_other` keys, each containing `%d` in all 3 `.strings` files so placeholder parity holds strictly.
- **Host-language test determinism:** Tests running on any host macOS locale (English, zh-Hans, zh-Hant) must pass identically; never rely on the host machine's default language when asserting localized strings.

## Review Focus

1. **Switching back to `.system` mid-session after a manual override:** Writing `AppleLanguages` into app `UserDefaults` must not poison subsequent `.system` resolution while the process is still running; `ResolvedLanguage.systemPreferredLanguages` must read `UserDefaults.globalDomain` first (and `AppSettings` accepts an injectable provider for deterministic tests). → Pinned in **Task 1** & **Task 2** (`systemPreferredLanguagesResolutionAndFallback`, `switchingBackToSystemRemovesAppleLanguagesAndResolvesSystemLocale`).
2. **Post-write Combine timing (`languagePreferenceDidChange` vs `objectWillChange`):** Subscribing to `objectWillChange` reads the old value before `defaults.set` runs; `AppSettings` must emit `languagePreferenceDidChange` strictly *after* persisting `languagePreference` and syncing `AppleLanguages`, so `AppState` updates `resolvedLanguage`, `AppLocalization.activeLanguage`, and `KeyboardShortcuts.localizationLanguageCode` with the new value synchronously. → Pinned in **Task 2** & **Task 3** (`languagePreferenceDidChangeFiresAfterWrite`, `appStateSyncsActiveLanguageAndKeyboardShortcutsOnPreferenceChange`).
3. **Language-independent error classification in `LibraryViewModel`:** Export success and local-file relocation notices in English (`"Exported ..."`, `"Local file path updated"`) and Traditional Chinese (`"已匯出 ..."`, `"已更新本機檔案路徑"`) must emit `isError == false` without relying on Simplified Chinese string prefixes. → Pinned in **Task 3** (`libraryViewModelNoticesMarkSuccessAsNonErrorAcrossAllLanguages`).
4. **Pending debounced edits flushed before optional relaunch:** Clicking Restart in Settings while `HighlightInspectorView` has an unsaved debounced quote/note/source edit must flush edits via `.justHighlightsFlushPendingEdits` *before* launching the new `.app` instance and terminating. → Pinned in **Task 3** & **Task 4** (`relaunchApplicationFlushesPendingEditsBeforeRelaunch`, `inspectorFlushesPendingEditsOnFlushNotification`).
5. **macOS `.app` bundle localization visibility for system chrome & AppleEvents prompt:** Without top-level `en.lproj` / `zh-Hans.lproj` / `zh-Hant.lproj` inside `JustHighlights.app/Contents/Resources/` and `CFBundleLocalizations` in `Info.plist`, macOS ignores `AppleLanguages` for system menus and `NSOpenPanel`/`NSSavePanel`. → Pinned in **Task 5** (`bundleInfoPlistAndInfoPlistStringsValidity` + `scripts/bundle-app.sh` post-assembly assertions).

---

## File Structure

```text
Package.swift                                                     # Task 1 & 2: defaultLocalization: "en", AppLocalization + AppLocalizationTests, target dependencies
AppSupport/
├── Info.plist                                                    # Task 5: add CFBundleLocalizations (en, zh-Hans, zh-Hant)
└── Localizations/
    ├── en.lproj/InfoPlist.strings                                # Task 5: localized NSAppleEventsUsageDescription
    ├── zh-Hans.lproj/InfoPlist.strings                           # Task 5: localized NSAppleEventsUsageDescription
    └── zh-Hant.lproj/InfoPlist.strings                           # Task 5: localized NSAppleEventsUsageDescription
scripts/
└── bundle-app.sh                                                 # Task 5: copy AppSupport/Localizations/*.lproj into Contents/Resources & verify bundle layout
Packages/KeyboardShortcuts/Sources/KeyboardShortcuts/
├── KeyboardShortcuts.swift                                       # Task 2: add thread-safe localizationLanguageCode: String?
└── Utilities.swift                                               # Task 2: resolve String.localized via localizationLanguageCode .lproj sub-bundle when set
Sources/
├── AppLocalization/                                              # Task 1: new zero-dependency module
│   ├── AppLanguage.swift                                         # AppLanguagePreference, ResolvedLanguage, system resolution
│   ├── AppLocalization.swift                                     # Lock-backed activeLanguage, .lproj bundle cache, string/formatted helpers
│   ├── L10n.swift                                                # Strongly-typed namespaces for all UI/error/notice/panel copy
│   └── Resources/
│       ├── en.lproj/Localizable.strings
│       ├── zh-Hans.lproj/Localizable.strings
│       └── zh-Hant.lproj/Localizable.strings
├── Storage/
│   └── HighlightRepository.swift                                 # Task 2: localize StorageError.errorDescription via L10n.StorageError
├── CaptureCoordinator/
│   ├── AppSettings.swift                                         # Task 2: languagePreference, launchResolvedLanguage, languagePreferenceDidChange, AppleLanguages sync
│   └── CaptureCoordinator.swift                                  # Task 2: LiveFrontmostAppProvider fallback app name via L10n.Capture.unknownApp()
├── JustHighlightsUI/
│   ├── LocalizationEnvironment.swift                             # Task 3: EnvironmentValues.appLanguage + Notification.Name.justHighlightsFlushPendingEdits
│   ├── AppState.swift                                            # Task 3: NoticeMessage computed props, @Published resolvedLanguage, syncActiveLanguage, relaunchApplication
│   ├── ViewModels/LibraryViewModel.swift                         # Task 3: localized titles/notices/undo/panels + explicit setNotice(_:isError:)
│   ├── Panels/ToastPanelController.swift                         # Task 3: localized ToastSavedView actions & tooltips with ResolvedLanguage
│   ├── Panels/QuickNotePanelController.swift                     # Task 3: localized QuickNotePanel title & content view, panel width 490
│   └── Views/
│       ├── SettingsView.swift                                    # Task 4: General & Appearance section, Language Picker, conditional Restart hint, KeyboardShortcuts .id
│       ├── OnboardingView.swift                                  # Task 4: top-right globe Language Menu, localized steps & sample passage, KeyboardShortcuts .id
│       ├── MainWindowView.swift                                  # Task 4: localized Export button, tooltips, search, count, board/list
│       ├── SidebarView.swift                                     # Task 4: localized sections, rows, menus, sheets, alerts
│       ├── HighlightListView.swift                               # Task 4: localized context menus, alerts, empty states
│       ├── HighlightInspectorView.swift                          # Task 4: localized toolbar, section headers, metadata card, flush-on-notification
│       ├── BoardGridView.swift                                   # Task 4: localized hints, context menus, alerts, empty states, drop badge
│       ├── QuickEditHighlightSheet.swift                         # Task 4: localized header, labels, placeholders, footer
│       └── MenuBarView.swift                                     # Task 4: localized badges, recent section, action items
└── JustHighlightsApp/
    └── JustHighlightsApp.swift                                   # Task 4: observe appState, inject \.appLanguage across scenes, localize Open Main Window command
Tests/
├── AppLocalizationTests/
│   ├── AppLocalizationTests.swift                                # Task 1: 3-language key parity, non-empty, format specifier parity, locale resolution, L10n tests
│   └── BundlePackagingTests.swift                                # Task 5: Info.plist CFBundleLocalizations + InfoPlist.strings parsing & parity tests
├── CaptureCoordinatorTests/
│   └── AppSettingsLanguageTests.swift                            # Task 2: AppSettings persistence, AppleLanguages sync, post-write publisher, KeyboardShortcuts override
├── StorageTests/
│   ├── StorageLocalizationTests.swift                            # Task 2: StorageError tri-lingual tests
│   └── StorageSearchTests.swift                                  # Task 2: pin explicit language for StorageError assertion
└── JustHighlightsUITests/
    ├── AppLocalizationIntegrationTests.swift                     # Task 3: AppState sync, relaunch flush order, LibraryViewModel tri-lingual notices & isError
    ├── AppLocalizationViewTests.swift                            # Task 4: hosted view tests for Settings, Onboarding, Inspector, MainWindow, Sidebar across all 3 languages
    └── (existing UI tests updated for host-locale determinism)   # Task 3 & 4: pin language or assert via L10n where hardcoded strings existed
```

---

### Task 1: Build `AppLocalization` Module, Tri-Lingual `.lproj/Localizable.strings`, `L10n` API & Parity Tests

**Files:**
- Modify: `Package.swift`
- Create: `Sources/AppLocalization/AppLanguage.swift`
- Create: `Sources/AppLocalization/AppLocalization.swift`
- Create: `Sources/AppLocalization/L10n.swift`
- Create: `Sources/AppLocalization/Resources/en.lproj/Localizable.strings`
- Create: `Sources/AppLocalization/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `Sources/AppLocalization/Resources/zh-Hant.lproj/Localizable.strings`
- Create: `Tests/AppLocalizationTests/AppLocalizationTests.swift`

**Interfaces:**
- Produces (`AppLocalization` library product & target):
  - `public enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable` (`.system`, `.zhHans`, `.zhHant`, `.en`; `public var id: String`; `public func displayName(in language: ResolvedLanguage) -> String`)
  - `public enum ResolvedLanguage: String, CaseIterable, Identifiable, Sendable` (`.zhHans`, `.zhHant`, `.en`; `public var lprojName: String`; `public var keyboardShortcutsCode: String`; `public static func resolve(preferredLanguages: [String]) -> ResolvedLanguage`; `public static func systemPreferredLanguages(from defaults: UserDefaults = .standard) -> [String]`)
  - `public enum AppLocalization`:
    - `public static var activeLanguage: ResolvedLanguage`
    - `public static func setActiveLanguage(_ language: ResolvedLanguage)`
    - `public static func withLanguage<T>(_ language: ResolvedLanguage, perform body: () throws -> T) rethrows -> T`
    - `public static func string(_ key: String, language: ResolvedLanguage? = nil) -> String`
    - `public static func formatted(_ key: String, language: ResolvedLanguage? = nil, _ args: CVarArg...) -> String`
    - `public static func stringsTable(for language: ResolvedLanguage) -> [String: String]?` (reads raw `.lproj/Localizable.strings` dictionary for parity tests)
  - `public enum L10n` with typed sub-enums covering every UI/error/notice/panel string from Spec Section 6 (`App`, `Settings`, `Onboarding`, `MenuBar`, `MainWindow`, `Sidebar`, `HighlightList`, `Board`, `Inspector`, `QuickEdit`, `QuickNote`, `Toast`, `Notice`, `Panels`, `StorageError`, `Undo`, `Capture`), where every method/accessor accepts `language: ResolvedLanguage? = nil`.

- [ ] **Step 1: Register `defaultLocalization: "en"`, `AppLocalization` product/target, and `AppLocalizationTests` in `Package.swift`**

Add `defaultLocalization: "en"` to `Package(...)`, add `.library(name: "AppLocalization", targets: ["AppLocalization"])`, add `.target(name: "AppLocalization", resources: [.process("Resources")])`, and add `.testTarget(name: "AppLocalizationTests", dependencies: ["AppLocalization"], swiftSettings: testSwiftSettings)`. Do not modify existing targets yet.

- [ ] **Step 2: Write failing tests in `Tests/AppLocalizationTests/AppLocalizationTests.swift`**

Create `@Suite("AppLocalization", .serialized)` with tests:
1. `allLanguagesHaveIdenticalNonEmptyKeysAndMatchingFormatSpecifiers()`:
   - Load `AppLocalization.stringsTable(for:)` for `.en`, `.zhHans`, `.zhHant`; assert none are `nil` and non-empty.
   - Assert `Set(zhHans.keys) == Set(en.keys)` and `Set(zhHant.keys) == Set(en.keys)`.
   - Assert every value in all 3 tables has `!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty`.
   - Extract printf format specifiers (regex `%(?:\d+\$)?(?:ll|l|h|hh|z|t)?[@dDuUxXoOfFeEgGcCsSp]` ignoring `%%`) for each key and assert the ordered/indexed specifier list matches identically across `.en`, `.zhHans`, and `.zhHant`.
2. `systemPreferredLanguagesResolutionAndFallback()`:
   - Assert `ResolvedLanguage.resolve(preferredLanguages:)` maps:
     - `["zh-Hans-CN"]`, `["zh-CN"]`, `["zh-SG"]`, `["zh"]` → `.zhHans`
     - `["zh-Hant-TW"]`, `["zh-Hant-HK"]`, `["zh-TW"]`, `["zh-HK"]`, `["zh-MO"]` → `.zhHant`
     - `["en-US"]`, `["en-GB"]`, `["ja-JP"]`, `["fr-FR"]`, `[]` → `.en`
     - `["ja-JP", "zh-Hant-HK"]` → `.zhHant`
     - `["ko-KR", "zh-Hans-SG", "en-US"]` → `.zhHans`
   - Assert `ResolvedLanguage.zhHant.keyboardShortcutsCode == "zh-TW"`, `.zhHans.keyboardShortcutsCode == "zh-Hans"`, `.en.keyboardShortcutsCode == "en"`.
3. `pickerDisplayNamesUseNativeLabelsForExplicitLanguages()`:
   - For every `uiLang` in `ResolvedLanguage.allCases`, assert `.zhHans.displayName(in: uiLang) == "简体中文"`, `.zhHant.displayName(in: uiLang) == "繁體中文"`, `.en.displayName(in: uiLang) == "English"`.
   - Assert `.system.displayName(in: .zhHans) == "跟随系统"`, `.system.displayName(in: .zhHant) == "跟隨系統"`, `.system.displayName(in: .en) == "Follow System"`.
4. `l10nSpotChecksConfirmedTerminologyAndPluralization()`:
   - Assert exact spec copy across `.zhHans`, `.zhHant`, `.en` for:
     - `L10n.MainWindow.exportButton` (`"导出"` / `"匯出"` / `"Export"`)
     - `L10n.MainWindow.highlightCount(1)` (`"1 条高亮"` / `"1 則高亮"` / `"1 highlight"`) and `highlightCount(3)` (`"3 条高亮"` / `"3 則高亮"` / `"3 highlights"`)
     - `L10n.Inspector.copyText`, `copied`, `goToSource`, `quoteTitle`, `noteTitle`, `tagsTitle`, `sourceInfoTitle`, `sourceTitleFieldLabel`, `openLink`, `localFileLabel`, `openFile`
     - `L10n.Settings.generalAndAppearanceSection`, `languageLabel`, `restartButton`, `revealInFinder`
     - `L10n.Onboarding.windowTitle`, `stepAccessibility`, `stepShortcutsAndPractice`, `finishButton`
     - `L10n.Sidebar.sourcesSection`, `tagsSection`, `allHighlights`, `unannotated`
   - Assert `AppLocalization.withLanguage(.en)` temporarily switches `activeLanguage` and restores the previous language on exit.

- [ ] **Step 3: Run test suite to verify it fails (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter AppLocalizationTests
```
Expected: FAIL to compile because `AppLocalization` sources do not exist yet.

- [ ] **Step 4: Implement `AppLanguage.swift`, `AppLocalization.swift`, `L10n.swift`, and the 3 `.lproj/Localizable.strings` files**

- `Sources/AppLocalization/AppLanguage.swift`: implement `AppLanguagePreference` and `ResolvedLanguage` with `resolve(preferredLanguages:)` and `systemPreferredLanguages(from:)` (checking `defaults.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]` first, then `Locale.preferredLanguages`).
- `Sources/AppLocalization/AppLocalization.swift`: implement lock-protected `activeLanguage` (initialized via `ResolvedLanguage.resolve(preferredLanguages: ResolvedLanguage.systemPreferredLanguages())`), cached `.lproj` `Bundle` lookup from `Bundle.module`, `string(_:language:)`, `formatted(_:language:_:)`, `withLanguage(_:perform:)`, and `stringsTable(for:)`.
- `Sources/AppLocalization/L10n.swift`: define complete, clean typed namespaces covering EVERY user-visible string across all Swift files in the repo (audited against `JustHighlightsApp`, `AppState`, `LibraryViewModel`, `ToastPanelController`, `QuickNotePanelController`, `MainWindowView`, `SidebarView`, `HighlightListView`, `HighlightInspectorView`, `BoardGridView`, `QuickEditHighlightSheet`, `MenuBarView`, `SettingsView`, `OnboardingView`, `StorageError`, `CaptureCoordinator`).
- Create `en.lproj/Localizable.strings`, `zh-Hans.lproj/Localizable.strings`, and `zh-Hant.lproj/Localizable.strings` with idiomatic translations matching Spec Section 6 verbatim (using authentic Taiwan/macOS Traditional Chinese in `zh-Hant`, e.g., `輔助使用`, `快速鍵`, `偏好設定`, `資料夾`, `本機檔案`, `則`).

- [ ] **Step 5: Run full test suite to verify (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All tests PASS (including all new `AppLocalizationTests`) with 0 Swift warnings.

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/AppLocalization Tests/AppLocalizationTests
git commit -m "feat(l10n): add AppLocalization module with en, zh-Hans, and zh-Hant string resources"
```

---

### Task 2: Wire `AppSettings`, `StorageError`, `LiveFrontmostAppProvider`, and `KeyboardShortcuts` Runtime Localization

**Files:**
- Modify: `Package.swift` (add `"AppLocalization"` dependency to `Storage`, `StorageTests`, `CaptureCoordinator`, `CaptureCoordinatorTests`, `JustHighlightsUI`, `JustHighlightsUITests`, `JustHighlightsApp`)
- Modify: `Sources/CaptureCoordinator/AppSettings.swift`
- Modify: `Sources/CaptureCoordinator/CaptureCoordinator.swift:14-28`
- Modify: `Sources/Storage/HighlightRepository.swift:65-92`
- Modify: `Packages/KeyboardShortcuts/Sources/KeyboardShortcuts/KeyboardShortcuts.swift`
- Modify: `Packages/KeyboardShortcuts/Sources/KeyboardShortcuts/Utilities.swift:7-15`
- Create: `Tests/CaptureCoordinatorTests/AppSettingsLanguageTests.swift`
- Create: `Tests/StorageTests/StorageLocalizationTests.swift`
- Modify: `Tests/StorageTests/StorageSearchTests.swift:240-248`

**Interfaces:**
- Consumes (`AppLocalization`): `AppLanguagePreference`, `ResolvedLanguage`, `AppLocalization`, `L10n.StorageError`, `L10n.Capture`
- Produces (`Sources/CaptureCoordinator/AppSettings.swift`):
  - `public let launchResolvedLanguage: ResolvedLanguage`
  - `public let languagePreferenceDidChange: PassthroughSubject<AppLanguagePreference, Never>`
  - `public var languagePreference: AppLanguagePreference { get set }`
  - `public var resolvedLanguage: ResolvedLanguage { get }`
  - `public var needsRestartForSystemChrome: Bool { get }`
  - `public init(defaults: UserDefaults = .standard, systemPreferredLanguagesProvider: @escaping @Sendable () -> [String] = { ResolvedLanguage.systemPreferredLanguages() }, launchPreferredLanguages: [String]? = nil)`
- Produces (`Packages/KeyboardShortcuts`):
  - `KeyboardShortcuts.localizationLanguageCode: String?` (thread-safe static property)

- [ ] **Step 1: Add `AppLocalization` target dependencies in `Package.swift`**

Add `"AppLocalization"` to `Storage`, `StorageTests`, `CaptureCoordinator`, `CaptureCoordinatorTests`, `JustHighlightsUI`, `JustHighlightsUITests`, and `JustHighlightsApp`.

- [ ] **Step 2: Write failing tests in `Tests/CaptureCoordinatorTests/AppSettingsLanguageTests.swift` and `Tests/StorageTests/StorageLocalizationTests.swift`**

1. In `Tests/CaptureCoordinatorTests/AppSettingsLanguageTests.swift` (`@Suite("AppSettings & KeyboardShortcuts Localization", .serialized)`):
   - `defaultsToSystemAndPersistsPreference()`: isolated `UserDefaults(suiteName:)` starts at `.system`, setting `.zhHant` persists across a new `AppSettings` instance sharing the same suite.
   - `switchingLanguageSyncsAppleLanguagesAndRestartFlag()`:
     - Launch with `systemPreferredLanguagesProvider: { ["zh-Hans-CN"] }` → `launchResolvedLanguage == .zhHans`, `resolvedLanguage == .zhHans`, `needsRestartForSystemChrome == false`.
     - Set `languagePreference = .en` → `defaults.stringArray(forKey: "AppleLanguages") == ["en"]`, `resolvedLanguage == .en`, `needsRestartForSystemChrome == true`.
     - Set `languagePreference = .zhHans` → `defaults.stringArray(forKey: "AppleLanguages") == ["zh-Hans"]`, `resolvedLanguage == .zhHans`, `needsRestartForSystemChrome == false`.
   - `switchingBackToSystemRemovesAppleLanguagesAndResolvesSystemLocale()`:
     - Start with `AppleLanguages = ["en"]` in defaults (`launchResolvedLanguage == .en`) and `systemPreferredLanguagesProvider: { ["zh-Hant-TW"] }`.
     - Set `languagePreference = .system` → `defaults.object(forKey: "AppleLanguages") == nil`, `resolvedLanguage == .zhHant`, `needsRestartForSystemChrome == true`.
   - `languagePreferenceDidChangeFiresAfterWrite()`:
     - Subscribe to `settings.languagePreferenceDidChange`; inside sink assert `settings.languagePreference == .en` and `defaults.stringArray(forKey: "AppleLanguages") == ["en"]` (proving post-write timing, not willSet).
   - `keyboardShortcutsRuntimeLocalizationOverride()`:
     - Using `defer { KeyboardShortcuts.localizationLanguageCode = nil }`, verify setting `"en"`, `"zh-Hans"`, `"zh-TW"` causes `KeyboardShortcuts` localized lookup (e.g. `Shortcut(.space, modifiers: [.command]).description` or exposed test helper/placeholder string) to reflect `"Space"` vs `"空格"` and recorder strings from each `.lproj` bundle.
2. In `Tests/StorageTests/StorageLocalizationTests.swift` (`@Suite("Storage Localization", .serialized)`):
   - For `.zhHans`, `.zhHant`, and `.en` (via `AppLocalization.withLanguage`), assert every `StorageError` case (`highlightNotFound`, `sourceNotFound`, `invalidUUID`, `invalidSourceKind`, `duplicateSourceCanonicalKey`, `invalidLocalFilePath`, `notImplemented`) returns the exact `L10n.StorageError.*` string for that language.

- [ ] **Step 3: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter "AppSettingsLanguageTests|StorageLocalizationTests"
```
Expected: FAIL to compile (`AppSettings` lacks language properties; `KeyboardShortcuts` lacks `localizationLanguageCode`).

- [ ] **Step 4: Implement changes in `AppSettings.swift`, `CaptureCoordinator.swift`, `HighlightRepository.swift`, and `Packages/KeyboardShortcuts`**

- `Sources/CaptureCoordinator/AppSettings.swift`:
  - Add `Keys.languagePreference = "justhighlights.settings.languagePreference"` and `Keys.appleLanguages = "AppleLanguages"`.
  - Compute `launchResolvedLanguage` once in `init`: if `launchPreferredLanguages` is provided use it; else if `defaults.stringArray(forKey: Keys.appleLanguages)` is non-empty use it; else use `systemPreferredLanguagesProvider()`.
  - Implement `languagePreferenceDidChange = PassthroughSubject<AppLanguagePreference, Never>()` emitted *after* persisting `languagePreference` and updating/removing `AppleLanguages`.
  - Implement `resolvedLanguage` and `needsRestartForSystemChrome`.
- `Sources/CaptureCoordinator/CaptureCoordinator.swift`:
  - Replace hardcoded `"Unknown App"` in `LiveFrontmostAppProvider.currentFrontmostApp()` with `L10n.Capture.unknownApp()`.
- `Sources/Storage/HighlightRepository.swift`:
  - Replace all hardcoded Chinese strings in `StorageError.errorDescription` with `L10n.StorageError.*`.
- `Packages/KeyboardShortcuts/Sources/KeyboardShortcuts/KeyboardShortcuts.swift` & `Utilities.swift`:
  - Add lock-protected `public static var localizationLanguageCode: String?` on `KeyboardShortcuts`.
  - Update `String.localized` in `Utilities.swift` to load from `Bundle.module`'s `<code >.lproj` sub-bundle when `KeyboardShortcuts.localizationLanguageCode` is non-nil (falling back to `NSLocalizedString(self, bundle: .module, comment: self)`).
- `Tests/StorageTests/StorageSearchTests.swift:240-248`:
  - Wrap the two `StorageError` assertions in `AppLocalization.withLanguage(.zhHans)` so `StorageSearchTests` stays deterministic on any host macOS locale.

- [ ] **Step 5: Run full test suite to verify (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All test suites PASS with 0 Swift warnings.

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/CaptureCoordinator Sources/Storage Packages/KeyboardShortcuts Tests/CaptureCoordinatorTests Tests/StorageTests
git commit -m "feat(l10n): wire AppSettings language sync, StorageError, and KeyboardShortcuts runtime locale"
```

---

### Task 3: Wire `AppState`, `LibraryViewModel`, `NoticeMessage`, Panels (`Toast` & `QuickNote`), and SwiftUI `\.appLanguage` Environment

**Files:**
- Create: `Sources/JustHighlightsUI/LocalizationEnvironment.swift`
- Modify: `Sources/JustHighlightsUI/AppState.swift`
- Modify: `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`
- Modify: `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`
- Modify: `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`
- Create: `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`
- Modify (for host-locale determinism): `Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`, `Tests/JustHighlightsUITests/PDFFileTrackingUITests.swift`, `Tests/JustHighlightsUITests/ExportToastOpenTests.swift`, `Tests/JustHighlightsUITests/SidebarMultiSelectTests.swift`

**Interfaces:**
- Produces (`Sources/JustHighlightsUI/LocalizationEnvironment.swift`):
  - `extension EnvironmentValues { public var appLanguage: ResolvedLanguage { get set } }`
  - `extension Notification.Name { public static let justHighlightsFlushPendingEdits }`
- Produces (`Sources/JustHighlightsUI/AppState.swift`):
  - `@Published public private(set) var resolvedLanguage: ResolvedLanguage`
  - `public var needsRestartForSystemChrome: Bool { get }`
  - `public var canRelaunchApplication: Bool { get }`
  - `public func relaunchApplication()`
  - `public init(..., relaunchHandler: (@MainActor () -> Void)? = nil, canRelaunchApplication: Bool? = nil)` (default parameters preserve full source compatibility with all existing callers)
  - `NoticeMessage.emptySelection`, `duplicateSkipped`, `differentSourcesMergeRejected` as computed `static var` reading `L10n.Notice.*`
- Produces (`Sources/JustHighlightsUI/Panels/ToastPanelController.swift` & `QuickNotePanelController.swift`):
  - `ToastPanelController` & `QuickNotePanelController` render all buttons/tooltips/titles via `L10n` using `AppLocalization.activeLanguage` (and inject `.environment(\.appLanguage, language)` into their `NSHostingView`s); `QuickNotePanelController.panelSize` widened to `NSSize(width: 490, height: 280)`.

- [ ] **Step 1: Write failing tests in `Tests/JustHighlightsUITests/AppLocalizationIntegrationTests.swift`**

Create `@Suite("AppState & ViewModel Localization Integration", .serialized)` (`@MainActor`) with tests:
1. `appStateSyncsActiveLanguageAndKeyboardShortcutsOnPreferenceChange()`:
   - Build `AppState` with isolated `AppSettings(defaults: ..., systemPreferredLanguagesProvider: { ["zh-Hans-CN"] })`.
   - Assert initial `appState.resolvedLanguage == .zhHans`, `AppLocalization.activeLanguage == .zhHans`, `KeyboardShortcuts.localizationLanguageCode == "zh-Hans"`, `appState.needsRestartForSystemChrome == false`.
   - Mutate `appState.settings.languagePreference = .en`: assert `appState.resolvedLanguage == .en`, `AppLocalization.activeLanguage == .en`, `KeyboardShortcuts.localizationLanguageCode == "en"`, `appState.needsRestartForSystemChrome == true`.
   - Mutate `appState.settings.languagePreference = .zhHant`: assert `appState.resolvedLanguage == .zhHant`, `AppLocalization.activeLanguage == .zhHant`, `KeyboardShortcuts.localizationLanguageCode == "zh-TW"`.
   - Mutate `appState.settings.languagePreference = .system`: assert returns to `.zhHans` and `appState.needsRestartForSystemChrome == false`.
2. `relaunchApplicationFlushesPendingEditsBeforeRelaunch()`:
   - Register a `NotificationCenter.default` observer for `.justHighlightsFlushPendingEdits` recording `"flush"` into an events array; inject `relaunchHandler` recording `"relaunch"` into the same array.
   - Call `appState.relaunchApplication()` and assert `events == ["flush", "relaunch"]`.
3. `libraryViewModelNoticesMarkSuccessAsNonErrorAcrossAllLanguages()`:
   - For each language in `[.en, .zhHans, .zhHant]`:
     - Seed a source + highlight + real temp PDF file.
     - Export single source (`exportSource`), export multiple sources (`exportSources`), and relocate source file (`relocateSourceFile`).
     - Assert `vm.pendingNotice?.isError == false` in all 3 languages, and assert `vm.pendingNotice?.message` and `subtitle` match `L10n` for that language.
     - Assert `vm.currentHeaderTitle` for `.all`, `.unannotated`, `.sources([s1, s2])`, and fallback `.source`/`.tag` matches `L10n` for all 3 languages.
     - Assert `NoticeMessage.emptySelection`, `duplicateSkipped`, and `differentSourcesMergeRejected` match `L10n.Notice.*` in all 3 languages.

- [ ] **Step 2: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter AppLocalizationIntegrationTests
```
Expected: FAIL to compile (`AppState.resolvedLanguage`, `relaunchApplication`, `.justHighlightsFlushPendingEdits` do not exist yet).

- [ ] **Step 3: Implement `LocalizationEnvironment.swift`, `AppState.swift`, `LibraryViewModel.swift`, `ToastPanelController.swift`, and `QuickNotePanelController.swift`**

- `Sources/JustHighlightsUI/LocalizationEnvironment.swift`: define `AppLanguageEnvironmentKey`, `EnvironmentValues.appLanguage`, and `Notification.Name.justHighlightsFlushPendingEdits`.
- `Sources/JustHighlightsUI/AppState.swift`:
  - Convert `NoticeMessage` static properties to computed properties returning `L10n.Notice.*`.
  - Subscribe to `settings.languagePreferenceDidChange` using `AnyCancellable`, calling `syncActiveLanguage()` immediately on init and on every emission.
  - Update `presentOnboarding()` to inject `.environment(\.appLanguage, resolvedLanguage)` and set `window.title = L10n.Onboarding.windowTitle(language: resolvedLanguage)`; keep `onboardingWindow?.title` synced inside `syncActiveLanguage()`.
  - Localize `makeLiveOrFallback()` startup fallback error string via `L10n.Notice.databaseFallbackInMemory(error.localizedDescription)`.
  - Implement `needsRestartForSystemChrome`, `canRelaunchApplication` (default: `Bundle.main.bundleURL.pathExtension == "app"`), and `relaunchApplication()` (post `.justHighlightsFlushPendingEdits`, then invoke injected `relaunchHandler` or `NSWorkspace.shared.openApplication` with `createsNewApplicationInstance = true` + `NSApp?.terminate(nil)`).
- `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`:
  - Add `private func setNotice(_ message: String, isError: Bool)` and replace all internal `bannerNotice = ...` assignments with explicit `isError: true` or `isError: false`.
  - Update `isErrorNotice(_:)` (kept for legacy `bannerNotice` setter compatibility) to recognize localized export/relocation success prefixes across all 3 languages (`L10n.Notice.exportedPrefix`, `L10n.Notice.relocatedLocalFile`).
  - Localize `currentHeaderTitle`, `missingLocalFileNotice`, `relocatedLocalFileNotice`, all error/export/merge notices, `undoManager.setActionName(L10n.Undo.mergeHighlights())`, `LibraryExportPanels`, and `LibraryFilePanels`.
- `Sources/JustHighlightsUI/Panels/ToastPanelController.swift`:
  - Read current `ResolvedLanguage` (`AppLocalization.activeLanguage`), inject `.environment(\.appLanguage, language)` into `ToastSavedView` / `ToastNoticeView`, and localize `"撤销"`, `"添加批注"`, and `"点击在主窗口中查看该高亮"`.
- `Sources/JustHighlightsUI/Panels/QuickNotePanelController.swift`:
  - Widen `panelSize` to `NSSize(width: 490, height: 280)` (and `QuickNoteContentView` `.frame(width: 490, height: 280)`).
  - On presentation, set `targetPanel.title = L10n.QuickNote.windowTitle(language: language)` and inject `.environment(\.appLanguage, language)` into `QuickNoteContentView`.
  - Localize source title placeholder, note placeholder, tag input placeholder, footer shortcut hint, `"取消"`, `"保存并查看"` + tooltip, and `"保存"`.
- Update existing UI tests (`LibraryViewModelAndBoardTests.swift`, `PDFFileTrackingUITests.swift`, `ExportToastOpenTests.swift`, `SidebarMultiSelectTests.swift`) where they assert exact Simplified Chinese notice strings to wrap or set `AppLocalization.setActiveLanguage(.zhHans)` (with `defer` restore) so they remain deterministic on any host locale.

- [ ] **Step 4: Run full test suite to verify (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All test suites PASS with 0 Swift warnings.

- [ ] **Step 5: Commit**

```bash
git add Sources/JustHighlightsUI Tests/JustHighlightsUITests
git commit -m "feat(l10n): wire AppState live language sync, LibraryViewModel notices, and AppKit panels"
```

---

### Task 4: Localize All SwiftUI Views, `JustHighlightsApp`, Settings Language Picker & Onboarding Language Menu

**Files:**
- Modify: `Sources/JustHighlightsApp/JustHighlightsApp.swift`
- Modify: `Sources/JustHighlightsUI/Views/SettingsView.swift`
- Modify: `Sources/JustHighlightsUI/Views/OnboardingView.swift`
- Modify: `Sources/JustHighlightsUI/Views/MainWindowView.swift`
- Modify: `Sources/JustHighlightsUI/Views/SidebarView.swift`
- Modify: `Sources/JustHighlightsUI/Views/HighlightListView.swift`
- Modify: `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`
- Modify: `Sources/JustHighlightsUI/Views/BoardGridView.swift`
- Modify: `Sources/JustHighlightsUI/Views/QuickEditHighlightSheet.swift`
- Modify: `Sources/JustHighlightsUI/Views/MenuBarView.swift`
- Create: `Tests/JustHighlightsUITests/AppLocalizationViewTests.swift`
- Modify: `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`

**Interfaces:**
- Consumes (`JustHighlightsUI`, `AppLocalization`): `@Environment(\.appLanguage)`, `Notification.Name.justHighlightsFlushPendingEdits`, `AppState.resolvedLanguage`, `AppState.needsRestartForSystemChrome`, `AppState.canRelaunchApplication`, `AppState.relaunchApplication()`, `L10n.*`
- Produces:
  - Fully localized SwiftUI views with zero leftover hardcoded Chinese/English UI copy.
  - `SettingsView`: Section `"通用与外观"` / `"一般與外觀"` / `"General & Appearance"`, Language `Picker`, conditional inline restart hint + Restart button, `.id` on `KeyboardShortcuts.Recorder`, frame `500 x 470`.
  - `OnboardingView`: top-right compact globe language `Menu`, localized steps + sample passage, `.id` on `KeyboardShortcuts.Recorder`.
  - `HighlightInspectorView`: `.onReceive(NotificationCenter.default.publisher(for: .justHighlightsFlushPendingEdits))` flushing pending edits before relaunch.

- [ ] **Step 1: Write failing view tests in `Tests/JustHighlightsUITests/AppLocalizationViewTests.swift` and update `InspectorGoToSourceTests.swift`**

1. In `Tests/JustHighlightsUITests/AppLocalizationViewTests.swift` (`@Suite("Localized Views", .serialized)`, `@MainActor`):
   - `settingsViewRendersLocalizedCopyAndConditionalRestartHint()`:
     - Host `SettingsView(appState: appState)` wrapped in `.environment(\.appLanguage, appState.resolvedLanguage)` in an offscreen `NSWindow` with `launchPreferredLanguages: ["zh-Hans-CN"]` and `canRelaunchApplication: true`.
     - In `.zhHans`: assert `"在 Finder 中显示"` exists, `"Reveal in Finder"` does NOT exist, and `"重新启动"` button does NOT exist (`needsRestartForSystemChrome == false`).
     - Switch `appState.settings.languagePreference = .en` and pump run loop: assert `"Reveal in Finder"` exists, `"Restart"` button exists (`needsRestartForSystemChrome == true`), and `"在 Finder 中显示"` does NOT exist.
     - Switch `appState.settings.languagePreference = .zhHant` and pump run loop: assert `"在 Finder 中顯示"` and `"重新啟動"` exist.
     - Switch back to `.zhHans` and pump run loop: assert `"重新启动"` disappears.
   - `onboardingViewRendersTopRightLanguageSwitcherAndUpdatesLive()`:
     - Host `OnboardingView(appState: appState)` in `.zhHans` → assert `"下一步"` exists and `"Next"` does NOT exist; switch to `.en` → assert `"Next"` exists and `"下一步"` does NOT exist; switch to `.zhHant` → assert `"開啟系統設定"` (when untrusted) exists.
   - `inspectorViewRendersConsistentButtonsPerLanguageAndFlushesOnNotification()`:
     - Host `HighlightInspectorView(vm: vm)` with a selected PDF highlight:
       - In `.zhHans`: assert `"复制正文"`, `"前往来源"`, `"打开文件"` exist and `"Copy Text"`, `"Go to Source"`, `"Reveal in Finder"` do NOT exist.
       - In `.zhHant`: assert `"複製內文"`, `"前往來源"`, `"開啟檔案"` exist.
       - In `.en`: assert `"Copy Text"`, `"Go to Source"`, `"Open File"` exist and `"打开文件"` does NOT exist.
     - Verify `MainWindowContentView.toolbarExportHelpText(for:)` returns localized strings in all 3 languages (no hardcoded Chinese in `.en` or `.zhHant`).
     - Verify posting `.justHighlightsFlushPendingEdits` does not crash and flushes pending inspector edits cleanly.
2. In `Tests/JustHighlightsUITests/InspectorGoToSourceTests.swift`:
   - Update `inspectorToolbarGoToSourceButtonStateAndClickBehavior` and `inspectorLocalFileRowReplacesRevealWithOpenFileWhileKeepingWebOpenLink` to explicitly set `.environment(\.appLanguage, .en)` / `.zhHans` (matching `AppLocalization.withLanguage`) so `"Go to Source"` is tested in English (alongside `"Open File"` / `"Open Link"`) or `"前往来源"` in Simplified Chinese (alongside `"打开文件"` / `"打开链接"`), removing the old mixed-language assumption!

- [ ] **Step 2: Run targeted tests to verify they fail (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter "AppLocalizationViewTests|InspectorGoToSourceTests"
```
Expected: FAIL because views still render hardcoded mixed Chinese/English strings and lack the language pickers.

- [ ] **Step 3: Localize `JustHighlightsApp.swift` and all 9 views in `Sources/JustHighlightsUI/Views/`**

- `Sources/JustHighlightsApp/JustHighlightsApp.swift`:
  - Observe `appState` (via `@ObservedObject` or a tiny `AppSceneContent` wrapper + `CommandGroup` view) so `.environment(\.appLanguage, appState.resolvedLanguage)` updates dynamically across `Window`, `MenuBarExtra`, `Settings`, and the Window menu's `"打开主窗口"` command button.
- `Sources/JustHighlightsUI/Views/SettingsView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Rename Section 2 to `L10n.Settings.generalAndAppearanceSection(language: language)`.
  - Add Language `Picker` bound to `$settings.languagePreference` using `AppLanguagePreference.allCases` and `option.displayName(in: language)`.
  - Below the Picker, when `appState.needsRestartForSystemChrome` is `true`, render the subtle restart hint row with optional `.bordered` `.controlSize(.small)` Restart button (when `appState.canRelaunchApplication` is `true`) calling `appState.relaunchApplication()`.
  - Attach `.id("captureSilent-\(language.rawValue)")` and `.id("captureWithNote-\(language.rawValue)")` on the two `KeyboardShortcuts.Recorder` instances.
  - Localize all sections, labels, toggles, status texts, and buttons (`Reveal in Finder` → `L10n.Settings.revealInFinder(language: language)`).
  - Adjust `.frame(width: 500, height: 470)`.
- `Sources/JustHighlightsUI/Views/OnboardingView.swift`:
  - Read `@Environment(\.appLanguage) private var language` and `@ObservedObject private var settings: AppSettings`.
  - Add compact top-right `Menu` (`Image(systemName: "globe")` + current short label, `.menuStyle(.borderlessButton)`) inside `headerSection` with all 4 `AppLanguagePreference` options and checkmark on the active preference.
  - Localize all headers, step badges, permission copy, shortcut descriptions, sample passage (`SelectableSampleTextView`), success badge, and footer buttons.
  - Attach `.id("onboarding-captureSilent-\(language.rawValue)")` / `.id("onboarding-captureWithNote-\(language.rawValue)")` on `KeyboardShortcuts.Recorder`.
- `Sources/JustHighlightsUI/Views/MainWindowView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Replace `"Export MD"` with `L10n.MainWindow.exportButton(language: language)`, localize highlight count, search placeholder, board/list button + tooltip, inspector toggle tooltip, and `toolbarExportHelpText(for:)`.
- `Sources/JustHighlightsUI/Views/SidebarView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize `"全部高亮"`, `"无批注"`, `"SOURCES"`, `"TAGS"`, empty texts, context menus, rename/merge sheets, and delete confirmation alerts.
- `Sources/JustHighlightsUI/Views/HighlightListView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize `"Copy Text"`, `"合并所选高亮"`, `"删除高亮"`, `"删除所选高亮"`, delete confirmation alerts, and empty states.
- `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize empty/multi-selection states, toolbar buttons (`Copy Text`/`Copied`, `Go to Source`, delete tooltip + accessibilityLabel), section headers (`高亮正文`, `批注`, `标签`, `来源信息`), placeholders (`添加批注…`, `Add tag`, `来源标题`, `本地文件路径`), metadata card labels & actions (`标题`, `打开链接`, `本地文件`, `文件不存在`, `打开文件`, `重新定位…`, `关联文件…`, missing file description), and delete alerts.
  - Add `.onReceive(NotificationCenter.default.publisher(for: .justHighlightsFlushPendingEdits)) { _ in _ = flushPendingEdits() }`.
- `Sources/JustHighlightsUI/Views/BoardGridView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize drag hint, context menu (`快速编辑`, `Copy Text`, `删除高亮`), delete alert, empty states, and `"松手合并"` badge.
- `Sources/JustHighlightsUI/Views/QuickEditHighlightSheet.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize header, section titles, placeholders, footer shortcut hint, and `"取消"` / `"保存"`.
- `Sources/JustHighlightsUI/Views/MenuBarView.swift`:
  - Read `@Environment(\.appLanguage) private var language`.
  - Localize accessibility status badges & tooltip, recent highlights header/hint/empty state/`已复制`, and action buttons (`打开主窗口`, `偏好设置`, `退出 JustHighlights`).

- [ ] **Step 4: Audit for any stray hardcoded UI strings and run full test suite (GREEN)**

Run a quick grep across `Sources/JustHighlightsUI` and `Sources/JustHighlightsApp` to verify zero unintended hardcoded Chinese or mixed English UI strings remain, then run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All test suites PASS with 0 Swift warnings.

- [ ] **Step 5: Commit**

```bash
git add Sources/JustHighlightsApp Sources/JustHighlightsUI Tests/JustHighlightsUITests
git commit -m "feat(ui): localize all SwiftUI views and add Settings and Onboarding language switchers"
```

---

### Task 5: macOS `.app` Bundle Localization (`Info.plist`, `InfoPlist.strings`, `bundle-app.sh`) & End-to-End Verification

**Files:**
- Modify: `AppSupport/Info.plist`
- Create: `AppSupport/Localizations/en.lproj/InfoPlist.strings`
- Create: `AppSupport/Localizations/zh-Hans.lproj/InfoPlist.strings`
- Create: `AppSupport/Localizations/zh-Hant.lproj/InfoPlist.strings`
- Modify: `scripts/bundle-app.sh`
- Create: `Tests/AppLocalizationTests/BundlePackagingTests.swift`

**Interfaces:**
- Consumes: `AppLocalization` SwiftPM resource bundle (`JustHighlights_AppLocalization.bundle`), `AppSupport/Info.plist`, `AppSupport/Localizations/*.lproj`
- Produces:
  - Localized `build/JustHighlights.app` with `CFBundleLocalizations` (`en`, `zh-Hans`, `zh-Hant`), top-level `Contents/Resources/{en,zh-Hans,zh-Hant}.lproj/InfoPlist.strings`, and `Contents/Resources/JustHighlights_AppLocalization.bundle`.

- [ ] **Step 1: Write failing packaging tests in `Tests/AppLocalizationTests/BundlePackagingTests.swift`**

Create `@Suite("App Bundle Localization Packaging")` locating the repository root from `#filePath` and asserting:
1. `infoPlistDeclaresAllThreeCFBundleLocalizations()`:
   - Parse `AppSupport/Info.plist` via `PropertyListSerialization`; assert `CFBundleLocalizations as? [String]` equals `["en", "zh-Hans", "zh-Hant"]`.
2. `infoPlistStringsExistAndDefineAppleEventsUsageDescriptionForAllLanguages()`:
   - For each code in `["en", "zh-Hans", "zh-Hant"]`, load `AppSupport/Localizations/<code>.lproj/InfoPlist.strings` via `NSDictionary(contentsOf:)` and assert `"NSAppleEventsUsageDescription"` exists and matches the confirmed spec copy verbatim.

- [ ] **Step 2: Run targeted test to verify it fails (RED)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete --filter BundlePackagingTests
```
Expected: FAIL (`CFBundleLocalizations` missing; `AppSupport/Localizations/*.lproj/InfoPlist.strings` do not exist).

- [ ] **Step 3: Update `AppSupport/Info.plist`, create `InfoPlist.strings`, and update `scripts/bundle-app.sh`**

- `AppSupport/Info.plist`: add `<key>CFBundleLocalizations</key>` with `<array><string>en</string><string>zh-Hans</string><string>zh-Hant</string></array>`.
- Create `AppSupport/Localizations/{en,zh-Hans,zh-Hant}.lproj/InfoPlist.strings` with the confirmed `NSAppleEventsUsageDescription` strings from Spec Section 6.4.
- `scripts/bundle-app.sh`:
  - Copy `AppSupport/Localizations/*.lproj` into `${RESOURCES_DIR}/` (failing fast if `AppSupport/Localizations` or any expected `.lproj` directory is missing).
  - Verify `${RESOURCES_DIR}/JustHighlights_AppLocalization.bundle` and `${RESOURCES_DIR}/{en,zh-Hans,zh-Hant}.lproj/InfoPlist.strings` exist before `codesign`.

- [ ] **Step 4: Run full test suite & bundle script to verify (GREEN)**

Run:
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete
```
Expected: All test suites PASS (including `CoreModelTests` verifying `MarkdownExporter` output is unchanged) with **0 Swift compiler warnings**.

Run:
```bash
./scripts/bundle-app.sh
```
Expected: Succeeds and outputs `==> Bundle ready: .../build/JustHighlights.app`. Verify `plutil -extract CFBundleLocalizations raw build/JustHighlights.app/Contents/Info.plist` and `ls build/JustHighlights.app/Contents/Resources/` show `en.lproj`, `zh-Hans.lproj`, `zh-Hant.lproj`, and `JustHighlights_AppLocalization.bundle`.

- [ ] **Step 5: Commit**

```bash
git add AppSupport/Info.plist AppSupport/Localizations scripts/bundle-app.sh Tests/AppLocalizationTests/BundlePackagingTests.swift
git commit -m "feat(app): bundle en, zh-Hans, and zh-Hant localizations into JustHighlights.app"
```
