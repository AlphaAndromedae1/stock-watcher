import Foundation

/// A cash dividend Yahoo recorded: its ex-date and the amount per share, in the listing currency.
public struct DividendEvent: Equatable, Codable, Sendable {
    public let exDate: Date
    public let amount: Double

    public init(exDate: Date, amount: Double) {
        self.exDate = exDate
        self.amount = amount
    }
}

/// Dividends Yahoo actually recorded. Used as the yield input only when the forward rate is missing.
public enum DividendHistory {
    /// Cash per share with an ex-date in the 365 days to `now`, or nil when there was none.
    public static func trailingYear(_ events: [DividendEvent], now: Date) -> Double? {
        let start = now.addingTimeInterval(-365 * 86_400)
        let inYear = events.filter { $0.exDate > start && $0.exDate <= now }
        return inYear.isEmpty ? nil : inYear.reduce(0) { $0 + $1.amount }
    }
}
