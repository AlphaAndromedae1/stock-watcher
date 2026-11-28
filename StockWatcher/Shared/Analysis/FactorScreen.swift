import Foundation

/// One of the five factor measures the universe screen ranks, plus liquidity, which is shown but never ranked.
public enum FactorMeasure: CaseIterable, Sendable {
    case value
    case profitability
    case accruals
    case momentum
    case lowVolatility

    public var label: String {
        switch self {
        case .value: return "Value"
        case .profitability: return "Profitability"
        case .accruals: return "Accruals"
        case .momentum: return "Momentum"
        case .lowVolatility: return "Low volatility"
        }
    }

    /// Whether a larger raw number is the better outcome. Accruals and volatility are the
    /// two where lower is better.
    public var higherIsBetter: Bool {
        switch self {
        case .value, .profitability, .momentum: return true
        case .accruals, .lowVolatility: return false
        }
    }
}

/// The factor measures for one company. Each is computed from data the app already fetches,
/// and any may be nil when its inputs are missing or unusable.
public struct FactorInputs: Equatable, Sendable {
    public let symbol: String
    public let name: String
    /// False when the annual statements couldn't be fetched at all.
    public let statementsAvailable: Bool
    /// Book equity ÷ market value (price × diluted shares). Higher is cheaper.
    public let bookToMarket: Double?
    /// Gross profit ÷ total assets. Higher is more profitable.
    public let grossProfitability: Double?
    /// (Net income − operating cash flow) ÷ average total assets. Lower is better.
    public let accruals: Double?
    /// About 12-1 month price momentum. Higher is better.
    public let momentum: Double?
    /// Annualised volatility of daily returns. Lower is better.
    public let volatility: Double?
    /// Average daily value traded, in `currency`. Shown for context, never ranked.
    public let averageDollarVolume: Double?
    public let currency: String?

    public init(symbol: String, name: String, statementsAvailable: Bool = true,
                bookToMarket: Double? = nil, grossProfitability: Double? = nil, accruals: Double? = nil,
                momentum: Double? = nil, volatility: Double? = nil,
                averageDollarVolume: Double? = nil, currency: String? = nil) {
        self.symbol = symbol
        self.name = name
        self.statementsAvailable = statementsAvailable
        self.bookToMarket = bookToMarket
        self.grossProfitability = grossProfitability
        self.accruals = accruals
        self.momentum = momentum
        self.volatility = volatility
        self.averageDollarVolume = averageDollarVolume
        self.currency = currency
    }

    /// The raw measure for one factor, or nil when it couldn't be computed.
    public func raw(_ measure: FactorMeasure) -> Double? {
        switch measure {
        case .value: return bookToMarket
        case .profitability: return grossProfitability
        case .accruals: return accruals
        case .momentum: return momentum
        case .lowVolatility: return volatility
        }
    }
}

/// One ranked company. Each factor score is a percentile among the ranked names, where 1 is the
/// strongest on that factor and 0 the weakest. A nil score means that factor couldn't be computed.
public struct FactorRow: Codable, Equatable, Sendable, Identifiable {
    public let symbol: String
    public let name: String
    /// Mean of the available factor scores, from 0 to 1. Higher is stronger.
    public let composite: Double
    public let value: Double?
    public let profitability: Double?
    public let accruals: Double?
    public let momentum: Double?
    public let lowVolatility: Double?
    public let averageDollarVolume: Double?
    public let currency: String?
    /// Position by composite score (1 is strongest).
    public let rank: Int
    public var id: String { symbol }

    public init(symbol: String, name: String, composite: Double, value: Double?, profitability: Double?,
                accruals: Double?, momentum: Double?, lowVolatility: Double?,
                averageDollarVolume: Double?, currency: String?, rank: Int) {
        self.symbol = symbol
        self.name = name
        self.composite = composite
        self.value = value
        self.profitability = profitability
        self.accruals = accruals
        self.momentum = momentum
        self.lowVolatility = lowVolatility
        self.averageDollarVolume = averageDollarVolume
        self.currency = currency
        self.rank = rank
    }

    /// The factor score for one measure, or nil when it couldn't be computed.
    public func score(_ measure: FactorMeasure) -> Double? {
        switch measure {
        case .value: return value
        case .profitability: return profitability
        case .accruals: return accruals
        case .momentum: return momentum
        case .lowVolatility: return lowVolatility
        }
    }
}

