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

    /// A key for the chart: the solid and dashed lines, and the two bands.
    private var legend: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Capsule().fill(Color.accentColor).frame(width: 14, height: 2)
                Text("No trend").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { _ in
                        Capsule().fill(Color.secondary).frame(width: 3, height: 1.5)
                    }
                }
                Text("Past-year trend").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.36)).frame(width: 12, height: 9)
                Text("25–75%").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.19)).frame(width: 12, height: 9)
                Text("5–95%").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }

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

    private func xLabel(_ day: Int) -> String {
        if day == 0 { return "Today" }
        if day == result.horizonDays { return horizonName }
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
            if let last = steps.last {
                PointMark(x: .value("Day", last.offset), y: .value("No trend end", last.band[2]))
                    .symbolSize(0)
                    .annotation(position: .top) {
                        Text("No trend").font(.caption2).foregroundStyle(Color.accentColor)
                    }
            }
            if let lastTrend = result.trendMedian.last {
                PointMark(x: .value("Day", result.trendMedian.count - 1), y: .value("Trend end", lastTrend))
                    .symbolSize(0)
                    .annotation(position: .bottom) {
                        Text("Past-year trend").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            RuleMark(y: .value("Now", result.startPrice))
                .annotation(position: .topLeading, alignment: .leading) {
                    Text("Now").font(.caption2).foregroundStyle(.secondary)
                }
                .foregroundStyle(.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4]))
            if let target {
                RuleMark(y: .value("Target", target))
                    .annotation(position: .topLeading, alignment: .leading) {
                        Text("Target").font(.caption2).foregroundStyle(Pantone.emerald)
                    }
                    .foregroundStyle(Pantone.emerald.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
            if let stop {
                RuleMark(y: .value("Stop", stop))
                    .annotation(position: .topLeading, alignment: .leading) {
                        Text("Stop").font(.caption2).foregroundStyle(Pantone.livingCoral)
                    }
                    .foregroundStyle(Pantone.livingCoral.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let day = value.as(Int.self) {
                        Text(xLabel(day)).font(.caption2)
                    }
                }
            }
        }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
            legend
        }
    }
}
