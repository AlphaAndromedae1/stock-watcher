import Foundation

/// How a chart places its bars along the x-axis, and how its labels are read back.
///
/// Daily ranges plot each bar at its real date. Intraday ranges (1D and 5D) plot one slot per bar, so the closed hours
/// between sessions take no space. A slot is one minute on an encoded timeline, and the axis labels decode it back to
/// the bar's own time.
public enum ChartTime {
    public static func isIntraday(_ range: ChartRange) -> Bool {
        range == .oneDay || range == .fiveDay
    }

    /// The x position of a bar: its real date on daily ranges, or its slot on intraday ranges.
    public static func xPosition(index: Int, date: Date, range: ChartRange) -> Date {
        isIntraday(range) ? Date(timeIntervalSince1970: Double(index) * 60) : date
    }

    /// The bar index encoded in an intraday x position.
    public static func index(of x: Date) -> Int {
        Int((x.timeIntervalSince1970 / 60).rounded())
    }

    /// The intraday axis ticks: the first bar of each day on 5D, and about five evenly spaced bars on 1D.
    public static func ticks(_ candles: [Candle], range: ChartRange) -> [Date] {
        guard !candles.isEmpty else { return [] }
        let indices: [Int]
        if range == .fiveDay {
            let calendar = Calendar.current
            indices = candles.indices.filter { i in
                i == 0 || !calendar.isDate(candles[i].date, inSameDayAs: candles[i - 1].date)
            }
        } else {
            indices = Array(stride(from: 0, to: candles.count, by: max(1, candles.count / 5)))
        }
        return indices.map { xPosition(index: $0, date: candles[$0].date, range: range) }
    }

    /// The text of an intraday axis label: a time on 1D, a day on 5D.
    public static func label(for x: Date, candles: [Candle], range: ChartRange) -> String {
        guard !candles.isEmpty else { return "" }
        let i = min(max(index(of: x), 0), candles.count - 1)
        let date = candles[i].date
        if range == .oneDay {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Relative volume for the volume label. On intraday ranges the newest bar is still trading, so the label uses the
    /// last full day of the daily history, and today is left out. Daily ranges use the bars on screen.
    public static func relativeVolume(range: ChartRange, bars: [Candle], history: [Candle],
                                      now: Date = Date(), calendar: Calendar = .current) -> Double? {
        guard isIntraday(range) else { return Indicators.relativeVolume(bars.volumes) }
        let startOfToday = calendar.startOfDay(for: now)
        return Indicators.relativeVolume(history.filter { $0.date < startOfToday }.volumes)
    }
}
