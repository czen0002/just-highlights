import AppKit
import CaptureEngine
import CoreModel
import Foundation
import Storage

public protocol FrontmostAppProviding: Sendable {
    func currentFrontmostApp() -> FrontmostAppInfo?
}

public final class LiveFrontmostAppProvider: FrontmostAppProviding, Sendable {
    public init() {}

    public func currentFrontmostApp() -> FrontmostAppInfo? {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return nil
        }

        let rawName = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false) ? rawName! : "Unknown App"
        let bundleID = app.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return FrontmostAppInfo(
            pid: app.processIdentifier,
            name: name,
            bundleID: bundleID
        )
    }
}

public enum CaptureEvent: Equatable, Sendable {
    case saved(HighlightDetail, mode: CaptureMode)
    case pendingNote(CapturedPayload)
    case duplicateSkipped(quotePreview: String)
    case inProgressIgnored
    case emptySelection
    case missingAccessibilityPermission
    case failure(String)
}

public enum PendingCaptureCommitError: Error, LocalizedError, Sendable {
    case sourceRenameFailed(detail: HighlightDetail, underlying: any Error)

    public var errorDescription: String? {
        switch self {
        case .sourceRenameFailed(_, let underlying):
            return underlying.localizedDescription
        }
    }
}

public actor CaptureCoordinator {
    public static let duplicateWindowSeconds: TimeInterval = 3.0
    private static let quotePreviewMaxLength = 80

    private struct LastCapture {
        let highlightID: UUID
        let canonicalKey: String
        let quote: String
        let timestamp: Date
    }

    private let repository: any HighlightRepository
    private let accessibility: any AccessibilityClient
    private let frontmostAppProvider: any FrontmostAppProviding
    private let textExtractor: any TextExtracting
    private let sourceResolver: any SourceResolving
    private let settings: any CaptureSettingsProviding
    private let now: @Sendable () -> Date

    private var lastCapture: LastCapture?
    private var isCapturing = false

    public init(
        repository: any HighlightRepository,
        accessibility: any AccessibilityClient,
        frontmostAppProvider: any FrontmostAppProviding,
        textExtractor: any TextExtracting,
        sourceResolver: any SourceResolving,
        settings: any CaptureSettingsProviding,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.repository = repository
        self.accessibility = accessibility
        self.frontmostAppProvider = frontmostAppProvider
        self.textExtractor = textExtractor
        self.sourceResolver = sourceResolver
        self.settings = settings
        self.now = now
    }

    public func handleCapture(mode: CaptureMode) async -> CaptureEvent {
        guard !isCapturing else {
            return .inProgressIgnored
        }
        isCapturing = true
        defer { isCapturing = false }

        guard accessibility.isTrusted() else {
            return .missingAccessibilityPermission
        }

        guard let app = frontmostAppProvider.currentFrontmostApp() else {
            return .emptySelection
        }

        guard let rawText = await textExtractor.extractSelectedText(pid: app.pid) else {
            return .emptySelection
        }

        let trimmedRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRaw.isEmpty else {
            return .emptySelection
        }

        let source = sourceResolver.resolve(app: app)
        let finalQuote: String
        if source.kind == .pdf && settings.cleanPDFLineBreaks {
            finalQuote = PDFTextCleaner.clean(rawText)
        } else {
            finalQuote = trimmedRaw
        }

        guard !finalQuote.isEmpty else {
            return .emptySelection
        }

        let captureTime = now()
        if let lastCapture,
           lastCapture.canonicalKey == source.canonicalKey,
           lastCapture.quote == finalQuote {
            let elapsed = captureTime.timeIntervalSince(lastCapture.timestamp)
            if elapsed >= 0 && elapsed <= Self.duplicateWindowSeconds {
                return .duplicateSkipped(quotePreview: Self.makeQuotePreview(finalQuote))
            }
        }

        let payload = CapturedPayload(
            quote: finalQuote,
            source: source,
            capturedAt: captureTime
        )

        if mode == .withNote {
            return .pendingNote(payload)
        }

        do {
            let detail = try repository.saveCaptured(payload, note: "", tagNames: [])
            lastCapture = LastCapture(
                highlightID: detail.id,
                canonicalKey: source.canonicalKey,
                quote: finalQuote,
                timestamp: captureTime
            )
            return .saved(detail, mode: mode)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    public func commitPendingCapture(
        _ payload: CapturedPayload,
        sourceTitle: String,
        note: String,
        tagNames: [String],
        didEditSourceTitle: Bool
    ) throws -> HighlightDetail {
        let trimmedTitle = sourceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var payloadToSave = payload
        if didEditSourceTitle && !trimmedTitle.isEmpty {
            payloadToSave.source.title = trimmedTitle
        }

        var detail = try repository.saveCaptured(payloadToSave, note: note, tagNames: tagNames)
        lastCapture = LastCapture(
            highlightID: detail.id,
            canonicalKey: payload.source.canonicalKey,
            quote: payload.quote,
            timestamp: now()
        )

        if didEditSourceTitle && !trimmedTitle.isEmpty && trimmedTitle != detail.source.title {
            do {
                try repository.renameSource(id: detail.source.id, newTitle: trimmedTitle)
                detail.source.title = trimmedTitle
            } catch {
                throw PendingCaptureCommitError.sourceRenameFailed(detail: detail, underlying: error)
            }
        }

        return detail
    }

    public func undoCapturedHighlight(id: UUID) throws {
        try repository.deleteHighlightAndPruneEmptySource(id: id)
        if lastCapture?.highlightID == id {
            lastCapture = nil
        }
    }

    private static func makeQuotePreview(_ quote: String) -> String {
        let collapsed = quote
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard collapsed.count > quotePreviewMaxLength else {
            return collapsed
        }

        return String(collapsed.prefix(quotePreviewMaxLength - 1)) + "…"
    }
}
