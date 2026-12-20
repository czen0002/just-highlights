import AppKit
import SwiftUI
import Testing
@testable import JustHighlightsUI

@Suite("Sage Archive Theme & Typography", .serialized)
@MainActor
struct SageArchiveThemeTests {
    @Test("Bundled OFL font resources exist, register idempotently, and resolve non-fallback fonts")
    func bundledFontResourcesExistAndRegister() throws {
        let urls = SageFontRegistrar.bundledFontURLs
        let filenames = Set(urls.map(\.lastPathComponent))

        let expectedFiles: Set<String> = [
            "Newsreader-Variable.ttf",
            "Newsreader-Italic-Variable.ttf",
            "ProzaLibre-Regular.ttf",
            "ProzaLibre-Medium.ttf",
            "ProzaLibre-SemiBold.ttf",
            "ProzaLibre-Italic.ttf",
            "RedHatMono-Variable.ttf"
        ]
        #expect(expectedFiles.isSubset(of: filenames))

        // Idempotent registration
        SageFontRegistrar.registerFontsIfNeeded()
        SageFontRegistrar.registerFontsIfNeeded()

        // Newsreader styles
        let headline = SageTypography.nsFont(for: .headlineLg)
        #expect(headline.familyName == "Newsreader")
        #expect(headline.fontName == "NewsreaderRoman-Medium")
        #expect(headline.pointSize == 28)

        let headlineItalic = SageTypography.nsFont(for: .headlineLg, italic: true)
        #expect(headlineItalic.familyName == "Newsreader")
        #expect(headlineItalic.fontName == "NewsreaderItalic-Medium")
        #expect(headlineItalic.pointSize == 28)

        let headlineMobile = SageTypography.nsFont(for: .headlineLgMobile)
        #expect(headlineMobile.familyName == "Newsreader")
        #expect(headlineMobile.fontName == "NewsreaderRoman-Medium")
        #expect(headlineMobile.pointSize == 22)

        let quoteLg = SageTypography.nsFont(for: .quoteLg)
        #expect(quoteLg.familyName == "Newsreader")
        #expect(quoteLg.fontName == "Newsreader16pt-Regular")
        #expect(quoteLg.pointSize == 19)

        let quoteLgItalic = SageTypography.nsFont(for: .quoteLg, italic: true)
        #expect(quoteLgItalic.familyName == "Newsreader")
        #expect(quoteLgItalic.fontName == "Newsreader16pt-Italic")
        #expect(quoteLgItalic.pointSize == 19)

        let quoteMd = SageTypography.nsFont(for: .quoteMd)
        #expect(quoteMd.familyName == "Newsreader")
        #expect(quoteMd.fontName == "Newsreader16pt-Regular")
        #expect(quoteMd.pointSize == 15)

        // Proza Libre styles
        let titleLg = SageTypography.nsFont(for: .titleLg)
        #expect(titleLg.familyName == "Proza Libre")
        #expect(titleLg.fontName == "ProzaLibre-SemiBold")
        #expect(titleLg.pointSize == 18)

        let titleMd = SageTypography.nsFont(for: .titleMd)
        #expect(titleMd.familyName == "Proza Libre")
        #expect(titleMd.fontName == "ProzaLibre-SemiBold")
        #expect(titleMd.pointSize == 15)

        let bodyMd = SageTypography.nsFont(for: .bodyMd)
        #expect(bodyMd.familyName == "Proza Libre")
        #expect(bodyMd.fontName == "ProzaLibre-Regular")
        #expect(bodyMd.pointSize == 14)

        let bodyMdItalic = SageTypography.nsFont(for: .bodyMd, italic: true)
        #expect(bodyMdItalic.familyName == "Proza Libre")
        #expect(bodyMdItalic.fontName == "ProzaLibre-Italic")
        #expect(bodyMdItalic.pointSize == 14)

        let bodySm = SageTypography.nsFont(for: .bodySm)
        #expect(bodySm.familyName == "Proza Libre")
        #expect(bodySm.fontName == "ProzaLibre-Regular")
        #expect(bodySm.pointSize == 13)

        let labelLg = SageTypography.nsFont(for: .labelLg)
        #expect(labelLg.familyName == "Proza Libre")
        #expect(labelLg.fontName == "ProzaLibre-Medium")
        #expect(labelLg.pointSize == 13)

        let labelMd = SageTypography.nsFont(for: .labelMd)
        #expect(labelMd.familyName == "Proza Libre")
        #expect(labelMd.fontName == "ProzaLibre-Medium")
        #expect(labelMd.pointSize == 12)

        let labelSm = SageTypography.nsFont(for: .labelSm)
        #expect(labelSm.familyName == "Proza Libre")
        #expect(labelSm.fontName == "ProzaLibre-Medium")
        #expect(labelSm.pointSize == 12)

        // Red Hat Mono style
        let monoSm = SageTypography.nsFont(for: .monoSm)
        #expect(monoSm.familyName == "Red Hat Mono")
        #expect(monoSm.fontName == "RedHatMono-Regular")
        #expect(monoSm.pointSize == 12)
    }

