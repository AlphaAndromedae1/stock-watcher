import Foundation

extension DataCache {

    /// Today's saved value for `key`, or a fresh one from `fetch`, which is saved for the rest of the day. Nil when there
    /// is no saved copy and the fetch fails. The key carries the calendar day, so yesterday's copy is never used.
    public func dailyValue<T: Codable>(_ type: T.Type, key: String, fetch: () async -> T?) async -> T? {
        let dayKey = "\(key)-\(DataCache.dayStamp())"
        if let saved = load(type, key: dayKey) { return saved }
        guard let fresh = await fetch() else { return nil }
        save(fresh, key: dayKey)
        return fresh
    }

    /// The calendar day in the device's time zone, as yyyy-MM-dd.
    public static func dayStamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
