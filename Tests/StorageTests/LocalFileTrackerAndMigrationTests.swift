import Foundation
import GRDB
import Testing
@testable import CoreModel
@testable import Storage

@Suite("LocalFileTracker & v2 Migration")
struct LocalFileTrackerAndMigrationTests {
    private func makeTemporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("JustHighlights-Task1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Source.fileBookmark defaults to nil and stores explicit bookmark Data")
    func sourceFileBookmarkProperty() {
        let defaultSource = Source(
            kind: .pdf,
            canonicalKey: "file:/tmp/default.pdf",
            title: "default.pdf",
            filePath: "/tmp/default.pdf",
            appName: "Preview",
            appBundleID: "com.apple.Preview"
        )
        #expect(defaultSource.fileBookmark == nil)

        let bookmarkBytes = Data([0x01, 0x02, 0x03, 0x04])
        let sourceWithBookmark = Source(
            kind: .pdf,
            canonicalKey: "file:/tmp/bookmarked.pdf",
            title: "bookmarked.pdf",
            filePath: "/tmp/bookmarked.pdf",
            fileBookmark: bookmarkBytes,
            appName: "Preview",
            appBundleID: "com.apple.Preview"
        )
        #expect(sourceWithBookmark.fileBookmark == bookmarkBytes)
    }

    @Test("v1_initial database migrates to v2_source_file_bookmark preserving existing rows")
    func v1ToV2Migration() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("legacy-v1.sqlite", isDirectory: false)
        let existingSourceID = UUID().uuidString