    @Test("Adaptive semantic colors resolve exact Light and Dark sRGB values from design spec")
    func adaptiveColorsResolveDistinctLightAndDarkRGB() throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))

        let expectations: [(name: String, color: NSColor, lightHex: String, darkHex: String)] = [
            ("accent", SageNSColors.accent, "#C27D38", "#C27D38"),
            ("primary", SageNSColors.primary, "#1F6B48", "#A1D1B4"),
            ("onPrimary", SageNSColors.onPrimary, "#FFFFFF", "#063824"),
            ("primaryContainer", SageNSColors.primaryContainer, "#2D5A43", "#2D5A43"),
            ("onPrimaryContainer", SageNSColors.onPrimaryContainer, "#9FCFB2", "#9FCFB2"),
            ("secondary", SageNSColors.secondary, "#8B500B", "#FFB876"),
            ("onSecondary", SageNSColors.onSecondary, "#FFFFFF", "#4B2800"),
            ("secondaryContainer", SageNSColors.secondaryContainer, "#FFEEE1", "#7F4700"),
            ("onSecondaryContainer", SageNSColors.onSecondaryContainer, "#6B3B00", "#FFBC7F"),
            ("tertiary", SageNSColors.tertiary, "#5B2D2F", "#FAB5B6"),
            ("onTertiary", SageNSColors.onTertiary, "#FFFFFF", "#4F2325"),
            ("error", SageNSColors.error, "#BA1A1A", "#FFB4AB"),
            ("onError", SageNSColors.onError, "#FFFFFF", "#690005"),
            ("errorContainer", SageNSColors.errorContainer, "#FFDAD6", "#93000A"),
            ("onErrorContainer", SageNSColors.onErrorContainer, "#93000A", "#FFDAD6"),
            ("background", SageNSColors.background, "#F9FAF6", "#111412"),
            ("onBackground", SageNSColors.onBackground, "#1A1C1A", "#E2E3DF"),
            ("surface", SageNSColors.surface, "#F9FAF6", "#111412"),
            ("surfaceDim", SageNSColors.surfaceDim, "#D9DAD7", "#111412"),
            ("surfaceBright", SageNSColors.surfaceBright, "#F9FAF6", "#373A37"),
            ("surfaceContainerLowest", SageNSColors.surfaceContainerLowest, "#FFFFFF", "#0C0F0D"),
            ("surfaceContainerLow", SageNSColors.surfaceContainerLow, "#F3F4F0", "#1A1C1A"),
            ("surfaceContainer", SageNSColors.surfaceContainer, "#EDEEEA", "#1E201E"),
            ("surfaceContainerHigh", SageNSColors.surfaceContainerHigh, "#E7E9E5", "#282B28"),
            ("surfaceContainerHighest", SageNSColors.surfaceContainerHighest, "#E2E3DF", "#333533"),
            ("onSurface", SageNSColors.onSurface, "#1A1C1A", "#E2E3DF"),
            ("surfaceVariant", SageNSColors.surfaceVariant, "#DDE5DD", "#414943"),
            ("onSurfaceVariant", SageNSColors.onSurfaceVariant, "#414943", "#C0C9C1"),
            ("outline", SageNSColors.outline, "#717973", "#8B938C"),
            ("outlineVariant", SageNSColors.outlineVariant, "#C0C9C1", "#414943"),
            ("inverseSurface", SageNSColors.inverseSurface, "#2E312F", "#E2E3DF"),
            ("inverseOnSurface", SageNSColors.inverseOnSurface, "#F0F1ED", "#2E312F"),
            ("inversePrimary", SageNSColors.inversePrimary, "#A1D1B4", "#3A674F")
        ]

        for entry in expectations {
            let resolvedLight = try hexString(for: entry.color, appearance: light)
            let resolvedDark = try hexString(for: entry.color, appearance: dark)
            #expect(resolvedLight == entry.lightHex, "Light mismatch for \(entry.name): got \(resolvedLight)")
            #expect(resolvedDark == entry.darkHex, "Dark mismatch for \(entry.name): got \(resolvedDark)")
        }
    }

    @Test("Spacing, radius, border, and typography metric constants match confirmed design spec")
    func spacingRadiusAndBorderConstantsMatchConfirmedSpec() {
        #expect(SageSpacing.gutterXS == 4)
        #expect(SageSpacing.gutterSM == 8)
        #expect(SageSpacing.gutterMD == 12)
        #expect(SageSpacing.gutterLG == 16)
        #expect(SageSpacing.gutterXL == 24)
        #expect(SageSpacing.section == 32)
        #expect(SageSpacing.pageMargin == 24)

        #expect(SageRadius.sm == 4)
        #expect(SageRadius.defaultRadius == 6)
        #expect(SageRadius.md == 8)
        #expect(SageRadius.lg == 12)
        #expect(SageRadius.full == 9999)

        #expect(SageBorder.hairline == 1)
        #expect(SageBorder.selectedCard == 1.5)
        #expect(SageBorder.dropTarget == 2)

        #expect(SageTextStyle.headlineLg.fontSize == 28)
        #expect(SageTextStyle.headlineLg.lineHeight == 34)
        #expect(SageTextStyle.headlineLg.tracking == -0.4)
        #expect(SageTextStyle.quoteLg.fontSize == 19)
        #expect(SageTextStyle.quoteLg.lineHeight == 30)
        #expect(SageTextStyle.quoteMd.fontSize == 15)
        #expect(SageTextStyle.quoteMd.lineHeight == 24)
        #expect(SageTextStyle.bodyMd.fontSize == 14)
        #expect(SageTextStyle.bodyMd.lineHeight == 21)
        #expect(SageTextStyle.labelSm.fontSize == 12)
        #expect(SageTextStyle.labelSm.lineHeight == 15)
        #expect(SageTextStyle.labelSm.tracking == 0.2)
        #expect(SageTextStyle.monoSm.fontSize == 12)
        #expect(SageTextStyle.monoSm.lineHeight == 16)
    }

    @Test("SageTextStyle derives lineSpacing from actual NSFont naturalLineHeight to match Stitch lineHeight tokens")
    func textStyleLineSpacingDerivesFromNSFontNaturalLineHeight() {
        for style in SageTextStyle.allCases {
            let font = SageTypography.nsFont(for: style)
            let expectedNaturalLineHeight = ceil(font.ascender - font.descender + font.leading)
            let expectedLineSpacing = max(0, style.lineHeight - expectedNaturalLineHeight)

            #expect(
                style.naturalLineHeight == expectedNaturalLineHeight,
                "Expected \(style) naturalLineHeight=\(expectedNaturalLineHeight), got \(style.naturalLineHeight)"
            )
            #expect(
                style.lineSpacing == expectedLineSpacing,
                "Expected \(style) lineSpacing=\(expectedLineSpacing) (lineHeight=\(style.lineHeight), natural=\(expectedNaturalLineHeight)), got \(style.lineSpacing)"
            )
            #expect(
                style.naturalLineHeight + style.lineSpacing == max(expectedNaturalLineHeight, style.lineHeight),
                "Rendered total line height for \(style) should hit target lineHeight token"
            )
        }

        // Proza Libre & Red Hat Mono styles avoid over-spacing beyond their natural line height
        for style in [
            SageTextStyle.titleLg,
            .titleMd,
            .bodyMd,
            .bodySm,
            .labelLg,
            .labelMd,
            .labelSm,
            .monoSm
        ] {
            #expect(style.lineSpacing < style.lineHeight - style.fontSize)
        }

        // Newsreader quote styles reach their exact Stitch lineHeight tokens (30pt and 24pt)
        #expect(SageTextStyle.quoteLg.naturalLineHeight + SageTextStyle.quoteLg.lineSpacing == 30)
        #expect(SageTextStyle.quoteMd.naturalLineHeight + SageTextStyle.quoteMd.lineSpacing == 24)
    }

    @Test("SageFlowLayout measures single-row, multi-row wrap, empty, and oversized items accurately")
    func flowLayoutMeasuresWrappingAndEdgeCases() {
        _ = NSApplication.shared

        func measureFlow<Content: View>(
            width: CGFloat,
            horizontalSpacing: CGFloat = 6,
            verticalSpacing: CGFloat = 8,
            @ViewBuilder content: () -> Content
        ) -> CGSize {
            let view = SageFlowLayout(
                horizontalSpacing: horizontalSpacing,
                verticalSpacing: verticalSpacing
            ) {
                content()
            }
            .frame(width: width, alignment: .topLeading)
            let hosting = NSHostingView(rootView: view)
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize
        }

        // 1. Wide container: 3 items of 50x20 fit on a single row (50+6+50+6+50 = 162 <= 200)
        let wide = measureFlow(width: 200) {
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
        }
        #expect(abs(wide.height - 20) < 0.5)

        // 2. Narrow container: 2 items on row 1 (106 <= 110), 1 item wraps to row 2 -> 20 + 8 + 20 = 48
        let twoRows = measureFlow(width: 110) {
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
        }
        #expect(abs(twoRows.height - 48) < 0.5)

        // 3. Very narrow container: each item on its own row -> 20 + 8 + 20 + 8 + 20 = 76
        let threeRows = measureFlow(width: 60) {
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
            Color.clear.frame(width: 50, height: 20)
        }
        #expect(abs(threeRows.height - 76) < 0.5)

        // 4. Empty subviews resolve to zero height
        let empty = NSHostingView(
            rootView: SageFlowLayout(horizontalSpacing: 6, verticalSpacing: 8) {
                EmptyView()
            }
        )
        empty.layoutSubtreeIfNeeded()
        #expect(empty.fittingSize == .zero)

        // 5. Single item wider than container width clamps cleanly without overflowing or crashing
        let oversized = measureFlow(width: 100) {
            Color.clear.frame(width: 240, height: 24)
        }
        #expect(oversized.width <= 100.5)
        #expect(abs(oversized.height - 24) < 0.5)
    }

    @Test("SageArchiveComponents render cleanly across ON/OFF and interactive states")
    func componentsRenderCleanly() {
        _ = NSApplication.shared

        var text = "query"
        var isOn = true
        var isOff = false
        let bindingText = Binding(get: { text }, set: { text = $0 })
        let bindingOn = Binding(get: { isOn }, set: { isOn = $0 })
        let bindingOff = Binding(get: { isOff }, set: { isOff = $0 })

        let showcase = VStack(alignment: .leading, spacing: SageSpacing.gutterSM) {
            SageSectionHeader("Captured Passage", systemImage: "quote.opening")
            HStack(spacing: SageSpacing.gutterSM) {
                Button("Primary") {}
                    .buttonStyle(SagePrimaryButtonStyle())
                Button("Secondary") {}
                    .buttonStyle(SageSecondaryButtonStyle(isActive: true))
                Button("Delete") {}
                    .buttonStyle(SageDestructiveButtonStyle(compact: true))
                Button {} label: {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(SageIconButtonStyle(isCircular: true))
            }
            SageFilterChip(title: "All", count: 12, systemImage: "tray.full", showChevron: true, isSelected: true) {}
            SageFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                SageTagChip(name: "architecture", count: 4, isSelected: false, onRemove: {}, onTap: {})
                SageTagChip(name: "#research", isSelected: true)
                SageSuggestionChip(name: "design-systems") {}
                SageShortcutBadge("⌘⌥S")
            }
            .frame(width: 180)
            SageSearchField(placeholder: "Search…", text: bindingText, shortcutHint: "⌘F")
            Toggle("Smart PDF", isOn: bindingOn)
                .toggleStyle(SageToggleStyle())
            Toggle("Dock Icon", isOn: bindingOff)
                .toggleStyle(SageToggleStyle())
        }
        .padding(SageSpacing.gutterMD)
        .background(SageColors.surface)

        let hostingView = NSHostingView(rootView: showcase)
        let fittingSize = hostingView.fittingSize
        #expect(fittingSize.width > 0)
        #expect(fittingSize.height > 120)
    }

    private func hexString(for color: NSColor, appearance: NSAppearance) throws -> String {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        let srgb = try #require(resolved)
        let r = Int((srgb.redComponent * 255.0).rounded())
        let g = Int((srgb.greenComponent * 255.0).rounded())
        let b = Int((srgb.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