/// A company left out of the screen, and why.
public struct FactorExclusion: Codable, Equatable, Sendable, Identifiable {
    public let symbol: String
    public let reason: String
    public var id: String { symbol }

    public init(symbol: String, reason: String) {
        self.symbol = symbol
        self.reason = reason
    }
}

public struct FactorRanking: Codable, Equatable, Sendable {
    public let savedAt: Date
    /// How many companies were considered (ranked plus excluded).
    public let universeSize: Int
    public let rows: [FactorRow]
    public let excluded: [FactorExclusion]

    public init(savedAt: Date, universeSize: Int, rows: [FactorRow], excluded: [FactorExclusion]) {
        self.savedAt = savedAt
        self.universeSize = universeSize
        self.rows = rows
        self.excluded = excluded
    }
}

/// Scores each company on five factors and ranks the universe by the average. Each factor is turned
/// into a percentile among the ranked names, so the scores are relative to this universe, not absolute.
/// Informational only, and never part of the Stock Watcher Score.
public enum FactorScreen {
    /// A name needs at least this many of the five measures to be ranked.
    public static let minimumMeasures = 3

    public static func rank(_ inputs: [FactorInputs], savedAt: Date = Date()) -> FactorRanking {
        var eligible: [FactorInputs] = []
        var excluded: [FactorExclusion] = []

        // Sorted by symbol first, so the result never depends on the order the data arrived in.
        for item in inputs.sorted(by: { $0.symbol < $1.symbol }) {
            if !item.statementsAvailable {
                excluded.append(FactorExclusion(symbol: item.symbol, reason: "Annual statements unavailable"))
                continue
            }
            let missing = FactorMeasure.allCases.filter { item.raw($0) == nil }
            let available = FactorMeasure.allCases.count - missing.count
            if available < minimumMeasures {
                let names = missing.map(\.label).joined(separator: ", ")
                excluded.append(FactorExclusion(
                    symbol: item.symbol,
                    reason: "Only \(available) of \(FactorMeasure.allCases.count) factors could be computed (missing: \(names))"))
                continue
            }
            eligible.append(item)
        }

        // Score each measure as a percentile across the eligible names that have it: the names
        // strictly worse than a name count fully, and names tied with it count half. The
        // strongest name gets 1 and the weakest 0. Tied names share a score. A single name gets
        // the middle score so the scale is still defined.
        var scores = Array(repeating: [FactorMeasure: Double](), count: eligible.count)
        for measure in FactorMeasure.allCases {
            let measured: [(index: Int, raw: Double)] = eligible.indices.compactMap { index in
                eligible[index].raw(measure).map { (index: index, raw: $0) }
            }
            let count = measured.count
            for entry in measured {
                var worse = 0.0
                var tied = 0.0
                for other in measured where other.index != entry.index {
                    if other.raw == entry.raw {
                        tied += 1
                    } else if (measure.higherIsBetter ? other.raw < entry.raw : other.raw > entry.raw) {
                        worse += 1
                    }
                }
                scores[entry.index][measure] = count > 1
                    ? (worse + 0.5 * tied) / Double(count - 1)
                    : 0.5
            }
        }

        // Composite is the mean of the available scores. Every eligible name has at least
        // `minimumMeasures` of them, so the mean is always taken over a few factors, never zero.
        var composites = Array(repeating: 0.0, count: eligible.count)
        for index in eligible.indices {
            let values = FactorMeasure.allCases.compactMap { scores[index][$0] }
            composites[index] = values.reduce(0, +) / Double(values.count)
        }

        let order = eligible.indices.sorted { a, b in
            if composites[a] != composites[b] {
                return composites[a] > composites[b]
            }
            return eligible[a].symbol < eligible[b].symbol
        }

        var rows: [FactorRow] = []
        for (position, index) in order.enumerated() {
            let item = eligible[index]
            rows.append(FactorRow(
                symbol: item.symbol,
                name: item.name,
                composite: composites[index],
                value: scores[index][.value],
                profitability: scores[index][.profitability],
                accruals: scores[index][.accruals],
                momentum: scores[index][.momentum],
                lowVolatility: scores[index][.lowVolatility],
                averageDollarVolume: item.averageDollarVolume,
                currency: item.currency,
                rank: position + 1))
        }
        return FactorRanking(savedAt: savedAt, universeSize: inputs.count, rows: rows, excluded: excluded)
    }
}
