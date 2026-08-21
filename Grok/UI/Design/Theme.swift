import AppKit
import SwiftUI

/// Semantic design tokens for the app.
///
/// Color is reserved for *state*: iris marks the person's own voice and focus,
/// amber marks reasoning, teal marks a live connection, coral marks failure.
/// Everything else is graphite so long answers stay readable.
enum Theme {
    // MARK: Surfaces

    static let base = dynamic(light: 0xFCFCFD, dark: 0x0E1013)
    static let raised = dynamic(light: 0xFFFFFF, dark: 0x171A1F)
    static let sunken = dynamic(light: 0xF3F4F7, dark: 0x0A0C0F)
    static let hairline = dynamic(light: 0x14161A, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.10)
    static let hairlineStrong = dynamic(light: 0x14161A, dark: 0xFFFFFF, lightAlpha: 0.18, darkAlpha: 0.20)

    // MARK: Ink

    static let ink = dynamic(light: 0x14161A, dark: 0xE7E9ED)
    static let inkSecondary = dynamic(light: 0x14161A, dark: 0xE7E9ED, lightAlpha: 0.62, darkAlpha: 0.60)
    static let inkTertiary = dynamic(light: 0x14161A, dark: 0xE7E9ED, lightAlpha: 0.38, darkAlpha: 0.36)
    static let inkFaint = dynamic(light: 0x14161A, dark: 0xE7E9ED, lightAlpha: 0.20, darkAlpha: 0.18)

    // MARK: State

    /// The person's own voice, selection, and focus.
    static let iris = dynamic(light: 0x5B57E8, dark: 0x8886FA)
    /// Reasoning / thinking.
    static let amber = dynamic(light: 0xB0740E, dark: 0xE8A33D)
    /// Live connection, connected connector, streaming health.
    static let teal = dynamic(light: 0x0E8C74, dark: 0x2FC7A8)
    /// Failure.
    static let coral = dynamic(light: 0xC8382F, dark: 0xFF6B6B)

    static func tint(_ color: Color, _ alpha: Double) -> Color {
        color.opacity(alpha)
    }

    // MARK: Metrics

    /// Reading measure for assistant prose. Long lines hurt comprehension.
    static let readingMeasure: CGFloat = 720
    /// Width of the mono rail that carries turn index and stream state.
    static let gutter: CGFloat = 30
    static let radius: CGFloat = 10
    static let radiusSmall: CGFloat = 6
    static let radiusLarge: CGFloat = 16

    // MARK: Type

    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// UI label sizes, kept on a deliberate scale rather than SwiftUI defaults.
    static let labelLarge = Font.system(size: 13.5, weight: .medium)
    static let label = Font.system(size: 12.5, weight: .regular)
    static let labelSmall = Font.system(size: 11, weight: .medium)
    static let monoSmall = Font.system(size: 10.5, weight: .medium, design: .monospaced)
    static let monoLabel = Font.system(size: 11.5, weight: .regular, design: .monospaced)

    // MARK: Construction

    private static func dynamic(
        light: UInt32,
        dark: UInt32,
        lightAlpha: Double = 1,
        darkAlpha: Double = 1
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(
                    hex: isDark ? dark : light,
                    alpha: isDark ? darkAlpha : lightAlpha
                )
            }
        )
    }
}

extension NSColor {
    fileprivate convenience init(hex: UInt32, alpha: Double) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: CGFloat(alpha)
        )
    }
}

/// The face used for generated prose. Serif at a controlled measure reads
/// better for long answers; people who disagree can switch it in Settings.
enum ReadingFont: String, CaseIterable, Identifiable {
    case serif
    case system

    static let storageKey = "readingFont"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .serif: "Serif"
        case .system: "System"
        }
    }

    func body(_ size: CGFloat = 15.5) -> Font {
        switch self {
        case .serif: Theme.serif(size)
        case .system: .system(size: size - 1)
        }
    }

    static func resolve(_ raw: String) -> ReadingFont {
        ReadingFont(rawValue: raw) ?? .serif
    }
}
