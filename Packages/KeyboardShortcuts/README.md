# KeyboardShortcuts (Vendored)

Vendored from upstream `https://github.com/sindresorhus/KeyboardShortcuts` v2.4.0 (MIT License; see `license`).
Local patches:
- Removed the 3 `#Preview` blocks in `Sources/KeyboardShortcuts/Recorder.swift` (lines 172–185) so the package builds on Apple Command Line Tools without Xcode's `PreviewsMacros` plugin.
- Lowered `Package.swift` `swift-tools-version` to `5.10` (defaulting to Swift 5 language mode and dropping the unvendored `KeyboardShortcutsTests` target) for Swift 5.10+ compatibility.
