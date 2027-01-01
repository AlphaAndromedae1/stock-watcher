import Foundation

/// One holding for the risk view: its value in CAD, the sector it's grouped under, and its worst fall over the last year.
public struct RiskPosition: Equatable, Sendable {
    public let symbol: String
    public let marketValueCAD: Double
    /// The listing currency, such as "CAD" or "USD".
    public let currency: String
    public let sector: String
    /// The largest peak-to-trough fall over the last year, as a negative fraction. Nil without a year of prices.
    public let maxDrawdown: Double?
    /// The stock this row counts as. Rows with the same one (two accounts, or linked tickers) are one holding.
    public let stock: String

    public init(symbol: String, marketValueCAD: Double, currency: String, sector: String, maxDrawdown: Double?,
                stock: String? = nil) {
        self.symbol = symbol
        self.marketValueCAD = marketValueCAD
        self.currency = currency
        self.sector = sector
        self.maxDrawdown = maxDrawdown
        self.stock = stock ?? symbol
    }
}

public struct SectorShare: Equatable, Sendable {
    public let sector: String
    public let weight: Double
}

/// A holding's weight and its worst fall. `contribution` is weight × fall: a rough share of the portfolio's
/// fall. It's approximate, because the peaks of different holdings don't fall on the same dates.
public struct DrawdownShare: Equatable, Sendable {
    public let symbol: String
    public let weight: Double
    public let maxDrawdown: Double

    public var contribution: Double { weight * maxDrawdown }
}

public struct RiskSummary: Equatable, Sendable {
    public let totalCAD: Double
    /// Sectors by weight, largest first.
    public let sectors: [SectorShare]
    /// Share of value in listings outside CAD.
    public let nonCADWeight: Double
    public let largestSymbol: String?
    public let largestWeight: Double
    /// Holdings with a drawdown, smallest contribution first (most negative).
    public let drawdowns: [DrawdownShare]
    /// The sum of the contributions: a rough portfolio-level fall. Nil when no holding has a drawdown.
    public let approximateDrawdown: Double?
    /// Sectors above `PortfolioRisk.sectorThreshold`.
    public let concentratedSectors: [SectorShare]
    /// True when the largest stock, across accounts, is above `PortfolioRisk.positionThreshold` of the portfolio.
    public let oversizedPosition: Bool
}

public enum PortfolioRisk {
    /// A sector above this share of the portfolio is flagged. The threshold is a judgment, shown in the card.
    public static let sectorThreshold = 0.35
    /// A single holding above this share of the portfolio is flagged.
    public static let positionThreshold = 0.20

    /// Funds are grouped together. They hold many sectors, so the group is never flagged as one.
    public static let funds = "ETFs and funds"

    /// The group for a stock outside the app's list, from Yahoo's sector in the names the list uses.
    public static func group(yahooSector: String?, isFund: Bool) -> String {
        if isFund { return funds }
        switch yahooSector {
        case "Financial Services": return "Financials"
        case "Basic Materials": return "Materials"
        case "Communication Services": return "Communication"
        case "Consumer Cyclical", "Consumer Defensive": return "Consumer"
        case let sector? where !sector.isEmpty: return sector
        default: return "Other"
        }
    }

    public static func isConcentrated(_ share: SectorShare) -> Bool {
        share.weight > sectorThreshold && share.sector != funds
    }

    private struct Weighted {
        let position: RiskPosition
        let weight: Double
    }

    public static func summarize(_ positions: [RiskPosition]) -> RiskSummary? {
        let total = positions.reduce(0) { $0 + $1.marketValueCAD }
        guard total > 0 else { return nil }
        let weighted = positions.map { Weighted(position: $0, weight: $0.marketValueCAD / total) }

        var sectorWeights: [String: Double] = [:]
        for item in weighted {
            sectorWeights[item.position.sector, default: 0] += item.weight
        }
        let sectors = sectorWeights
            .map { SectorShare(sector: $0.key, weight: $0.value) }
            .sorted { $0.weight > $1.weight }

        let nonCAD = weighted
            .filter { $0.position.currency != "CAD" }
            .reduce(0) { $0 + $1.weight }
        let largest = Dictionary(grouping: weighted) { $0.position.stock }
            .mapValues { rows in rows.reduce(0) { $0 + $1.weight } }
            .max { ($0.value, $1.key) < ($1.value, $0.key) }

        let drawdowns: [DrawdownShare] = weighted.compactMap { item -> DrawdownShare? in
            guard let fall = item.position.maxDrawdown else { return nil }
            return DrawdownShare(symbol: item.position.symbol, weight: item.weight, maxDrawdown: fall)
        }
        .sorted { $0.contribution < $1.contribution }
        let approximate = drawdowns.isEmpty ? nil : drawdowns.reduce(0) { $0 + $1.contribution }

        return RiskSummary(
            totalCAD: total,
            sectors: sectors,
            nonCADWeight: nonCAD,
            largestSymbol: largest?.key,
            largestWeight: largest?.value ?? 0,
            drawdowns: drawdowns,
            approximateDrawdown: approximate,
            concentratedSectors: sectors.filter(isConcentrated),
            oversizedPosition: (largest?.value ?? 0) > positionThreshold)
    }
}
