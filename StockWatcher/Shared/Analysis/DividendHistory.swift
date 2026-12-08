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
    /// Cash per share for one year, from the latest payments: as many as fit in a year at the usual gap between them.
    /// Counting by calendar year takes five quarterly payments when ex-dates drift early. Nil when the last payment
    /// is over about 400 days old, so a payer that has stopped keeps no rate.
    public static func annualRate(_ events: [DividendEvent], now: Date) -> Double? {
        let past = events.filter { $0.exDate <= now }.sorted { $0.exDate < $1.exDate }
        guard let last = past.last, now.timeIntervalSince(last.exDate) <= 400 * 86_400 else { return nil }
        let gaps = zip(past, past.dropFirst()).map { pair in pair.1.exDate.timeIntervalSince(pair.0.exDate) / 86_400 }
        let typicalGap = gaps.isEmpty ? 365.25 : max(gaps.sorted()[gaps.count / 2], 1)
        let perYear = max(1, Int((365.25 / typicalGap).rounded()))
        return past.suffix(perYear).reduce(0) { $0 + $1.amount }
    }
}
