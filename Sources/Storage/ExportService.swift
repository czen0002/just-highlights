import CoreModel
import Foundation

public enum ExportService {
    public static func exportSource(
        _ sourceID: UUID,
        from repo: any HighlightRepository,
        to fileURL: URL,
        exportedAt: Date = Date()
    ) throws {
        let summaries = try repo.fetchSourceSummaries()
        guard let summary = summaries.first(where: { $0.id == sourceID }) else {
            throw StorageError.sourceNotFound(sourceID)
        }

        let highlights = try repo.fetchHighlights(filter: .source(sourceID), searchQuery: "")
        let markdown = MarkdownExporter.formatSource(
            summary.source,
            highlights: highlights,
            exportedAt: exportedAt
        )

        let parentDirectory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parentDirectory,
            withIntermediateDirectories: true
        )
        try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    public static func exportAllSources(
        from repo: any HighlightRepository,
        to directoryURL: URL,
        exportedAt: Date = Date()
    ) throws -> [URL] {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let summaries = try repo.fetchSourceSummaries()
        return try exportSummaries(
            summaries,
            from: repo,
            to: directoryURL,
            exportedAt: exportedAt
        )
    }

    public static func exportSources(
        _ sourceIDs: Set<UUID>,
        from repo: any HighlightRepository,
        to directoryURL: URL,
        exportedAt: Date = Date()
    ) throws -> [URL] {
        guard !sourceIDs.isEmpty else {
            return []
        }

        let summaries = try repo.fetchSourceSummaries().filter { sourceIDs.contains($0.id) }
        guard !summaries.isEmpty else {
            return []
        }

        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        return try exportSummaries(
            summaries,
            from: repo,
            to: directoryURL,
            exportedAt: exportedAt
        )
    }

    private static func exportSummaries(
        _ summaries: [SourceSummary],
        from repo: any HighlightRepository,
        to directoryURL: URL,
        exportedAt: Date
    ) throws -> [URL] {
        var usedFileNames: Set<String> = []
        var exportedURLs: [URL] = []
        exportedURLs.reserveCapacity(summaries.count)

        for summary in summaries {
            let fileName = MarkdownExporter.safeFileName(
                forTitle: summary.source.title,
                existingNames: usedFileNames
            )
            usedFileNames.insert(fileName)

            let highlights = try repo.fetchHighlights(filter: .source(summary.id), searchQuery: "")
            let markdown = MarkdownExporter.formatSource(
                summary.source,
                highlights: highlights,
                exportedAt: exportedAt
            )

            let fileURL = directoryURL.appendingPathComponent(fileName, isDirectory: false)
            try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
            exportedURLs.append(fileURL)
        }

        return exportedURLs
    }
}
