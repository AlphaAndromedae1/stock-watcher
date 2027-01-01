import Foundation

/// A commodity whose price drives a producer's earnings and shares, so a high place may reflect the commodity and
/// not the company. Pipelines are left out: they're paid mostly for volume, not for the oil price.
public enum Commodity: String, CaseIterable, Sendable {
    case gold = "gold"
    case oilAndGas = "oil and gas"
    case baseMetals = "copper and base metal"
    case uranium = "uranium"
    case potash = "fertilizer"

    private var symbols: Set<String> {
        switch self {
        case .gold: return MagicFormula.goldSymbols
        case .oilAndGas: return ["CNQ.TO", "SU.TO", "CVE.TO", "IMO.TO", "TOU.TO", "WCP.TO"]
        case .baseMetals: return ["FM.TO", "LUN.TO", "TECK-B.TO"]
        case .uranium: return ["CCO.TO"]
        case .potash: return ["NTR.TO"]
        }
    }

    public static func driving(_ symbol: String) -> Commodity? {
        allCases.first { $0.symbols.contains(symbol) }
    }
}

/// One stock's raw measures, grouped by the idea they measure. Higher is always better, and nil means missing.
/// Each list holds the same measures in the same order for every stock it's compared with.
public struct OverallInputs: Equatable, Sendable {
    public let symbol: String
    public let name: String
    public let isFinancial: Bool
    public let trend: [Double?]
    public let cheapness: [Double?]
    public let quality: [Double?]
    public let steadiness: [Double?]

    public init(symbol: String, name: String, isFinancial: Bool, trend: [Double?], cheapness: [Double?],
                quality: [Double?], steadiness: [Double?]) {
        self.symbol = symbol
        self.name = name
        self.isFinancial = isFinancial
        self.trend = trend
        self.cheapness = cheapness
        self.quality = quality
        self.steadiness = steadiness
    }
}

/// One ranked stock. Every score runs from 0 to 1, and higher is stronger.
public struct OverallRow: Codable, Equatable, Sendable, Identifiable {
    public let symbol: String
    public let name: String
    public let score: Double
    public let trend: Double
    public let cheapness: Double
    public let quality: Double
    public let steadiness: Double
    public var id: String { symbol }
    public var commodity: Commodity? { Commodity.driving(symbol) }
}

public struct OverallRanking: Codable, Equatable, Sendable {
    public let savedAt: Date
    public let universeSize: Int
    /// Strongest first.
    public let rows: [OverallRow]
    public let excluded: [FactorExclusion]
    /// False when too few banks and insurers, or too few other companies, loaded for a fair comparison.
    public let isComplete: Bool

    public var top: OverallRow? { rows.first }
    /// When a commodity producer comes first, the best stock that isn't one.
    public var nextWithoutCommodity: OverallRow? {
        top?.commodity == nil ? nil : rows.first { $0.commodity == nil }
    }
}

/// Ranks every TSX catalog name on four ideas that count equally: trend, cheapness, quality and steadiness.
/// The rule was fixed before any result was seen. Over 43 months to December 2026 the top third showed no clear edge over
/// all the stocks, so don't tune the rule to that test.
///
/// - Each measure is used once, so price momentum or a low price can't count twice, as it would in an average of
///   the trend list, the Magic Formula and the factor ranking.
/// - Banks and insurers are compared with each other on cheapness and quality, because the other companies' measures
///   don't work for them. Trend and steadiness come from prices, so all stocks are compared together.
/// - An idea's measures are averaged and then ranked again. Without that, an idea with one measure spreads wider than
///   one with three and pulls harder on the result.
/// Informational only, and never part of the Stock Watcher Score.
public enum OverallScreen {

    public static func rank(_ inputs: [OverallInputs], savedAt: Date = Date()) -> OverallRanking {
        var eligible: [OverallInputs] = []
        var excluded: [FactorExclusion] = []
        // Sorted by symbol first, so the result never depends on the order the data arrived in.
        for item in inputs.sorted(by: { $0.symbol < $1.symbol }) {
            let ideas = [("trend", item.trend), ("cheapness", item.cheapness), ("quality", item.quality), ("steadiness", item.steadiness)]
            let missing = ideas.filter { $0.1.allSatisfy { $0 == nil } }.map(\.0)
            if missing.isEmpty {
                eligible.append(item)
            } else {
                excluded.append(FactorExclusion(symbol: item.symbol, reason: "No figures for \(missing.joined(separator: ", "))"))
            }
        }

        let everyone = [Array(eligible.indices)]
        let byGroup = [true, false].map { financial in eligible.indices.filter { eligible[$0].isFinancial == financial } }
        let trend = scores(eligible.map(\.trend), groups: everyone)
        let cheapness = scores(eligible.map(\.cheapness), groups: byGroup)
        let quality = scores(eligible.map(\.quality), groups: byGroup)
        let steadiness = scores(eligible.map(\.steadiness), groups: everyone)

        let rows = eligible.indices.map { i in
            OverallRow(symbol: eligible[i].symbol, name: eligible[i].name,
                       score: (trend[i] + cheapness[i] + quality[i] + steadiness[i]) / 4,
                       trend: trend[i], cheapness: cheapness[i], quality: quality[i], steadiness: steadiness[i])
        }
        let isComplete = [true, false].allSatisfy { financial in
            let all = inputs.filter { $0.isFinancial == financial }.count
            return eligible.filter { $0.isFinancial == financial }.count * 4 >= all * 3
        }
        return OverallRanking(savedAt: savedAt, universeSize: inputs.count,
                              rows: rows.sorted { ($1.score, $0.symbol) < ($0.score, $1.symbol) },
                              excluded: excluded, isComplete: isComplete && !rows.isEmpty)
    }

    /// Each stock's place on one idea within its group: the average of its places on the measures it has, ranked again.
    private static func scores(_ measures: [[Double?]], groups: [[Int]]) -> [Double] {
        var out = Array(repeating: 0.5, count: measures.count)
        for group in groups {
            guard let first = group.first else { continue }
            let places = measures[first].indices.map { column in percentiles(group.map { measures[$0][column] }) }
            let averages = group.indices.map { row -> Double? in
                let mine = places.compactMap { $0[row] }
                return mine.isEmpty ? nil : mine.reduce(0, +) / Double(mine.count)
            }
            for (row, place) in percentiles(averages).enumerated() { out[group[row]] = place ?? 0.5 }
        }
        return out
    }

    /// The share of values each one beats, with ties and the value itself counted as half. The best of a small group
    /// then scores a little under the best of a large one, so the 14 financials get no head start.
    private static func percentiles(_ values: [Double?]) -> [Double?] {
        let known = values.compactMap { $0 }
        return values.map { value in
            guard let value else { return nil }
            let worse = known.filter { $0 < value }.count
            let same = known.filter { $0 == value }.count
            return (Double(worse) + Double(same) / 2) / Double(known.count)
        }
    }
}
