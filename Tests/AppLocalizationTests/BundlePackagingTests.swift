import Foundation
import Testing

@Suite("App Bundle Localization Packaging")
struct BundlePackagingTests {
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // AppLocalizationTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    @Test("AppSupport/Info.plist declares en, zh-Hans, and zh-Hant in CFBundleLocalizations")
    func infoPlistDeclaresAllThreeCFBundleLocalizations() throws {
        let infoPlistURL = Self.repositoryRoot
            .appendingPathComponent("AppSupport", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        let data = try Data(contentsOf: infoPlistURL)
        let plistObject = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )
        let plist = try #require(plistObject as? [String: Any])

        let localizations = try #require(plist["CFBundleLocalizations"] as? [String])
        #expect(localizations == ["en", "zh-Hans", "zh-Hant"])

        let developmentRegion = try #require(plist["CFBundleDevelopmentRegion"] as? String)
        #expect(developmentRegion == "en")

        let fallbackUsageDescription = try #require(plist["NSAppleEventsUsageDescription"] as? String)
        #expect(!fallbackUsageDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("InfoPlist.strings exist and define exact NSAppleEventsUsageDescription for all three languages")
    func infoPlistStringsExistAndDefineAppleEventsUsageDescriptionForAllLanguages() throws {
        let expectedDescriptions: [(code: String, description: String)] = [
            (
                "en",
                "JustHighlights needs to read the URL and title of your active browser tab to automatically organize your reading highlights."
            ),
            (
                "zh-Hans",
                "JustHighlights 需要读取浏览器当前标签页的网址和标题，以便自动归类你的阅读高亮。"
            ),
            (
                "zh-Hant",
                "JustHighlights 需要讀取瀏覽器目前分頁的網址與標題，以便自動歸類你的閱讀高亮。"
            )
        ]

        let localizationsDir = Self.repositoryRoot
            .appendingPathComponent("AppSupport", isDirectory: true)
            .appendingPathComponent("Localizations", isDirectory: true)

        for entry in expectedDescriptions {
            let stringsURL = localizationsDir
                .appendingPathComponent("\(entry.code).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings", isDirectory: false)

            #expect(
                FileManager.default.fileExists(atPath: stringsURL.path),
                "Missing \(entry.code).lproj/InfoPlist.strings at \(stringsURL.path)"
            )

            let dictionary = try #require(
                NSDictionary(contentsOf: stringsURL) as? [String: String],
                "Failed to parse \(entry.code).lproj/InfoPlist.strings"
            )
            let actualDescription = try #require(
                dictionary["NSAppleEventsUsageDescription"],
                "Missing NSAppleEventsUsageDescription in \(entry.code).lproj/InfoPlist.strings"
            )
            #expect(actualDescription == entry.description)
        }
    }

    @Test("bundle-app.sh copies AppSupport/Localizations and validates bundled localization assets")
    func bundleScriptReferencesLocalizationsAndValidation() throws {
        let scriptURL = Self.repositoryRoot
            .appendingPathComponent("scripts", isDirectory: true)
            .appendingPathComponent("bundle-app.sh", isDirectory: false)
        let contents = try String(contentsOf: scriptURL, encoding: .utf8)

        #expect(contents.contains("AppSupport/Localizations"))
        #expect(contents.contains("JustHighlights_AppLocalization.bundle"))
        #expect(contents.contains("JustHighlights_JustHighlightsUI.bundle"))
        #expect(contents.contains("InfoPlist.strings"))
        #expect(contents.contains("zh-Hans"))
        #expect(contents.contains("zh-Hant"))
    }
}
