import AppKit
import CoreText
import Foundation
import SwiftUI

// MARK: - Bundled Font Registration

public enum SageFontRegistrar {
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var hasRegistered = false

        func runOnce(_ body: () -> Void) {
            lock.lock()
            defer { lock.unlock() }
            guard !hasRegistered else { return }
            body()
            hasRegistered = true
        }
    }

    private static let state = State()

    public static var bundledFontURLs: [URL] {
        var byPath: [String: URL] = [:]
        let candidates =
            (Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])

        for url in candidates {
            byPath[url.standardizedFileURL.path] = url
        }

        return byPath.values.sorted { lhs, rhs in
            lhs.lastPathComponent < rhs.lastPathComponent
        }
    }

    public static func registerFontsIfNeeded() {
        state.runOnce {
            for url in bundledFontURLs {
                var error: Unmanaged<CFError>?
                _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
                error?.release()
            }
        }
    }
}

// MARK: - Typography Tokens

public enum SageFontFamily: Sendable {
    case newsreader
    case prozaLibre
    case redHatMono
}

public enum SageTextStyle: CaseIterable, Sendable {
    case headlineLg
    case headlineLgMobile
    case titleLg
    case titleMd
    case quoteLg
    case quoteMd
    case bodyMd
    case bodySm
    case labelLg
    case labelMd
    case labelSm
    case monoSm

    public var family: SageFontFamily {
        switch self {
        case .headlineLg, .headlineLgMobile, .quoteLg, .quoteMd:
            return .newsreader
        case .titleLg, .titleMd, .bodyMd, .bodySm, .labelLg, .labelMd, .labelSm:
            return .prozaLibre
        case .monoSm:
            return .redHatMono
        }
    }

    public var fontSize: CGFloat {
        switch self {
        case .headlineLg: return 28
        case .headlineLgMobile: return 22
        case .titleLg: return 18
        case .titleMd: return 15
        case .quoteLg: return 19
        case .quoteMd: return 15
        case .bodyMd: return 14
        case .bodySm: return 13
        case .labelLg: return 13
        case .labelMd: return 12
        case .labelSm: return 12
        case .monoSm: return 12
        }
    }

    public var lineHeight: CGFloat {
        switch self {
        case .headlineLg: return 34
        case .headlineLgMobile: return 28
        case .titleLg: return 24
        case .titleMd: return 21
        case .quoteLg: return 30
        case .quoteMd: return 24
        case .bodyMd: return 21
        case .bodySm: return 19
        case .labelLg: return 18
        case .labelMd: return 16
        case .labelSm: return 15
        case .monoSm: return 16
        }
    }

    public var naturalLineHeight: CGFloat {
        let font = SageTypography.nsFont(for: self)
        return ceil(font.ascender - font.descender + font.leading)
    }

    public var lineSpacing: CGFloat {
        max(0, lineHeight - naturalLineHeight)
    }

    /// Vertical top breathing room needed inside clipped/scrollable containers when
    /// CoreText's CJK fallback font has a taller ascender than the primary font
    /// (e.g. PingFang SC fallback alongside Newsreader), preventing first-line top clipping.
    public var cjkTopOverflowInset: CGFloat {
        let primaryFont = SageTypography.nsFont(for: self)
        let fallbackFont = CTFontCreateForString(
            primaryFont as CTFont,
            "汉" as CFString,
            CFRange(location: 0, length: 1)
        ) as NSFont
        let overflow = max(0, fallbackFont.ascender - primaryFont.ascender)
        return overflow > 0 ? ceil(overflow) + 1 : 0
    }

    public var tracking: CGFloat {
        switch self {
        case .headlineLg: return -0.4
        case .headlineLgMobile: return -0.25
        case .titleLg: return -0.2
        case .titleMd: return -0.1
        case .quoteLg: return 0
        case .quoteMd: return 0
        case .bodyMd: return 0
        case .bodySm: return 0
        case .labelLg: return 0.1
        case .labelMd: return 0.15
        case .labelSm: return 0.2
        case .monoSm: return 0
        }
    }

    public var nsWeight: NSFont.Weight {
        switch self {
        case .headlineLg, .headlineLgMobile, .labelLg, .labelMd, .labelSm:
            return .medium
        case .titleLg, .titleMd:
            return .semibold
        case .quoteLg, .quoteMd, .bodyMd, .bodySm, .monoSm:
            return .regular
        }
    }

    fileprivate func postScriptName(italic: Bool) -> String {
        switch self {
        case .headlineLg, .headlineLgMobile:
            return italic ? "NewsreaderItalic-Medium" : "NewsreaderRoman-Medium"
        case .quoteLg, .quoteMd:
            return italic ? "Newsreader16pt-Italic" : "Newsreader16pt-Regular"
        case .titleLg, .titleMd:
            return italic ? "ProzaLibre-Italic" : "ProzaLibre-SemiBold"
        case .labelLg, .labelMd, .labelSm:
            return italic ? "ProzaLibre-Italic" : "ProzaLibre-Medium"
        case .bodyMd, .bodySm:
            return italic ? "ProzaLibre-Italic" : "ProzaLibre-Regular"
        case .monoSm:
            return "RedHatMono-Regular"
        }
    }
}

public enum SageTypography {
    public static func nsFont(for style: SageTextStyle, italic: Bool = false) -> NSFont {
        SageFontRegistrar.registerFontsIfNeeded()

        let postScriptName = style.postScriptName(italic: italic)
        if let bundled = NSFont(name: postScriptName, size: style.fontSize) {
            return bundled
        }

        return fallbackNSFont(for: style, italic: italic)
    }

    public static func font(for style: SageTextStyle, italic: Bool = false) -> Font {
        Font(nsFont(for: style, italic: italic))
    }

    private static func fallbackNSFont(for style: SageTextStyle, italic: Bool) -> NSFont {
        let base: NSFont
        switch style.family {
        case .newsreader:
            let system = NSFont.systemFont(ofSize: style.fontSize, weight: style.nsWeight)
            if let serifDescriptor = system.fontDescriptor.withDesign(.serif),
               let serifFont = NSFont(descriptor: serifDescriptor, size: style.fontSize) {
                base = serifFont
            } else {
                base = system
            }
        case .prozaLibre:
            base = NSFont.systemFont(ofSize: style.fontSize, weight: style.nsWeight)
        case .redHatMono:
            base = NSFont.monospacedSystemFont(ofSize: style.fontSize, weight: style.nsWeight)
        }

        if italic {
            let italicDescriptor = base.fontDescriptor.withSymbolicTraits(.italic)
            if let italicFont = NSFont(descriptor: italicDescriptor, size: style.fontSize) {
                return italicFont
            }
        }
        return base
    }
}

// MARK: - SwiftUI View Modifier

private struct SageTextModifier: ViewModifier {
    let style: SageTextStyle
    let color: Color?
    let italic: Bool
    let tabularNums: Bool

    func body(content: Content) -> some View {
        let base = content
            .font(SageTypography.font(for: style, italic: italic))
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)

        let numbered = Group {
            if tabularNums {
                base.monospacedDigit()
            } else {
                base
            }
        }

        if let color {
            numbered.foregroundStyle(color)
        } else {
            numbered
        }
    }
}

public extension View {
    func sageText(
        _ style: SageTextStyle,
        color: Color? = nil,
        italic: Bool = false,
        tabularNums: Bool = false
    ) -> some View {
        modifier(
            SageTextModifier(
                style: style,
                color: color,
                italic: italic,
                tabularNums: tabularNums
            )
        )
    }
}
