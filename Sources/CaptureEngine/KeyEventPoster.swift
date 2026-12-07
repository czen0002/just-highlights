import CoreGraphics
import Foundation

public protocol KeyEventPoster: Sendable {
    func postCommandC()
}

public struct LiveKeyEventPoster: KeyEventPoster, Sendable {
    /// Virtual key code for ANSI 'C' (`kVK_ANSI_C`).
    public static let commandCVirtualKey: CGKeyCode = 8

    public init() {}

    public func postCommandC() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        guard
            let keyDown = CGEvent(
                keyboardEventSource: source,
                virtualKey: Self.commandCVirtualKey,
                keyDown: true
            ),
            let keyUp = CGEvent(
                keyboardEventSource: source,
                virtualKey: Self.commandCVirtualKey,
                keyDown: false
            )
        else {
            return
        }

        // Strictly isolate modifiers to Command so held hotkey modifiers (e.g. Option/Shift) never leak.
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
