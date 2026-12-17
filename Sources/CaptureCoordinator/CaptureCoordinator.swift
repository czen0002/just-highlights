import AppKit
import AppLocalization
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
        let name = (rawName?.isEmpty == false) ? rawName! : L10n.Capture.unknownApp()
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
    private static let quotePreviewMaxLength = 80

    private let repository: any HighlightRepository
    private let accessibility: any AccessibilityClient
    private let frontmostAppProvider: any FrontmostAppProviding
    private let textExtractor: any TextExtracting
    private let sourceResolver: any SourceResolving
    private let settings: any CaptureSettingsProviding
    private let now: @Sendable () -> Date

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

        do {
            if try repository.hasDuplicateHighlight(for: source, quote: finalQuote) {
                return .duplicateSkipped(quotePreview: Self.makeQuotePreview(finalQuote))
            }
        } catch {
            return .failure(error.localizedDescription)
        }

        let payload = CapturedPayload(
            quote: finalQuote,
            source: source,
            capturedAt: now()
        )

        if mode == .withNote {
            return .pendingNote(payload)
        }

        do {
            let detail = try repository.saveCaptured(payload, note: "", tagNames: [])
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
