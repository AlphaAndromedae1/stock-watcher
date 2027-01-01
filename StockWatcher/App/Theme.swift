import SwiftUI

/// UI-side color mapping for ratings and signals, from Common/Tone.swift so the app matches the widget. Kept in the
/// app target so the Shared models stay free of SwiftUI. `color` is for text and `mark` for bars and dots.
extension Recommendation {
    var color: Color {
        switch self {
        case .strongBuy: return Tone.up
        case .buy:       return Tone.up
        case .neutral:   return Tone.soft
        case .sell:      return Tone.down
        case .strongSell:return Tone.down
        }
    }

    var systemImage: String {
        switch self {
        case .strongBuy: return "arrow.up.forward.circle.fill"
        case .buy:       return "arrow.up.right.circle.fill"
        case .neutral:   return "equal.circle.fill"
        case .sell:      return "arrow.down.right.circle.fill"
        case .strongSell:return "arrow.down.forward.circle.fill"
        }
    }
}

extension Signal {
    var color: Color {
        switch self {
        case .buy:     return Tone.up
        case .neutral: return Tone.soft
        case .sell:    return Tone.down
        }
    }
}

extension FundamentalAnalyzer.Verdict {
    var color: Color {
        switch self {
        case .good:    return Tone.up
        case .fair:    return Tone.caution
        case .weak:    return Tone.down
        case .unknown: return Tone.soft
        }
    }

    var systemImage: String {
        switch self {
        case .good:    return "checkmark.circle.fill"
        case .fair:    return "minus.circle.fill"
        case .weak:    return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

extension CompositeEvaluator.Band {
    var color: Color {
        switch self {
        case .veryBullish: return Tone.up
        case .bullish:     return Tone.up
        case .mixed:       return Tone.soft
        case .bearish:     return Tone.down
        case .veryBearish: return Tone.down
        }
    }
}

extension Flow {
    var color: Color {
        switch self {
        case .accumulating: return Tone.up
        case .neutral:      return Tone.soft
        case .distributing: return Tone.down
        }
    }
    var systemImage: String {
        switch self {
        case .accumulating: return "arrow.up.circle.fill"
        case .neutral:      return "equal.circle.fill"
        case .distributing: return "arrow.down.circle.fill"
        }
    }
}

extension ChartSignal.Bias {
    var color: Color {
        switch self {
        case .bullish: return Tone.up
        case .bearish: return Tone.down
        case .neutral: return Tone.soft
        }
    }
}

/// UI tests pass this to see the cards as iOS 17 to 25 draws them, in dark mode, because CI only has an iOS 26 simulator.
let forceClassicCards = ProcessInfo.processInfo.arguments.contains("-UITestClassicCards")
/// With the one above, shows them in light mode instead.
let forceLight = ProcessInfo.processInfo.arguments.contains("-UITestLight")

/// The solid card with a thin outline, for iOS 17 to 25.
private struct ClassicCard: View {
    let shape: RoundedRectangle

    var body: some View {
        shape.fill(Color(.secondarySystemGroupedBackground))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

extension View {
    /// Card surface: Liquid Glass on iOS 26 and later. Earlier systems get a solid card with a thin outline.
    @ViewBuilder
    func cardSurface(cornerRadius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *), !forceClassicCards {
            self.glassEffect(in: shape)
        } else {
            // No blur, shadow or gradient: a shadow here is drawn for every text and pill in the card, which stutters on scroll.
            self.background { ClassicCard(shape: shape) }
        }
    }

    /// The same outline for a row of a list, which has no border of its own. Each row draws its part of the box, so the
    /// first and last rows of a section have to say so. On iOS 26 the list keeps the system look.
    @ViewBuilder
    func cardRow(first: Bool = false, last: Bool = false) -> some View {
        if #available(iOS 26.0, *), !forceClassicCards {
            self
        } else {
            // The box runs past the row on the sides that join another row, and the clip cuts those edges off.
            self.listRowBackground(
                ClassicCard(shape: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.top, first ? 0 : -20)
                    .padding(.bottom, last ? 0 : -20)
                    .clipped())
        }
    }
}

extension Recommendation {
    var mark: Color {
        switch self {
        case .strongBuy, .buy:   return Tone.upMark
        case .neutral:           return Tone.soft
        case .sell, .strongSell: return Tone.downMark
        }
    }
}

/// A notice in the caution colour, with its own icon so it doesn't rely on colour.
struct CautionNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            // Without this a list row can cut the text to one line.
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(Tone.caution)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Tone.cautionFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// A long explanation that opens on a tap.
struct MoreInfo<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        DisclosureGroup {
            content.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        } label: {
            Text(title).font(.subheadline).foregroundStyle(Color.appAccent)
                .frame(minHeight: 30)
        }
    }
}

/// A label on the left and its figure on the right.
struct FigureRow: View {
    private let title: String
    private let value: String
    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).foregroundStyle(.soft)
            Spacer(minLength: 0)
            Text(value).fontWeight(.medium).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    /// By name: `.tint(.accentColor)` on the root view came out as the system blue.
    static let appAccent = Color("AccentColor")
}

extension View {
    /// Dark text on the pale accent in dark mode, white on the navy one in light mode.
    func prominentButton() -> some View {
        buttonStyle(.borderedProminent).foregroundStyle(Color(.systemBackground))
    }
}