        do {
            let legacyQueue = try DatabaseQueue(path: dbURL.path(percentEncoded: false))
            var v1Migrator = DatabaseMigrator()
            v1Migrator.registerMigration("v1_initial") { db in
                try db.execute(sql: """
                    CREATE TABLE sources (
                        id            TEXT PRIMARY KEY,
                        kind          TEXT NOT NULL,
                        canonical_key TEXT NOT NULL UNIQUE,
                        title         TEXT NOT NULL,
                        url           TEXT,
                        file_path     TEXT,
                        app_name      TEXT NOT NULL,
                        app_bundle_id TEXT NOT NULL,
                        created_at    REAL NOT NULL,
                        updated_at    REAL NOT NULL
                    );

                    CREATE TABLE highlights (
                        id         TEXT PRIMARY KEY,
                        source_id  TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
                        quote      TEXT NOT NULL,
                        note       TEXT NOT NULL DEFAULT '',
                        created_at REAL NOT NULL,
                        updated_at REAL NOT NULL
                    );

                    CREATE TABLE tags (
                        id              TEXT PRIMARY KEY,
                        name            TEXT NOT NULL,
                        normalized_name TEXT NOT NULL UNIQUE
                    );

                    CREATE TABLE highlight_tags (
                        highlight_id TEXT NOT NULL REFERENCES highlights(id) ON DELETE CASCADE,
                        tag_id       TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                        PRIMARY KEY (highlight_id, tag_id)
                    );

                    CREATE VIRTUAL TABLE highlights_fts USING fts5(
                        highlight_id UNINDEXED,
                        quote,
                        note,
                        source_title,
                        tokenize = 'trigram'
                    );

                    CREATE INDEX idx_highlights_source_id ON highlights(source_id);
                    CREATE INDEX idx_highlights_created_at ON highlights(created_at DESC);
                    CREATE INDEX idx_highlight_tags_tag_id ON highlight_tags(tag_id);
                    """)
            }
            try v1Migrator.migrate(legacyQueue)

            try legacyQueue.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO sources (
                            id, kind, canonical_key, title, url, file_path,
                            app_name, app_bundle_id, created_at, updated_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        existingSourceID,
                        "pdf",
                        "file:/Users/example/Legacy.pdf",
                        "Legacy.pdf",
                        nil,
                        "/Users/example/Legacy.pdf",
                        "Preview",
                        "com.apple.Preview",
                        100.0,
                        200.0
                    ]
                )
            }
        }

        let manager = try DatabaseManager.openOnDisk(at: dbURL)

        let columnNames = try manager.dbWriter.read { db in
            try db.columns(in: "sources").map(\.name)
        }
        #expect(columnNames.contains("file_bookmark"))

        let appliedMigrations = try manager.dbWriter.read { db in
            try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier")
        }
        #expect(appliedMigrations.contains("v1_initial"))
        #expect(appliedMigrations.contains("v2_source_file_bookmark"))

        let row = try manager.dbWriter.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT id, title, file_path, file_bookmark FROM sources WHERE id = ?",
                arguments: [existingSourceID]
            )
        }
        let existingRow = try #require(row)
        #expect((existingRow["id"] as String?) == existingSourceID)
        #expect((existingRow["title"] as String?) == "Legacy.pdf")
        #expect((existingRow["file_path"] as String?) == "/Users/example/Legacy.pdf")
        #expect((existingRow["file_bookmark"] as Data?) == nil)
    }

    @Test("Bookmark resolves after moving and renaming a real temporary PDF")
    func bookmarkTracksMovedAndRenamedPDF() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let originalURL = tempDir.appendingPathComponent("Original.pdf", isDirectory: false)
        try Data("%PDF-1.4\n%test\n".utf8).write(to: originalURL)

        #expect(tracker.isAccessibleLocalFile(atPath: originalURL.path(percentEncoded: false)))
        let bookmark = try #require(tracker.createBookmark(forPath: originalURL.path(percentEncoded: false)))

        let nestedDir = tempDir.appendingPathComponent("MovedSubdir", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        let movedURL = nestedDir.appendingPathComponent("RenamedPaper.pdf", isDirectory: false)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)

        #expect(!tracker.isAccessibleLocalFile(atPath: originalURL.path(percentEncoded: false)))
        #expect(tracker.isAccessibleLocalFile(atPath: movedURL.path(percentEncoded: false)))

        let resolved = try #require(tracker.resolveBookmark(bookmark))
        #expect(tracker.isSameFile(pathA: resolved.path, pathB: movedURL.path(percentEncoded: false)))
    }

    @Test("Missing file, directory, relative path, deleted bookmarked file, and Trash URL detection")
    func edgeCasesAndTrashDetection() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()
        let missingPath = tempDir.appendingPathComponent("DoesNotExist.pdf").path(percentEncoded: false)
        #expect(!tracker.isAccessibleLocalFile(atPath: missingPath))
        #expect(tracker.createBookmark(forPath: missingPath) == nil)

        // Directory is not an accessible file
        #expect(!tracker.isAccessibleLocalFile(atPath: tempDir.path(percentEncoded: false)))
        #expect(tracker.createBookmark(forPath: tempDir.path(percentEncoded: false)) == nil)

        // Relative path is rejected
        #expect(!tracker.isAccessibleLocalFile(atPath: "relative/paper.pdf"))
        #expect(tracker.createBookmark(forPath: "relative/paper.pdf") == nil)

        // Deleted file after bookmark creation resolves to nil
        let ephemeralURL = tempDir.appendingPathComponent("Ephemeral.pdf", isDirectory: false)
        try Data("%PDF-1.4\n".utf8).write(to: ephemeralURL)
        let bookmark = try #require(tracker.createBookmark(forPath: ephemeralURL.path(percentEncoded: false)))
        try FileManager.default.removeItem(at: ephemeralURL)
        #expect(tracker.resolveBookmark(bookmark) == nil)
        #expect(tracker.resolveBookmark(Data("not-a-bookmark".utf8)) == nil)

        // Trash URL detection
        let userTrashPath = ("~/.Trash/paper.pdf" as NSString).expandingTildeInPath
        #expect(LiveLocalFileTracker.isTrashURL(URL(fileURLWithPath: userTrashPath)))
        #expect(LiveLocalFileTracker.isTrashURL(URL(fileURLWithPath: "/Users/test/.Trash/paper.pdf")))
        #expect(LiveLocalFileTracker.isTrashURL(URL(fileURLWithPath: "/Volumes/External/.Trashes/501/paper.pdf")))

        // Non-Trash paths must not false-positive
        #expect(
            !LiveLocalFileTracker.isTrashURL(
                URL(fileURLWithPath: "/Users/test/Library/Mobile Documents/3L68KQB4HG~com~readdle~CommonDocuments/Documents/Book.pdf")
            )
        )
        #expect(!LiveLocalFileTracker.isTrashURL(URL(fileURLWithPath: "/Users/test/Documents/TrashNotes.pdf")))
    }

    @Test("normalizePath and isSameFile handle tilde, dot-dot, whitespace, symlinks, and distinct files")
    func normalizePathAndIsSameFile() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tracker = LiveLocalFileTracker()

        // normalizePath
        let expectedHome = ("~/Documents/Paper.pdf" as NSString).expandingTildeInPath
        #expect(tracker.normalizePath("  ~/Documents/Sub/../Paper.pdf \n") == (expectedHome as NSString).standardizingPath)
        #expect(tracker.normalizePath("/tmp/a/b/../c.pdf") == ("/tmp/a/c.pdf" as NSString).standardizingPath)
        #expect(tracker.normalizePath("   \n\t ") == nil)
        #expect(tracker.normalizePath("") == nil)
        #expect(tracker.normalizePath("relative/path.pdf") == nil)
        #expect(tracker.normalizePath("./local.pdf") == nil)

        // isSameFile across symlink vs distinct files
        let fileA = tempDir.appendingPathComponent("Alpha.pdf", isDirectory: false)
        let fileB = tempDir.appendingPathComponent("Beta.pdf", isDirectory: false)
        try Data("alpha".utf8).write(to: fileA)
        try Data("beta".utf8).write(to: fileB)

        let symlinkToA = tempDir.appendingPathComponent("AlphaLink.pdf", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkToA, withDestinationURL: fileA)

        #expect(
            tracker.isSameFile(
                pathA: fileA.path(percentEncoded: false),
                pathB: symlinkToA.path(percentEncoded: false)
            )
        )
        #expect(
            !tracker.isSameFile(
                pathA: fileA.path(percentEncoded: false),
                pathB: fileB.path(percentEncoded: false)
            )
        )
        #expect(!tracker.isSameFile(pathA: "relative.pdf", pathB: fileA.path(percentEncoded: false)))
    }
}
