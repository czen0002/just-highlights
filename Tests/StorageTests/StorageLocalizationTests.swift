import AppLocalization
import Foundation
import Testing
@testable import Storage

enum StorageTestLocalizationLock {
    private static let lock = NSLock()

    static func withLanguage<T>(
        _ language: ResolvedLanguage,
        perform body: () throws -> T
    ) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try AppLocalization.withLanguage(language, perform: body)
    }
}

@Suite("Storage Localization", .serialized)
struct StorageLocalizationTests {
    @Test("All 7 StorageError cases localize accurately across zh-Hans, zh-Hant, and en")
    func storageErrorDescriptionsAcrossAllLanguages() {
        for language in ResolvedLanguage.allCases {
            StorageTestLocalizationLock.withLanguage(language) {
                #expect(
                    StorageError.highlightNotFound(UUID()).errorDescription
                        == L10n.StorageError.highlightNotFound(language: language)
                )
                #expect(
                    StorageError.sourceNotFound(UUID()).errorDescription
                        == L10n.StorageError.sourceNotFound(language: language)
                )
                #expect(
                    StorageError.invalidUUID("bad-id").errorDescription
                        == L10n.StorageError.invalidUUID("bad-id", language: language)
                )
                #expect(
                    StorageError.invalidSourceKind("unknown").errorDescription
                        == L10n.StorageError.invalidSourceKind("unknown", language: language)
                )
                #expect(
                    StorageError.duplicateSourceCanonicalKey("/tmp/doc.pdf").errorDescription
                        == L10n.StorageError.duplicateSourceCanonicalKey(language: language)
                )
                #expect(
                    StorageError.invalidLocalFilePath("/tmp/missing.pdf").errorDescription
                        == L10n.StorageError.invalidLocalFilePath(language: language)
                )
                #expect(
                    StorageError.notImplemented("sync").errorDescription
                        == L10n.StorageError.notImplemented("sync", language: language)
                )
            }
        }

        // Verify distinct localized output across the three languages.
        let zhHans = StorageTestLocalizationLock.withLanguage(.zhHans) {
            StorageError.highlightNotFound(UUID()).errorDescription
        }
        let zhHant = StorageTestLocalizationLock.withLanguage(.zhHant) {
            StorageError.highlightNotFound(UUID()).errorDescription
        }
        let en = StorageTestLocalizationLock.withLanguage(.en) {
            StorageError.highlightNotFound(UUID()).errorDescription
        }
        #expect(zhHans == "找不到指定的高亮记录")
        #expect(zhHant == "找不到指定的高亮紀錄")
        #expect(en == "The specified highlight could not be found.")
    }
}
