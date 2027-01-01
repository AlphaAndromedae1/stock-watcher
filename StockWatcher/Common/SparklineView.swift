import SwiftUI

/// A small daily price line, green or coral by the day's direction. Shared by the widget rows and the watchlist.
/// A plain line: a fill and a glow on every row made the list stutter on scroll.
struct MiniSparkline: View {
    let values: [Double]
    let up: Bool

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let lo = values.min() ?? 0
            let range = max((values.max() ?? 1) - lo, 0.0001)
            let dx = size.width / CGFloat(values.count - 1)
            var line = Path()
            for (i, value) in values.enumerated() {
                let point = CGPoint(x: CGFloat(i) * dx, y: 1 + (1 - CGFloat((value - lo) / range)) * (size.height - 2))
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            ctx.stroke(line, with: .color(Color.markForChange(up)),
                       style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
