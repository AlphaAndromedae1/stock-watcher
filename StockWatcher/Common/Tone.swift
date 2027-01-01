import SwiftUI
import UIKit

/// The colours the app and widgets draw with, each with a light and a dark value. Text colours read at 4.5:1 or better
/// on a card. Mark colours are brighter, and are only for lines, bars and dots.
enum Tone {
    // Text
    static let up = pair(0x00755B, 0x3CC9A3)
    static let down = pair(0xC0322B, 0xFF8A7D)
    static let caution = pair(0x8A5300, 0xF2B65A)
    static let soft = pair(0x5F5F66, 0xA1A1A8)

    // Marks
    static let upMark = pair(0x009473, 0x2DB892)
    static let downMark = pair(0xE4574B, 0xFF6F61)
    static let cautionMark = pair(0xE0A21B, 0xF2B65A)
    static let track = pair(0xE0E0E6, 0x38383C)
    static let cautionFill = pair(0xFDF3E0, 0x33291A)

    // One blue, light to strong, and an orange for a second line.
    static let blueWide = pair(0xCCE3FD, 0x15355A)
    static let blueNarrow = pair(0x84B9F3, 0x1757AC)
    static let blueLine = pair(0x1757AC, 0x84B9F3)
    static let orangeLine = pair(0xF47230, 0xE76624)

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }
}

extension ShapeStyle where Self == Color {
    /// Secondary text. The system's `.secondary` is too pale for small text on a white card.
    static var soft: Color { Tone.soft }
}

extension Color {
    /// Text that gives a change or a direction.
    static func forChange(_ up: Bool) -> Color { up ? Tone.up : Tone.down }
    /// Lines, bars and dots that show one.
    static func markForChange(_ up: Bool) -> Color { up ? Tone.upMark : Tone.downMark }
}

/// A triangle and a signed figure, so the direction never depends on colour alone.
struct ChangeText: View {
    let text: String
    let up: Bool

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .imageScale(.small).scaleEffect(0.75)
                .accessibilityHidden(true)
            Text(text).monospacedDigit()
        }
        .foregroundStyle(Color.forChange(up))
        .lineLimit(1)
    }
}

extension MarketMood.Band {
    var mark: Color {
        switch self {
        case .calm, .normal:   return Tone.upMark
        case .guarded:         return Tone.cautionMark
        case .fearful, .panic: return Tone.downMark
        }
    }
}

extension CompositeEvaluator.Band {
    var mark: Color {
        switch self {
        case .veryBullish, .bullish: return Tone.upMark
        case .mixed:                 return Tone.soft
        case .bearish, .veryBearish: return Tone.downMark
        }
    }
}
