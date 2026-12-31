import Foundation

/// Decides whether the newest daily bar is a finished session, and when the next background run should start.
///
/// While the TSX is trading, Yahoo's last daily bar is today's session, and its close isn't final yet. Times are in
/// Toronto time, so daylight saving is handled.
public enum SessionGuard {
    public static let zone = TimeZone(identifier: "America/Toronto") ?? .current

    /// The TSX closes at 16:00 Toronto time. A bar for today counts as final from 16:30, a margin after the close.
    static let finalMinute = 16 * 60 + 30

    private static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal
    }

    /// True when the bar's session is over by `now`. A bar from an earlier day is always final. A bar dated after today isn't.
    public static func isFinal(barDate: Date, now: Date) -> Bool {
        let cal = calendar
        let barDay = cal.startOfDay(for: barDate)
        let today = cal.startOfDay(for: now)
        if barDay < today { return true }
        if barDay > today { return false }
        let time = cal.dateComponents([.hour, .minute], from: now)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0) >= finalMinute
    }

    /// The newest session that has finished by `now`: today's once its margin has passed, otherwise the last trading day before it.
    public static func lastFinalSession(now: Date) -> Date {
        let cal = calendar
        var day = cal.startOfDay(for: now)
        if !isFinal(barDate: day, now: now) {
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        while !MarketHours.isTradingDay(day) {
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return day
    }

    /// The candles without the newest bar while that bar's session is still trading. Ratings and alerts use this;
    /// the chart keeps the live bar.
    public static func finished(_ candles: [Candle], now: Date) -> [Candle] {
        guard let last = candles.last, !isFinal(barDate: last.date, now: now) else { return candles }
        return Array(candles.dropLast())
    }

    /// The next background run: 17:00 Toronto time on a weekday, after the close and the final-bar margin.
    public static func nextRunStart(after now: Date) -> Date {
        let cal = calendar
        let fivePM = DateComponents(hour: 17, minute: 0)
        var from = now
        for _ in 0..<8 {
            if let candidate = cal.nextDate(after: from.addingTimeInterval(-1), matching: fivePM, matchingPolicy: .nextTime),
               !cal.isDateInWeekend(candidate) {
                return candidate
            }
            from = cal.date(byAdding: .day, value: 1, to: from) ?? from.addingTimeInterval(86_400)
        }
        return now.addingTimeInterval(86_400)
    }
}
