import AppKit
import SwiftUI

// MARK: - Adaptive NSColor Tokens (Sage Archive)

public enum SageNSColors {
    // Accent
    public static let accent = dynamic(name: "accent", light: 0xC27D38, dark: 0xC27D38)

    // Primary (Forest Sage)
    public static let primary = dynamic(name: "primary", light: 0x14422D, dark: 0xA1D1B4)
    public static let onPrimary = dynamic(name: "onPrimary", light: 0xFFFFFF, dark: 0x063824)
    public static let primaryContainer = dynamic(name: "primaryContainer", light: 0x2D5A43, dark: 0x2D5A43)
    public static let onPrimaryContainer = dynamic(name: "onPrimaryContainer", light: 0x9FCFB2, dark: 0x9FCFB2)

    // Secondary (Warm Brass)
    public static let secondary = dynamic(name: "secondary", light: 0x8B500B, dark: 0xFFB876)
    public static let onSecondary = dynamic(name: "onSecondary", light: 0xFFFFFF, dark: 0x4B2800)
    public static let secondaryContainer = dynamic(name: "secondaryContainer", light: 0xFFEEE1, dark: 0x7F4700)
    public static let onSecondaryContainer = dynamic(name: "onSecondaryContainer", light: 0x6B3B00, dark: 0xFFBC7F)

    // Tertiary
    public static let tertiary = dynamic(name: "tertiary", light: 0x5B2D2F, dark: 0xFAB5B6)
    public static let onTertiary = dynamic(name: "onTertiary", light: 0xFFFFFF, dark: 0x4F2325)

    // Error
    public static let error = dynamic(name: "error", light: 0xBA1A1A, dark: 0xFFB4AB)
    public static let onError = dynamic(name: "onError", light: 0xFFFFFF, dark: 0x690005)
    public static let errorContainer = dynamic(name: "errorContainer", light: 0xFFDAD6, dark: 0x93000A)
    public static let onErrorContainer = dynamic(name: "onErrorContainer", light: 0x93000A, dark: 0xFFDAD6)

    // Background
    public static let background = dynamic(name: "background", light: 0xF9FAF6, dark: 0x111412)
    public static let onBackground = dynamic(name: "onBackground", light: 0x1A1C1A, dark: 0xE2E3DF)

    // Surface Hierarchy
    public static let surface = dynamic(name: "surface", light: 0xF9FAF6, dark: 0x111412)
    public static let surfaceDim = dynamic(name: "surfaceDim", light: 0xD9DAD7, dark: 0x111412)
    public static let surfaceBright = dynamic(name: "surfaceBright", light: 0xF9FAF6, dark: 0x373A37)
    public static let surfaceContainerLowest = dynamic(name: "surfaceContainerLowest", light: 0xFFFFFF, dark: 0x0C0F0D)
    public static let surfaceContainerLow = dynamic(name: "surfaceContainerLow", light: 0xF3F4F0, dark: 0x1A1C1A)
    public static let surfaceContainer = dynamic(name: "surfaceContainer", light: 0xEDEEEA, dark: 0x1E201E)
    public static let surfaceContainerHigh = dynamic(name: "surfaceContainerHigh", light: 0xE7E9E5, dark: 0x282B28)
    public static let surfaceContainerHighest = dynamic(name: "surfaceContainerHighest", light: 0xE2E3DF, dark: 0x333533)
    public static let onSurface = dynamic(name: "onSurface", light: 0x1A1C1A, dark: 0xE2E3DF)
    public static let surfaceVariant = dynamic(name: "surfaceVariant", light: 0xDDE5DD, dark: 0x414943)
    public static let onSurfaceVariant = dynamic(name: "onSurfaceVariant", light: 0x414943, dark: 0xC0C9C1)

    // Outline
    public static let outline = dynamic(name: "outline", light: 0x717973, dark: 0x8B938C)
    public static let outlineVariant = dynamic(name: "outlineVariant", light: 0xC0C9C1, dark: 0x414943)

    // Inverse
    public static let inverseSurface = dynamic(name: "inverseSurface", light: 0x2E312F, dark: 0xE2E3DF)
    public static let inverseOnSurface = dynamic(name: "inverseOnSurface", light: 0xF0F1ED, dark: 0x2E312F)
    public static let inversePrimary = dynamic(name: "inversePrimary", light: 0xA1D1B4, dark: 0x3A674F)

