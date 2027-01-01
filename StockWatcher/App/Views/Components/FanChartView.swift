import SwiftUI
import Charts

/// Percentile "fan" of simulated price paths: the 5–95% band and the 25–75% band, the no-trend median,
/// a dashed line for the past year's trend, and optional target/stop lines.
/// The bands match the ranges quoted on the card.
struct FanChartView: View {
    let result: MonteCarloResult
    var target: Double?
    var stop: Double?

    /// The y-axis range: the simulated bands, the trend line, today's price, and any target or stop, with a little room.
    private var yRange: ClosedRange<Double> {
        var values = result.bands.flatMap { [$0[0], $0[4]] }
        values += result.trendMedian
        values.append(result.startPrice)
        if let target { values.append(target) }
        if let stop { values.append(stop) }
        let low = values.min() ?? result.startPrice
        let high = values.max() ?? result.startPrice
        let pad = max((high - low) * 0.05, 0.01)
        return (low - pad)...(high + pad)
    }

    /// A key for the chart: the two bands, and the solid and dashed lines.
    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading, spacing: 4) {
            key("Likely 50%") { RoundedRectangle(cornerRadius: 2).fill(Tone.blueNarrow).frame(width: 12, height: 9) }
            key("Range 90%") { RoundedRectangle(cornerRadius: 2).fill(Tone.blueWide).frame(width: 12, height: 9) }
            key("No trend") { Capsule().fill(Tone.blueLine).frame(width: 14, height: 2) }
            key("Past-year trend") {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.primary).frame(width: 3, height: 1.5) }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func key(_ name: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 5) {
            mark()
            Text(name).font(.caption).foregroundStyle(.soft).lineLimit(1)
        }
    }

    /// The five percentiles at the end of the horizon, which label the y-axis.
    private var percentiles: [Double] { [result.p5, result.p25, result.p50, result.p75, result.p95] }

    /// The x-axis ticks: today, the middle of the horizon, and its end.
    private var xTicks: [Int] {
        let end = result.horizonDays
        return end > 1 ? [0, end / 2, end] : [0]
    }

    private var horizonName: String {
        switch result.horizonDays {
        case 21: return "1 month"
        case 63: return "3 months"
        case 252: return "1 year"
        default: return "\(result.horizonDays) days"
        }
    }

    /// A short name for the horizon, so the label at the end of the x-axis fits on the screen.
    private var shortHorizon: String {
        switch result.horizonDays {
        case 21: return "1 mo"
        case 63: return "3 mo"
        case 252: return "1 yr"
        default: return "\(result.horizonDays) d"
        }
    }

    private func xLabel(_ day: Int) -> String {
        if day == 0 { return "Today" }
        if day == result.horizonDays { return shortHorizon }
        return "day \(day)"
    }

    /// What VoiceOver reads for the chart: the median, the trend, the likely range and the 90% range.
    private var summary: String {
        let trend = result.trendMedian.last ?? result.p50
        return "Simulated outcomes over \(horizonName). Median with no trend \(Fmt.price(result.p50)). Past-year trend median \(Fmt.price(trend)). Likely range \(Fmt.price(result.p25)) to \(Fmt.price(result.p75)). Range of 90 percent \(Fmt.price(result.p5)) to \(Fmt.price(result.p95))."
    }

    private var steps: [(offset: Int, band: [Double])] {
        result.bands.enumerated().map { (offset: $0.offset, band: $0.element) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
        Chart {
            ForEach(steps, id: \.offset) { item in
                AreaMark(
                    x: .value("Day", item.offset),
                    yStart: .value("5th percentile", item.band[0]),
                    yEnd: .value("95th percentile", item.band[4]), series: .value("Band", "5th to 95th percentile")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Tone.blueWide)
            }
            ForEach(steps, id: \.offset) { item in
                AreaMark(
                    x: .value("Day", item.offset),
                    yStart: .value("25th percentile", item.band[1]),
                    yEnd: .value("75th percentile", item.band[3]), series: .value("Band", "25th to 75th percentile")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Tone.blueNarrow)
            }
            ForEach(steps, id: \.offset) { item in
                LineMark(
                    x: .value("Day", item.offset),
                    y: .value("Median, no trend", item.band[2]), series: .value("Line", "No trend")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Tone.blueLine)
            }
            ForEach(Array(result.trendMedian.enumerated()), id: \.offset) { item in
                LineMark(
                    x: .value("Day", item.offset),
                    y: .value("Median, past-year trend", item.element), series: .value("Line", "Past-year trend")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.primary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .annotation(position: .topLeading, alignment: .leading) {
                        Text("Target").font(.caption2).foregroundStyle(Tone.up)
                    }
                    .foregroundStyle(Tone.upMark)
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
            if let stop {
                RuleMark(y: .value("Stop", stop))
                    .annotation(position: .topLeading, alignment: .leading) {
                        Text("Stop").font(.caption2).foregroundStyle(Tone.down)
                    }
                    .foregroundStyle(Tone.downMark)
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                AxisGridLine()
                // The end label sits inside the plot; centred on its tick, it met the price labels and was dropped.
                AxisValueLabel(anchor: value.as(Int.self) == result.horizonDays ? .topTrailing : nil,
                               collisionResolution: .disabled) {
                    if let day = value.as(Int.self) {
                        Text(xLabel(day)).font(.caption2)
                    }
                }
            }
        }
        // Set from the simulated values. The automatic axis still started at zero for the area marks.
        .chartYScale(domain: yRange)
        .chartYAxis {
            if target == nil && stop == nil {
                AxisMarks(position: .trailing, values: percentiles) { value in
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(Fmt.price(v)).font(.caption.monospacedDigit()).foregroundStyle(Color.primary)
                        }
                    }
                }
            } else {
                // A target or stop can sit close to a percentile, so the axis keeps its own even steps.
                AxisMarks(position: .trailing) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(Fmt.number(v, decimals: v > 100 ? 0 : 1)).font(.caption2)
                        }
                    }
                }
            }
        }
        .frame(height: 150)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
            legend
        }
    }
}
