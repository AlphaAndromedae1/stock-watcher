import SwiftUI

/// A small price line, green or coral by the day's direction, or grey when it covers longer than the day. Shared by the widget rows and the watchlist.
/// A plain line: a fill and a glow on every row made the list stutter on scroll.
struct MiniSparkline: View {
    let line: PriceLine
    let up: Bool

    var body: some View {
        Canvas { ctx, size in
            let values = line.values
            guard values.count > 1 else { return }
            let lo = values.min() ?? 0
            let range = max((values.max() ?? 1) - lo, 0.0001)
            let dx = size.width / CGFloat(values.count - 1)
            var path = Path()
            for (i, value) in values.enumerated() {
                let point = CGPoint(x: CGFloat(i) * dx, y: 1 + (1 - CGFloat((value - lo) / range)) * (size.height - 2))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            ctx.stroke(path, with: .color(line.coversDay ? Color.markForChange(up) : Tone.soft),
                       style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
