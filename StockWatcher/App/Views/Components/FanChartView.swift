import SwiftUI
import Charts

/// Percentile "fan" of simulated price paths: the 5–95% band and the 25–75% band, the no-trend median,
/// a dashed line for the past year's trend, today's price, and optional target/stop lines.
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

    private var steps: [(offset: Int, band: [Double])] {
        result.bands.enumerated().map { (offset: $0.offset, band: $0.element) }
    }

    var body: some View {
        Chart {
            ForEach(steps, id: \.offset) { item in
                AreaMark(
                    x: .value("Day", item.offset),
                    yStart: .value("5th percentile", item.band[0]),
                    yEnd: .value("95th percentile", item.band[4]), series: .value("Band", "5th to 95th percentile")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.accentColor.opacity(0.19))
            }
            ForEach(steps, id: \.offset) { item in
                AreaMark(
                    x: .value("Day", item.offset),
                    yStart: .value("25th percentile", item.band[1]),
                    yEnd: .value("75th percentile", item.band[3]), series: .value("Band", "25th to 75th percentile")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.accentColor.opacity(0.36))
            }
            ForEach(steps, id: \.offset) { item in
                LineMark(
                    x: .value("Day", item.offset),
                    y: .value("Median, no trend", item.band[2]), series: .value("Line", "No trend")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.accentColor)
            }
            ForEach(Array(result.trendMedian.enumerated()), id: \.offset) { item in
                LineMark(
                    x: .value("Day", item.offset),
                    y: .value("Median, past-year trend", item.element), series: .value("Line", "Past-year trend")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            RuleMark(y: .value("Now", result.startPrice))
                .foregroundStyle(.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4]))
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Pantone.emerald.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
            if let stop {
                RuleMark(y: .value("Stop", stop))
                    .foregroundStyle(Pantone.livingCoral.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
        }
        .chartXAxis(.hidden)
        // Set from the simulated values. The automatic axis still started at zero for the area marks.
        .chartYScale(domain: yRange)
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Fmt.number(v, decimals: v > 100 ? 0 : 1)).font(.caption2)
                    }
                }
            }
        }
        .frame(height: 150)
    }
}
