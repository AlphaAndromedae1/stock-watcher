import Foundation

/// Deep-link URL scheme shared by the app (handling) and widgets (building).
/// Example: stockwatcher://stock?symbol=XEQT.TO
public enum StockWatcherURL {
    public static let scheme = "stockwatcher"

    public static func stock(_ symbol: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "stock"
        c.queryItems = [URLQueryItem(name: "symbol", value: symbol)]
        return c.url
    }

    public static func symbol(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "symbol" })?.value
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

/// TSX regular trading hours: 9:30–16:00 America/Toronto, Mon–Fri, except the full-day closures below.
public enum MarketHours {
    /// TSX full-day closures, as Toronto dates. shortcut: the list runs only through 2027, so later closures aren't skipped; add each year's before it ends.
    static let closures: Set<String> = [
        "2026-01-01", "2026-02-16", "2026-04-03", "2026-05-18", "2026-07-01", "2026-08-03",
        "2026-09-07", "2026-10-12", "2026-12-25", "2026-12-28", "2027-01-01"
    ]

    /// True on a weekday that isn't a closure, judged by the Toronto date.
    public static func isTradingDay(_ date: Date) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        guard let tz = TimeZone(identifier: "America/Toronto") else { return false }
        cal.timeZone = tz
        let wd = cal.component(.weekday, from: date)
        if wd == 1 || wd == 7 { return false }   // Sunday = 1, Saturday = 7
        let parts = cal.dateComponents([.year, .month, .day], from: date)
        let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return !closures.contains(key)
    }

    public static func isTSXOpen(at date: Date = Date()) -> Bool {
        guard isTradingDay(date) else { return false }
        var cal = Calendar(identifier: .gregorian)
        guard let tz = TimeZone(identifier: "America/Toronto") else { return false }
        cal.timeZone = tz
        let comps = cal.dateComponents([.hour, .minute], from: date)
        guard let h = comps.hour, let m = comps.minute else { return false }
        let minutes = h * 60 + m
        return minutes >= (9 * 60 + 30) && minutes < (16 * 60)
    }

    /// Next time the widget timeline should refresh, confined to weekdays
    /// 9:30 AM – 4:30 PM America/Toronto. Outside that window the next refresh
    /// is parked at the following session's open, so WidgetKit isn't woken
    /// (and Yahoo isn't polled) overnight or on weekends when prices can't move.
    public static func nextWidgetRefresh(after date: Date = Date(),
                                         intervalMinutes: Int = 30) -> Date {
        var cal = Calendar(identifier: .gregorian)
        guard let tz = TimeZone(identifier: "America/Toronto") else {
            return date.addingTimeInterval(Double(intervalMinutes) * 60)
        }
        cal.timeZone = tz
        let openMin = 9 * 60 + 30
        let closeMin = 16 * 60 + 30   // keep refreshing 30 min past the close

        func minutesOfDay(_ d: Date) -> Int {
            let c = cal.dateComponents([.hour, .minute], from: d)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        func atOpen(_ d: Date) -> Date {
            cal.date(bySettingHour: 9, minute: 30, second: 0, of: d) ?? d
        }

        // A normal interval step from now.
        let candidate = date.addingTimeInterval(Double(intervalMinutes) * 60)

        if isTradingDay(candidate) {
            let m = minutesOfDay(candidate)
            if m >= openMin && m <= closeMin { return candidate }  // in session
            if m < openMin { return atOpen(candidate) }            // pre-market → open
        }

        // After hours or weekend → roll to the next weekday's open.
        var day = candidate
        repeat {
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day
        } while !isTradingDay(day)
        return atOpen(day)
    }
}
