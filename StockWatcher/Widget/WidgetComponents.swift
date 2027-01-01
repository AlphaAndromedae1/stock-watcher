import SwiftUI

/// A badge with the ticker's initials. Real brand logos have no reliable free source for TSX names and ETFs.
struct LogoBadge: View {
    let symbol: String
    var size: CGFloat = 26

    private var initials: String {
        symbol.hasPrefix("Gold") ? "AU" : String(symbol.prefix(2)).uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(Color(.systemBackground))
            .frame(width: size, height: size)
            .background(Tone.blueLine, in: Circle())
    }
}

/// The score and its band, such as "25 Weak". The dot is hollow when the score has no fundamentals in it.
struct ScoreLabel: View {
    let score: Int?
    let band: CompositeEvaluator.Band?
    let isTechnicalOnly: Bool

    var body: some View {
        if let score, let band {
            HStack(spacing: 4) {
                Group {
                    if isTechnicalOnly {
                        Circle().strokeBorder(band.mark, lineWidth: 1.5)
                    } else {
                        Circle().fill(band.mark)
                    }
                }
                .frame(width: 8, height: 8)
                Text("\(score) \(band.label)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isTechnicalOnly ? "Technical rating \(score), \(band.label), no fundamentals"
                                                : "Score \(score), \(band.label)")
        }
    }
}

/// A compact zero-centered MACD histogram (green above zero, coral below).
struct MiniMACD: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let maxMag = max(values.map { abs($0) }.max() ?? 1, 0.0001)
            let barWidth = size.width / CGFloat(values.count)
            let mid = size.height / 2
            for (i, v) in values.enumerated() {
                let h = CGFloat(abs(v) / maxMag) * (size.height / 2)
                let x = CGFloat(i) * barWidth
                let rect: CGRect = v >= 0
                    ? CGRect(x: x, y: mid - h, width: max(barWidth - 1, 1), height: max(h, 0.5))
                    : CGRect(x: x, y: mid, width: max(barWidth - 1, 1), height: max(h, 0.5))
                context.fill(Path(rect), with: .color(Color.markForChange(v >= 0)))
            }
        }
    }
}
