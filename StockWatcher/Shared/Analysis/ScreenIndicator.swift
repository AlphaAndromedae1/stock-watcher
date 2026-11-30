import Foundation

/// The values of an indicator for the bars on screen.
///
/// An indicator needs enough bars behind it to settle. A short chart, such as one month of daily bars, has too few,
/// so its RSI and MACD come out flat or empty. When `useHistory` is set, the indicator is worked out on the daily
/// history, and each bar on screen takes the value for its trading day. Otherwise it's worked out on the bars on screen.
public enum ScreenIndicator {
    public static func values(shown: [Candle], history: [Candle], useHistory: Bool,
                              compute: ([Double]) -> [Double]) -> [Double] {
        guard useHistory, !history.isEmpty else { return compute(shown.map(\.close)) }
        let calendar = Calendar.current
        let daily = compute(history.map(\.close))
        var byDay: [Date: Double] = [:]
        for (i, bar) in history.enumerated() where daily[i].isFinite {
            byDay[calendar.startOfDay(for: bar.date)] = daily[i]
        }
        // A day missing from the history keeps the last value before it.
        var out: [Double] = []
        out.reserveCapacity(shown.count)
        var last = Double.nan
        for bar in shown {
            if let value = byDay[calendar.startOfDay(for: bar.date)] { last = value }
            out.append(last)
        }
        return out
    }
}
