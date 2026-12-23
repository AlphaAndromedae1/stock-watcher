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
    /// TSX full-day closures for a calendar year, as "yyyy-MM-dd", computed from the exchange's holiday rules so no
    /// yearly list needs updating. A holiday on a weekend closes the next weekday not already closed, as the TSX does
    /// (Dec 25 on a Saturday in 2027 closes Mon Dec 27, and Boxing Day then closes Tue Dec 28). MarketHoursTests checks
    /// this against the published 2026 and 2027 schedules.
    static func closures(year: Int) -> Set<String> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current   // date arithmetic only, so no DST shifts
        func day(_ month: Int, _ dayOfMonth: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth)) ?? Date()
        }
        func weekday(_ d: Date) -> Int { calendar.component(.weekday, from: d) }   // Sunday = 1, Saturday = 7
        func plusDays(_ d: Date, _ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: d) ?? d }
        func key(_ d: Date) -> String {
            let p = calendar.dateComponents([.year, .month, .day], from: d)
            return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
        }
        // The nth Monday of a month, with n = 1 for the first.
        func nthMonday(_ n: Int, month: Int) -> Date {
            let first = day(month, 1)
            return plusDays(first, (2 - weekday(first) + 7) % 7 + 7 * (n - 1))
        }
        // Easter Sunday by the anonymous Gregorian algorithm. Good Friday is two days before it.
        let a = year % 19, b = year / 100, c = year % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
        let easterMonth = (h + l - 7 * m + 114) / 31, easterDay = (h + l - 7 * m + 114) % 31 + 1
        let goodFriday = plusDays(day(easterMonth, easterDay), -2)
        var victoria = day(5, 24)   // the Monday before May 25
        while weekday(victoria) != 2 { victoria = plusDays(victoria, -1) }

        var closed = Set<String>()
        // Holidays on a Monday, and Good Friday, never fall on a weekend.
        for holiday in [goodFriday, victoria, nthMonday(3, month: 2), nthMonday(1, month: 8),
                        nthMonday(1, month: 9), nthMonday(2, month: 10)] {
            closed.insert(key(holiday))
        }
        // Fixed-date holidays move off a weekend to the next weekday that isn't already closed.
        for (month, dayOfMonth) in [(1, 1), (7, 1), (12, 25), (12, 26)] {
            var holiday = day(month, dayOfMonth)
            while [1, 7].contains(weekday(holiday)) || closed.contains(key(holiday)) {
                holiday = plusDays(holiday, 1)
            }
            closed.insert(key(holiday))
        }
        return closed
    }

    /// True on a weekday that isn't a closure, judged by the Toronto date.
    public static func isTradingDay(_ date: Date) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        guard let tz = TimeZone(identifier: "America/Toronto") else { return false }
        cal.timeZone = tz
        let wd = cal.component(.weekday, from: date)
        if wd == 1 || wd == 7 { return false }   // Sunday = 1, Saturday = 7
        let parts = cal.dateComponents([.year, .month, .day], from: date)
        let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return !closures(year: parts.year ?? 0).contains(key)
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
