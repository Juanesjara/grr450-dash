import SwiftUI
import UIKit

// Design tokens — see /DESIGN.md for the system, rationale, and usage rules.
// Colours are semantic and adaptive (light/dark via a UIColor dynamic provider);
// text colours pass WCAG AA for small text on their intended surface.
// Never encode meaning by colour alone: pair status tokens with an icon/words
// and use .footnote as the minimum size for status text.

private extension Color {
    /// Adaptive colour from per-mode hex values (0xRRGGBB).
    init(lightHex: UInt32, darkHex: UInt32) {
        func uiColor(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
        let light = uiColor(lightHex)
        let dark = uiColor(darkHex)
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

enum DesignTokens {
    // MARK: - Colour

    enum Colour {
        /// Signal gold — the single brand accent (dash gold band echo).
        static let accent = Color(lightHex: 0x8F5D00, darkHex: 0xFFB224)
        static let success = Color(lightHex: 0x137333, darkHex: 0x81C995)
        /// Burnt orange, deliberately distinct from `accent` gold.
        static let warning = Color(lightHex: 0xB45309, darkHex: 0xFB923C)
        static let error = Color(lightHex: 0xB42318, darkHex: 0xFF8A7A)

        static let background = Color(lightHex: 0xF2F2F7, darkHex: 0x000000)
        static let surface = Color(lightHex: 0xFFFFFF, darkHex: 0x1C1C1E)
        static let surfaceSecondary = Color(lightHex: 0xE5E5EA, darkHex: 0x2C2C2E)
        static let stroke = Color(lightHex: 0xD8D8DE, darkHex: 0x38383A)
        // Prefer semantic .primary/.secondary for text; these are for custom surfaces.
        static let textPrimary = Color(lightHex: 0x1C1C1E, darkHex: 0xF5F5F7)
        static let textSecondary = Color(lightHex: 0x3C3C43, darkHex: 0xA1A1A6)
    }

    /// Dash TFT palette (526x300 projection). Documented for the renderer;
    /// not applied to NavRenderer by the visual-refresh pass. See DESIGN.md §6.
    enum Dash {
        static let background = Color(lightHex: 0x12181B, darkHex: 0x12181B)
        static let route = Color(lightHex: 0x33B3FF, darkHex: 0x33B3FF)
        static let marker = Color(lightHex: 0xFFB224, darkHex: 0xFFB224)
        static let textPrimary = Color(lightHex: 0xFFFFFF, darkHex: 0xFFFFFF)
        static let textSecondary = Color(lightHex: 0xC7CDD1, darkHex: 0xC7CDD1)
    }

    // MARK: - Typography (Dynamic Type styles only; no fixed sizes)

    enum Typography {
        static let screenTitle: Font = .title3.weight(.semibold)
        static let heroNumber: Font = .title2.weight(.bold)
        static let rowTitle: Font = .headline
        static let body: Font = .body
        static let secondary: Font = .subheadline
        /// Minimum size for status/warning text.
        static let status: Font = .footnote.weight(.medium)
        static let helper: Font = .footnote
        static let caption: Font = .caption
    }

    // MARK: - Spacing / radius / targets

    enum Spacing {
        static let tight: CGFloat = 8
        static let rowInset: CGFloat = 12
        static let screen: CGFloat = 16
        static let section: CGFloat = 20
        static let large: CGFloat = 24
        static let xLarge: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 8
        static let card: CGFloat = 12
        static let artwork: CGFloat = 16
    }

    enum TouchTarget {
        static let minimum: CGFloat = 44
        static let comfortable: CGFloat = 52
        /// Glove-operated transport controls.
        static let transport: CGFloat = 56
        static let transportPrimary: CGFloat = 64
    }
}

/// Primary action: accent fill, 52 pt min height, glove-friendly.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.Typography.rowTitle)
            .foregroundStyle(.white)
            .frame(minHeight: DesignTokens.TouchTarget.comfortable)
            .padding(.horizontal, DesignTokens.Spacing.screen)
            .background(DesignTokens.Colour.accent)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
