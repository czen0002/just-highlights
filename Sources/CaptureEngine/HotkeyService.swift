import KeyboardShortcuts

public enum CaptureMode: Equatable, Sendable {
    case silent
    case withNote
}

public protocol HotkeyServicing: Sendable {
    @MainActor func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void)
}

extension KeyboardShortcuts.Name {
    public static let captureSilent = Self(
        "captureSilent",
        default: .init(.h, modifiers: [.option, .shift])
    )
    public static let captureWithNote = Self(
        "captureWithNote",
        default: .init(.n, modifiers: [.option, .shift])
    )
}

public final class HotkeyService: HotkeyServicing, Sendable {
    public init() {}

    @MainActor
    public func register(onTrigger: @escaping @Sendable (CaptureMode) -> Void) {
        KeyboardShortcuts.removeHandler(for: .captureSilent)
        KeyboardShortcuts.removeHandler(for: .captureWithNote)

        KeyboardShortcuts.onKeyUp(for: .captureSilent) {
            onTrigger(.silent)
        }
        KeyboardShortcuts.onKeyUp(for: .captureWithNote) {
            onTrigger(.withNote)
        }
    }
}
