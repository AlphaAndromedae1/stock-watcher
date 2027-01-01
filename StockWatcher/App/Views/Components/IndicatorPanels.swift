import SwiftUI
import Charts

/// Candlestick chart drawn with paired RuleMarks (thin wick + thick body).
struct CandleChartView: View {
    let candles: [Candle]
    let range: ChartRange

    /// Cap bars so candles stay readable on phone widths.
    private var shown: [Candle] { Array(candles.suffix(90)) }

    private var yDomain: ClosedRange<Double> {
        let lows = shown.map(\.low), highs = shown.map(\.high)
        guard let lo = lows.min(), let hi = highs.max() else { return 0...1 }
        // A flat series has no range of its own, so pad around its one price. A 0...1 domain would draw it off the chart.
        let span = hi > lo ? hi - lo : max(abs(hi) * 0.02, 0.01)
        let pad = span * 0.06
        return (lo - pad)...(hi + pad)
    }

    private var bodyWidth: Double {
        let n = max(shown.count, 1)
        return max(1.5, min(6, 320.0 / Double(n)))
    }

    private func color(_ c: Candle) -> Color { Color.markForChange(c.close >= c.open) }

    var body: some View {
        Chart {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, c in
                let x = ChartTime.xPosition(index: index, date: c.date, range: range)
                RuleMark(x: .value("Date", x),
                         yStart: .value("Low", c.low),
                         yEnd: .value("High", c.high))
                    .foregroundStyle(color(c))
                    .lineStyle(StrokeStyle(lineWidth: 1))

                RuleMark(x: .value("Date", x),
                         yStart: .value("Open", c.open),
                         yEnd: .value("Close", c.close))
                    .foregroundStyle(color(c))
                    .lineStyle(StrokeStyle(lineWidth: bodyWidth, lineCap: .round))
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Fmt.number(v, decimals: v > 100 ? 0 : 2)).font(.caption2)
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
            AxisMarks(values: ChartTime.ticks(shown, range: range)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let x = value.as(Date.self) {
                        Text(ChartTime.label(for: x, candles: shown, range: range))
                    }
                }
            }
        } else {
            AxisMarks { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
    }
}

/// RSI(14) subpanel with 30/70 guide lines.
struct RSIChartView: View {
    let candles: [Candle]
    /// Daily bars for about a year, used when `useHistory` is set, so the RSI has enough bars to settle.
    let history: [Candle]
    let useHistory: Bool

    private var points: [(date: Date, value: Double)] {
        // On a daily-history range, one point per trading day, so an intraday chart draws one value per day.
        let useDaily = useHistory && !history.isEmpty
        let shown = useDaily ? ScreenIndicator.lastBarPerDay(candles) : candles
        let rsi = ScreenIndicator.values(shown: shown, history: history, useHistory: useDaily) { Indicators.rsi($0, 14) }
        return zip(shown, rsi).compactMap { c, r in r.isFinite ? (c.date, r) : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("RSI (14)").font(.caption2).foregroundStyle(.soft)
            Chart {
                ForEach(points, id: \.date) { p in
                    LineMark(x: .value("Date", p.date), y: .value("RSI", p.value))
                        .foregroundStyle(Tone.blueLine)
                }
                RuleMark(y: .value("Overbought", 70))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4]))
                RuleMark(y: .value("Oversold", 30))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4]))
            }
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [30, 70]) {
                    AxisValueLabel()
                }
            }
            .chartXAxis(.hidden)
            .frame(height: 70)
        }
    }
}

/// Volume subpanel: plain bars, with a relative-volume label.
struct VolumeChartView: View {
    let candles: [Candle]
    let range: ChartRange
    /// Daily bars for about a year. Intraday ranges take their relative volume from the last full day in this history.
    let history: [Candle]

    private var relVol: Double? {
        ChartTime.relativeVolume(range: range, bars: candles, history: history)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Volume").font(.caption2).foregroundStyle(.soft)
                Spacer()
                if let r = relVol {
                    let suffix = ChartTime.isIntraday(range) ? " (last full day)" : ""
                    Text(String(format: "%.1f× avg", r) + suffix)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(r >= 1.5 ? Color.forChange(true) : Tone.soft)
                }
            }
            Chart {
                ForEach(Array(candles.enumerated()), id: \.offset) { index, c in
                    BarMark(x: .value("Date", ChartTime.xPosition(index: index, date: c.date, range: range)),
                            y: .value("Volume", c.volume))
                        .foregroundStyle(Tone.blueNarrow)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 44)
        }
    }
}

/// MACD(12,26,9) subpanel: histogram + MACD and signal lines.
struct MACDChartView: View {
    let candles: [Candle]
    /// Daily bars for about a year, used when `useHistory` is set, so the averages have enough bars to settle.
    let history: [Candle]
    let useHistory: Bool

    /// The histogram, MACD and signal values for the bars on screen, each paired with its date.
    private func lines() -> (hist: [(Date, Double)], macd: [(Date, Double)], signal: [(Date, Double)]) {
        // On a daily-history range, one point per trading day, so an intraday chart draws one value per day.
        let useDaily = useHistory && !history.isEmpty
        let shown = useDaily ? ScreenIndicator.lastBarPerDay(candles) : candles
        func pairs(_ values: [Double]) -> [(Date, Double)] {
            zip(shown, values).compactMap { c, v in v.isFinite ? (c.date, v) : nil }
        }
        let macd = ScreenIndicator.values(shown: shown, history: history, useHistory: useDaily) { Indicators.macd($0).macd }
        let signal = ScreenIndicator.values(shown: shown, history: history, useHistory: useDaily) { Indicators.macd($0).signal }
        let hist = ScreenIndicator.values(shown: shown, history: history, useHistory: useDaily) { Indicators.macd($0).histogram }
        return (pairs(hist), pairs(macd), pairs(signal))
    }

    var body: some View {
        let (hist, macd, signal) = lines()

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                Text("MACD (12,26,9)")
                Spacer()
                key("MACD", Tone.blueLine)
                key("Signal", Tone.orangeLine)
            }
            .font(.caption2).foregroundStyle(.soft)
            Chart {
                ForEach(hist, id: \.0) { p in
                    BarMark(x: .value("Date", p.0), y: .value("Hist", p.1))
                        .foregroundStyle(Color.markForChange(p.1 >= 0).opacity(0.5))
                }
                ForEach(macd, id: \.0) { p in
                    LineMark(x: .value("Date", p.0), y: .value("MACD", p.1), series: .value("Line", "MACD"))
                        .foregroundStyle(Tone.blueLine)
                }
                ForEach(signal, id: \.0) { p in
                    LineMark(x: .value("Date", p.0), y: .value("Signal", p.1), series: .value("Line", "Signal"))
                        .foregroundStyle(Tone.orangeLine)
                }
            }
            .chartXAxis(.hidden)
            .frame(height: 80)
        }
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: 12, height: 2)
            Text(name)
        }
    }
}