    private static func dynamic(name: String, light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: NSColor.Name("SageArchive.\(name)")) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return sRGB(isDark ? dark : light)
        }
    }

    private static func sRGB(_ hex: UInt32) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

// MARK: - Adaptive SwiftUI Color Tokens

public enum SageColors {
    public static let accent = Color(nsColor: SageNSColors.accent)

    public static let primary = Color(nsColor: SageNSColors.primary)
    public static let onPrimary = Color(nsColor: SageNSColors.onPrimary)
    public static let primaryContainer = Color(nsColor: SageNSColors.primaryContainer)
    public static let onPrimaryContainer = Color(nsColor: SageNSColors.onPrimaryContainer)

    public static let secondary = Color(nsColor: SageNSColors.secondary)
    public static let onSecondary = Color(nsColor: SageNSColors.onSecondary)
    public static let secondaryContainer = Color(nsColor: SageNSColors.secondaryContainer)
    public static let onSecondaryContainer = Color(nsColor: SageNSColors.onSecondaryContainer)

    public static let tertiary = Color(nsColor: SageNSColors.tertiary)
    public static let onTertiary = Color(nsColor: SageNSColors.onTertiary)

    public static let error = Color(nsColor: SageNSColors.error)
    public static let onError = Color(nsColor: SageNSColors.onError)
    public static let errorContainer = Color(nsColor: SageNSColors.errorContainer)
    public static let onErrorContainer = Color(nsColor: SageNSColors.onErrorContainer)

    public static let background = Color(nsColor: SageNSColors.background)
    public static let onBackground = Color(nsColor: SageNSColors.onBackground)

    public static let surface = Color(nsColor: SageNSColors.surface)
    public static let surfaceDim = Color(nsColor: SageNSColors.surfaceDim)
    public static let surfaceBright = Color(nsColor: SageNSColors.surfaceBright)
    public static let surfaceContainerLowest = Color(nsColor: SageNSColors.surfaceContainerLowest)
    public static let surfaceContainerLow = Color(nsColor: SageNSColors.surfaceContainerLow)
    public static let surfaceContainer = Color(nsColor: SageNSColors.surfaceContainer)
    public static let surfaceContainerHigh = Color(nsColor: SageNSColors.surfaceContainerHigh)
    public static let surfaceContainerHighest = Color(nsColor: SageNSColors.surfaceContainerHighest)
    public static let onSurface = Color(nsColor: SageNSColors.onSurface)
    public static let surfaceVariant = Color(nsColor: SageNSColors.surfaceVariant)
    public static let onSurfaceVariant = Color(nsColor: SageNSColors.onSurfaceVariant)

    public static let outline = Color(nsColor: SageNSColors.outline)
    public static let outlineVariant = Color(nsColor: SageNSColors.outlineVariant)

    public static let inverseSurface = Color(nsColor: SageNSColors.inverseSurface)
    public static let inverseOnSurface = Color(nsColor: SageNSColors.inverseOnSurface)
    public static let inversePrimary = Color(nsColor: SageNSColors.inversePrimary)
}

// MARK: - Spacing, Radii, Borders & Motion

public enum SageSpacing {
    public static let gutterXS: CGFloat = 4
    public static let gutterSM: CGFloat = 8
    public static let gutterMD: CGFloat = 12
    public static let gutterLG: CGFloat = 16
    public static let gutterXL: CGFloat = 24
    public static let section: CGFloat = 32
    public static let pageMargin: CGFloat = 24
}

public enum SageRadius {
    public static let sm: CGFloat = 4
    public static let defaultRadius: CGFloat = 6
    public static let md: CGFloat = 8
    public static let lg: CGFloat = 12
    public static let full: CGFloat = 9999
}

public enum SageBorder {
    public static let hairline: CGFloat = 1
    public static let selectedCard: CGFloat = 1.5
    public static let dropTarget: CGFloat = 2
}

public enum SageMotion {
    public static let stateChange: Animation = .easeOut(duration: 0.12)
    public static let surfaceEnter: Animation = .timingCurve(0.2, 0, 0, 1, duration: 0.22)
    public static let surfaceExit: Animation = .timingCurve(0.3, 0, 1, 1, duration: 0.15)
}
