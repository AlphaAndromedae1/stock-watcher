import Foundation

/// Forward tracking for the Magic Formula, factor and overall rankings. Each ranking taken in a calendar month is a
/// cohort, and its names are followed forward from that month's month-end price. Returns are total returns,
/// from adjusted closes, so dividends count. This file has no network or storage, so the math can be tested
/// with hand-worked numbers.
public enum RankingTracking {
    /// Bump when a ranking rule changes, so cohorts built on different rules aren't pooled.
    /// v1: EBIT is pre-tax income plus interest expense, less interest income, with the estimate rules.
    /// Factor ties share a mid-rank score, and both rankings sort their inputs by symbol.
    /// v2: negative working capital counts as zero, and invested capital under 1% of EV is excluded.
    /// v3: book-to-market uses the year-end share count when no diluted count is reported. Value was missing before.
    /// v4: a split after the statements leaves out market value, and momentum needs close to a full year of prices.
    public static let methodologyVersion = 4

    /// Horizons in months. Twelve is the headline result. The shorter ones are early and mostly noise.
    public static let horizons = [3, 6, 12]

    /// A TSX index fund: what simply buying the market would have returned. Dividends count, as they do for the stocks.
    public static let benchmarkSymbol = "XIC.TO"

    /// Every ranking that is saved and followed, in the order the app runs them. The overall ranking needs the most
    /// figures, so it goes last and can't hold up the others.
    public static let sources = ["magic", "factor", "overall"]

    /// Whether enough loaded for a run to stand as the month's cohort, which a later run can't replace. Three quarters of
    /// the stocks must have loaded, and without the exchange rate the companies that report in US dollars drop out.
    public static func isComplete(loaded: [Bool], usdToCad: Double?) -> Bool {
        usdToCad != nil && !loaded.isEmpty && loaded.filter { $0 }.count * 4 >= loaded.count * 3
    }

    // MARK: Months ("yyyy-MM")

    /// Toronto, like the trade days, so a snapshot taken on the evening of 31 December lands in December.
    private static let torontoCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar
    }()

    /// A month as a single integer (year × 12 + month − 1), so month arithmetic is plain integer arithmetic.
    public static func monthIndex(_ month: String) -> Int? {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let number = Int(parts[1]),
              (1...12).contains(number) else { return nil }
        return year * 12 + (number - 1)
    }

    public static func month(fromIndex index: Int) -> String {
        let year = index / 12
        let number = index % 12 + 1
        return "\(year)-" + (number < 10 ? "0\(number)" : "\(number)")
    }

    /// The Toronto calendar month a date falls in.
    public static func month(of date: Date) -> String {
        let parts = torontoCalendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 1970
        let number = parts.month ?? 1
        return "\(year)-" + (number < 10 ? "0\(number)" : "\(number)")
    }

    /// The newest month whose month-end price is final at `now`: the month before the current one.
    public static func lastCompleteMonth(now: Date) -> String {
        let parts = torontoCalendar.dateComponents([.year, .month], from: now)
        let index = (parts.year ?? 1970) * 12 + ((parts.month ?? 1) - 1) - 1
        return month(fromIndex: index)
    }

    // MARK: Returns

    /// The total return from a cohort's start month to the month `horizon` months later. Measured from
    /// month-end adjusted closes. Returns nil when the end month isn't complete yet or a price is missing.
    public static func totalReturn(prices: [String: Double], from start: String, horizon: Int,
                                   lastComplete: String) -> Double? {
        guard let startIndex = monthIndex(start), let lastIndex = monthIndex(lastComplete),
              startIndex + horizon <= lastIndex else { return nil }
        let end = month(fromIndex: startIndex + horizon)
        guard let startPrice = prices[start], let endPrice = prices[end], startPrice > 0 else { return nil }
        return endPrice / startPrice - 1
    }
}

/// One name in a cohort, with its rank when the cohort was taken (1 is best).
public struct TrackedName: Codable, Equatable, Sendable {
    public let symbol: String
    public let rank: Int

    public init(symbol: String, rank: Int) {
        self.symbol = symbol
        self.rank = rank
    }
}

/// One ranking taken in one calendar month. `source` is "magic", "factor" or "overall".
public struct RankingSnapshot: Codable, Equatable, Sendable, Identifiable {
    public let source: String
    public let month: String
    public let takenAt: Date
    public let methodologyVersion: Int
    public let names: [TrackedName]

    public var id: String { "\(source)-\(month)" }

    public init(source: String, month: String, takenAt: Date, methodologyVersion: Int, names: [TrackedName]) {
        self.source = source
        self.month = month
        self.takenAt = takenAt
        self.methodologyVersion = methodologyVersion
        self.names = names
    }
}

/// One cohort's result over one horizon. Every figure is an equal-weighted average of simple total returns.
public struct CohortResult: Equatable, Sendable {
    public let horizonMonths: Int
    /// Names with both a start and an end price.
    public let namesMeasured: Int
    /// Names in the cohort with no end price by now, such as delisted names or missing data.
    public let namesDropped: Int
    public let topThirdReturn: Double
    public let bottomThirdReturn: Double
    public let universeAverageReturn: Double
    /// The TSX composite over the same months, when its prices are available.
    public let benchmarkReturn: Double?

    /// The main selection test: the strongest third against the weakest third.
    public var topMinusBottom: Double { topThirdReturn - bottomThirdReturn }
    /// The strongest third against the index fund, when its prices are available.
    public var topMinusBenchmark: Double? { benchmarkReturn.map { topThirdReturn - $0 } }
    /// The strongest third against every measured name.
    public var topMinusUniverse: Double { topThirdReturn - universeAverageReturn }

    public init(horizonMonths: Int, namesMeasured: Int, namesDropped: Int, topThirdReturn: Double,
                bottomThirdReturn: Double, universeAverageReturn: Double, benchmarkReturn: Double?) {
        self.horizonMonths = horizonMonths
        self.namesMeasured = namesMeasured
        self.namesDropped = namesDropped
        self.topThirdReturn = topThirdReturn
        self.bottomThirdReturn = bottomThirdReturn
        self.universeAverageReturn = universeAverageReturn
        self.benchmarkReturn = benchmarkReturn
    }
}

public enum CohortMath {
    /// Scores one cohort over one horizon. `returns` maps each symbol to its total return over the horizon, and
    /// a missing symbol is a dropped name. The strongest third is the best-ranked third of the measured names.
    /// Returns nil with fewer than three measured names, because a third needs at least one name.
    public static func evaluate(names: [TrackedName], returns: [String: Double], benchmark: Double?,
                                horizonMonths: Int) -> CohortResult? {
        let measured = names
            .compactMap { name -> (rank: Int, value: Double)? in
                guard let value = returns[name.symbol] else { return nil }
                return (rank: name.rank, value: value)
            }
            .sorted { $0.rank < $1.rank }
        guard measured.count >= 3 else { return nil }

        let third = measured.count / 3
        let top = mean(measured.prefix(third).map { $0.value })
        let bottom = mean(measured.suffix(third).map { $0.value })
        let universe = mean(measured.map { $0.value })
        return CohortResult(horizonMonths: horizonMonths, namesMeasured: measured.count,
                            namesDropped: names.count - measured.count, topThirdReturn: top,
                            bottomThirdReturn: bottom, universeAverageReturn: universe,
                            benchmarkReturn: benchmark)
    }

    private static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(values.count)
    }
}
