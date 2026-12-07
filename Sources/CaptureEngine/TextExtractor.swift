import Foundation

public protocol TextExtracting: Sendable {
    func extractSelectedText(pid: pid_t) async -> String?
}

public final class TextExtractor: TextExtracting, Sendable {
    private let ax: any AccessibilityClient
    private let pasteboard: any PasteboardClient
    private let keyPoster: any KeyEventPoster
    private let pollIntervalNanoseconds: UInt64
    private let timeoutNanoseconds: UInt64

    public init(
        ax: any AccessibilityClient,
        pasteboard: any PasteboardClient,
        keyPoster: any KeyEventPoster,
        pollIntervalNanoseconds: UInt64 = 15_000_000,
        timeoutNanoseconds: UInt64 = 250_000_000
    ) {
        self.ax = ax
        self.pasteboard = pasteboard
        self.keyPoster = keyPoster
        self.pollIntervalNanoseconds = pollIntervalNanoseconds
        self.timeoutNanoseconds = timeoutNanoseconds
    }

    public func extractSelectedText(pid: pid_t) async -> String? {
        if let axText = Self.normalizedNonEmptyText(ax.focusedSelectedText(pid: pid)) {
            return axText
        }

        if Task.isCancelled {
            return nil
        }

        let backup = pasteboard.snapshot()
        let beforeCount = pasteboard.changeCount
        defer {
            pasteboard.restore(backup, markTransient: true)
        }

        keyPoster.postCommandC()

        let clock = ContinuousClock()
        let deadline = clock.now + .nanoseconds(Int64(clamping: timeoutNanoseconds))
        let pollDuration = Duration.nanoseconds(Int64(clamping: pollIntervalNanoseconds))

        while true {
            if pasteboard.changeCount != beforeCount {
                return Self.normalizedNonEmptyText(pasteboard.readPlainText())
            }

            if Task.isCancelled {
                return nil
            }

            let now = clock.now
            if now >= deadline {
                return nil
            }

            let remaining = now.duration(to: deadline)
            let sleepDuration = min(pollDuration, remaining)

            do {
                try await Task.sleep(for: sleepDuration, clock: clock)
            } catch {
                return nil
            }
        }
    }

    private static func normalizedNonEmptyText(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
