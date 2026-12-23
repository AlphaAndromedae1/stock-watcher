import SwiftUI
import Charts

struct PriceChartView: View {
    let candles: [Candle]
    let range: ChartRange

    private var trendUp: Bool {
        guard let first = candles.first?.close, let last = candles.last?.close else { return true }
        return last >= first
    }

    private var yDomain: ClosedRange<Double> {
        let lows = candles.map(\.low)
        let highs = candles.map(\.high)
        guard let lo = lows.min(), let hi = highs.max() else { return 0...1 }
        // A flat series has no range of its own, so pad around its one price. A 0...1 domain would draw it off the chart.
        let span = hi > lo ? hi - lo : max(abs(hi) * 0.02, 0.01)
        let pad = span * 0.06
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        let color = Color.forChange(trendUp)
        Chart {
            ForEach(Array(candles.enumerated()), id: \.offset) { index, candle in
                let x = ChartTime.xPosition(index: index, date: candle.date, range: range)
                AreaMark(
                    x: .value("Date", x),
                    yStart: .value("Low", yDomain.lowerBound),
                    yEnd: .value("Close", candle.close)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(colors: [color.opacity(0.28), color.opacity(0.01)],
                                   startPoint: .top, endPoint: .bottom)
                )

                LineMark(
                    x: .value("Date", x),
                    y: .value("Close", candle.close)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Fmt.number(v, decimals: v > 100 ? 0 : 2))
                            .font(.caption2)
                    }
                }
            }
        }
        .chartXAxis { xAxis }
        .frame(height: 200)
    }

    /// Intraday labels show the bar's own time or day. Daily labels show the date.
    @AxisContentBuilder
    private var xAxis: some AxisContent {
        if ChartTime.isIntraday(range) {
            AxisMarks(values: ChartTime.ticks(candles, range: range)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let x = value.as(Date.self) {
                        Text(ChartTime.label(for: x, candles: candles, range: range))
                            .font(.caption2)
                    }
                }
            }
        } else {
            AxisMarks { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.caption2)
            }
        }
    }
}
