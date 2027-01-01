import Foundation

/// One reported annual value from Yahoo's fundamentals timeseries.
public struct AnnualPoint: Codable, Equatable, Sendable {
    public let asOfDate: String
    public let value: Double
    /// The currency the statement reports in, e.g. "USD" for a company listed in Canada.
    public let currency: String?

    public init(asOfDate: String, value: Double, currency: String? = nil) {
        self.asOfDate = asOfDate
        self.value = value
        self.currency = currency
    }
}

/// One fiscal year-end, with every field that reported a value for it.
public struct AnnualYear: Equatable, Sendable {
    public let asOf: String
    /// Keyed by Yahoo's type name, e.g. "annualNetIncome".
    public let values: [String: Double]

    public init(asOf: String, values: [String: Double]) {
        self.asOf = asOf
        self.values = values
    }
}

public enum AnnualYears {
    /// Why a market value can't be worked out after a split. Yahoo's share count can stay pre-split until the next
    /// annual statements while the price moves at once, and there's no sign of when it's corrected.
    public static let splitNote = "the stock split after its latest annual statements, so the share count may be out of date"

    /// True when the stock split after the statement date (YYYY-MM-DD).
    /// shortcut: the chart covers one year, so a split 12 to 15 months ago can be missed just before a new annual report.
    public static func split(_ lastSplit: Date?, after asOf: String?) -> Bool {
        guard let lastSplit, let asOf else { return false }
        return lastSplit.formatted(.iso8601.year().month().day()) > asOf
    }

    /// Aligns per-field series into one row per fiscal year-end, newest first.
    public static func build(_ series: [String: [AnnualPoint]], maxYears: Int = 4) -> [AnnualYear] {
        var dates = Set<String>()
        for points in series.values {
            for point in points {
                dates.insert(point.asOfDate)
            }
        }
        let newestFirst = dates.sorted(by: >)
        var years: [AnnualYear] = []
        for date in newestFirst.prefix(maxYears) {
            var values: [String: Double] = [:]
            for (field, points) in series {
                if let match = points.first(where: { $0.asOfDate == date }) {
                    values[field] = match.value
                }
            }
            years.append(AnnualYear(asOf: date, values: values))
        }
        return years
    }
}
