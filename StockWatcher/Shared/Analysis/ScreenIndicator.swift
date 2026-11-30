import Foundation

/// The values of an indicator for the bars on screen.
///
/// An indicator needs enough bars behind it to settle. A short chart, such as one month of daily bars, has too few,
/// so its RSI and MACD come out flat or empty. When `useHistory` is set, the indicator is worked out on one close per
/// trading day: the daily history, with any day on screen that the history doesn't cover added from the bars on screen.
/// Each bar on screen then takes the value for its trading day. Without history, the bars on screen are used as they are.
public enum ScreenIndicator {
    public static func values(shown: [Candle], history: [Candle], useHistory: Bool,
                              compute: ([Double]) -> [Double]) -> [Double] {
        guard useHistory, !history.isEmpty else { return compute(shown.map(\.close)) }
        let calendar = Calendar.current

        // The history first, then the bars on screen, so a day on screen takes its latest close. The history can
        // end before the chart does, and the bars on screen fill that gap.
        var closeByDay: [Date: Double] = [:]
        for bar in history {
            closeByDay[calendar.startOfDay(for: bar.date)] = bar.close
        }
        for bar in shown {
            closeByDay[calendar.startOfDay(for: bar.date)] = bar.close
        }

        let days = closeByDay.keys.sorted()
        let values = compute(days.map { closeByDay[$0] ?? .nan })
        var valueByDay: [Date: Double] = [:]
        for (day, value) in zip(days, values) {
            valueByDay[day] = value
        }
        return shown.map { valueByDay[calendar.startOfDay(for: $0.date)] ?? .nan }
    }

    /// The last bar of each trading day, in order. On intraday bars, this gives one point per day.
    public static func lastBarPerDay(_ bars: [Candle]) -> [Candle] {
        let calendar = Calendar.current
        var out: [Candle] = []
        for bar in bars {
            if let last = out.last, calendar.isDate(last.date, inSameDayAs: bar.date) {
                out[out.count - 1] = bar
            } else {
                out.append(bar)
            }
        }
        return out
    }
}
