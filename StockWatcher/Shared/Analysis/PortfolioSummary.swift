import Foundation

/// The holdings' value and gain in CAD, for the Watchlist card and the Portfolio screen alike. The two can still differ
/// when one has newer prices.
public struct PortfolioSummary: Equatable, Sendable {
    public let marketValue: Double
    public let cost: Double
    /// Holdings that could be included, out of `total`.
    public let count: Int
    public let total: Int
    public var gain: Double { marketValue - cost }
    public var gainPercent: Double { cost > 0 ? gain / cost * 100 : 0 }

    /// Cost is turned into CAD at today's rate too, so the gain leaves out currency moves. A holding with no price or
    /// rate is left out. Nil when none can be included.
    public static func inCAD(_ rows: [(holding: Holding, price: Double?, fxToCAD: Double?)]) -> PortfolioSummary? {
        var value = 0.0, cost = 0.0, count = 0
        for row in rows {
            guard let price = row.price, price > 0, let fx = row.fxToCAD else { continue }
            value += row.holding.marketValue(at: price) * fx
            cost += row.holding.cost * fx
            count += 1
        }
        guard count > 0 else { return nil }
        return PortfolioSummary(marketValue: value, cost: cost, count: count, total: rows.count)
    }
}
