import Foundation
import GRDB

public final class DatabaseManager: Sendable {
    public let dbWriter: any DatabaseWriter

    private init(dbWriter: any DatabaseWriter) throws {
        self.dbWriter = dbWriter
        try Self.migrator.migrate(dbWriter)
    }

    public static func defaultDatabaseURL() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )
        return appSupport
            .appendingPathComponent("JustHighlights", isDirectory: true)
            .appendingPathComponent("library.sqlite", isDirectory: false)
    }

    public static func openOnDisk(at url: URL? = nil) throws -> DatabaseManager {
        let databaseURL = try url ?? defaultDatabaseURL()
        let parentDirectory = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parentDirectory,
            withIntermediateDirectories: true
        )
        let pool = try DatabasePool(
            path: databaseURL.path(percentEncoded: false),
            configuration: makeConfiguration()
        )
        return try DatabaseManager(dbWriter: pool)
    }

    public static func openInMemory() throws -> DatabaseManager {
        let queue = try DatabaseQueue(configuration: makeConfiguration())
        return try DatabaseManager(dbWriter: queue)
    }

    private static func makeConfiguration() -> Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        return configuration
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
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
        migrator.registerMigration("v2_source_file_bookmark") { db in
            try db.execute(sql: """
                ALTER TABLE sources ADD COLUMN file_bookmark BLOB;
                """)
        }
        return migrator
    }
}
