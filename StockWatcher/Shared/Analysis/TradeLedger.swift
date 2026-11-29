import Foundation

/// Adjusted cost base (ACB) and tax checks from the trade log, all in CAD. Pure: no network, no storage, so the
/// rules can be tested with hand-worked numbers.
///
/// ACB is pooled across the non-registered trades of each security, at average cost. TFSA and RRSP/RRIF trades
/// don't create ACB, but they do count toward the superficial-loss rule. Everything here is a check to review,
/// not tax advice.
public enum TradeLedger {
    /// The share of a net capital gain that's taxable. The CRA's inclusion rate for 2025 is one-half.
    public static let inclusionRate = 0.5
    /// Foreign property above this total cost (CAD), held at any time in a year, must be reported on Form T1135.
    public static let t1135Threshold = 100_000.0
    /// The superficial-loss window in days, on either side of a sale.
    public static let superficialWindowDays = 30.0

    /// A non-registered position: shares and the ACB they carry, in CAD.
    public struct Position: Equatable, Sendable {
        public let symbol: String
        public let shares: Double
        public let acbCAD: Double

        public init(symbol: String, shares: Double, acbCAD: Double) {
            self.symbol = symbol
            self.shares = shares
            self.acbCAD = acbCAD
        }

        public var averageCostCAD: Double { shares > 0 ? acbCAD / shares : 0 }
    }

    /// A non-registered sale, valued in CAD.
    public struct Sale: Equatable, Sendable {
        public let tradeID: UUID
        public let symbol: String
        public let date: Date
        public let shares: Double
        public let proceedsCAD: Double
        public let costCAD: Double

        public init(tradeID: UUID, symbol: String, date: Date, shares: Double, proceedsCAD: Double, costCAD: Double) {
            self.tradeID = tradeID
            self.symbol = symbol
            self.date = date
            self.shares = shares
            self.proceedsCAD = proceedsCAD
            self.costCAD = costCAD
        }

        public var gainCAD: Double { proceedsCAD - costCAD }
    }

    /// A sale at a loss that a repurchase within the window makes superficial, so the loss is denied.
    public struct SuperficialLoss: Equatable, Sendable {
        public let sale: Sale
        /// True when the repurchase was in a registered account. Then the denied loss is lost for good.
        public let replacedInRegisteredAccount: Bool
    }

    /// Net capital gain or loss for one calendar year, and the taxable share of it.
    public struct YearGains: Equatable, Sendable {
        public let year: Int
        public let netCAD: Double
        public var taxableCAD: Double { netCAD * TradeLedger.inclusionRate }
    }

    /// A non-registered holding with an unrealized loss. `recentBuy` means a buy in the window would make
    /// a sale now superficial, so it needs checking first.
    public struct TaxLossCandidate: Equatable, Sendable {
        public let symbol: String
        public let unrealizedLossCAD: Double
        public let recentBuy: Bool
    }

    private struct State {
        var shares: Double
        var acb: Double
    }

    /// Trades in date order, with buys before sells on the same day.
    static func ordered(_ trades: [TradeRecord]) -> [TradeRecord] {
        trades.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.isBuy && !b.isBuy
        }
    }

    /// Applies one trade to a running position. Returns the sale it made, if it's a sale.
    private static func apply(_ trade: TradeRecord, to state: inout State) -> Sale? {
        let fx = trade.fxToCAD
        if trade.isBuy {
            state.shares += trade.shares
            state.acb += trade.shares * trade.price * fx + trade.feesCAD
            return nil
        }
        guard state.shares > 0 else { return nil }
        let sold = min(trade.shares, state.shares)
        let cost = state.acb * (sold / state.shares)
        let proceeds = sold * trade.price * fx - trade.feesCAD
        state.acb -= cost
        state.shares -= sold
        if state.shares < 1e-9 {
            state.shares = 0
            state.acb = 0
        }
        return Sale(tradeID: trade.id, symbol: trade.symbol, date: trade.date, shares: sold,
                    proceedsCAD: proceeds, costCAD: cost)
    }

    /// The non-registered positions still held, and every non-registered sale, in date order.
    public static func build(_ trades: [TradeRecord]) -> (positions: [String: Position], sales: [Sale]) {
        var states: [String: State] = [:]
        var sales: [Sale] = []
        for trade in ordered(trades) where !trade.isRegistered {
            var state = states[trade.symbol] ?? State(shares: 0, acb: 0)
            if let sale = apply(trade, to: &state) {
                sales.append(sale)
            }
            states[trade.symbol] = state
        }
        var positions: [String: Position] = [:]
        for (symbol, state) in states where state.shares > 1e-9 {
            positions[symbol] = Position(symbol: symbol, shares: state.shares, acbCAD: state.acb)
        }
        return (positions, sales)
    }

    /// Sales at a loss with a buy of the same security within the window, in any account, on either side.
    /// A registered repurchase makes the loss permanently lost. A non-registered one adds it to ACB instead.
    public static func superficialLosses(trades: [TradeRecord], sales: [Sale]) -> [SuperficialLoss] {
        let window = superficialWindowDays * 86_400
        return sales.compactMap { sale -> SuperficialLoss? in
            guard sale.gainCAD < 0 else { return nil }
            let repurchases = trades.filter { trade in
                trade.isBuy && trade.symbol == sale.symbol
                    && abs(trade.date.timeIntervalSince(sale.date)) <= window
            }
            guard !repurchases.isEmpty else { return nil }
            return SuperficialLoss(sale: sale,
                                   replacedInRegisteredAccount: repurchases.contains { $0.isRegistered })
        }
    }

    /// Net gains by calendar year, leaving out the losses the superficial rule denies. Losses offset gains
    /// within a year only here. Carrying losses forward between years isn't modelled.
    public static func yearGains(sales: [Sale], denied: [SuperficialLoss]) -> [YearGains] {
        let deniedIDs = Set(denied.map { $0.sale.tradeID })
        var byYear: [Int: Double] = [:]
        for sale in sales where !deniedIDs.contains(sale.tradeID) {
            byYear[year(of: sale.date), default: 0] += sale.gainCAD
        }
        return byYear.keys.sorted().map { YearGains(year: $0, netCAD: byYear[$0] ?? 0) }
    }

    /// The highest total ACB (CAD) of foreign property held outside registered plans, in each year from the
    /// first foreign trade through `throughYear`. Form T1135 uses cost, so market value isn't used here.
    public static func foreignCostPeakByYear(trades: [TradeRecord], throughYear: Int) -> [Int: Double] {
        let events = ordered(trades).filter { !$0.isRegistered && $0.isForeign }
        guard let first = events.first else { return [:] }
        let firstYear = year(of: first.date)

        var states: [String: State] = [:]
        var total = 0.0
        var peaks: [Int: Double] = [:]
        var cursor = firstYear
        for event in events {
            let eventYear = year(of: event.date)
            // Years with no trades keep the cost they started with, so each one takes the running total.
            while cursor < eventYear {
                cursor += 1
                peaks[cursor] = max(peaks[cursor] ?? 0, total)
            }
            var state = states[event.symbol] ?? State(shares: 0, acb: 0)
            _ = apply(event, to: &state)
            states[event.symbol] = state
            total = states.values.reduce(0) { $0 + $1.acb }
            peaks[eventYear] = max(peaks[eventYear] ?? 0, total)
        }
        // Years after the last trade keep the final total.
        while cursor < throughYear {
            cursor += 1
            peaks[cursor] = max(peaks[cursor] ?? 0, total)
        }
        return peaks.filter { $0.key >= firstYear && $0.key <= throughYear }
    }

    /// Non-registered holdings with an unrealized loss at today's prices, largest loss first.
    public static func taxLossCandidates(positions: [String: Position], pricesCAD: [String: Double],
                                         trades: [TradeRecord], now: Date) -> [TaxLossCandidate] {
        let window = superficialWindowDays * 86_400
        return positions.values.compactMap { position -> TaxLossCandidate? in
            guard let price = pricesCAD[position.symbol] else { return nil }
            let unrealized = position.shares * price - position.acbCAD
            guard unrealized < 0 else { return nil }
            let recent = trades.contains { trade in
                trade.isBuy && trade.symbol == position.symbol
                    && abs(now.timeIntervalSince(trade.date)) <= window
            }
            return TaxLossCandidate(symbol: position.symbol, unrealizedLossCAD: unrealized, recentBuy: recent)
        }
        .sorted { $0.unrealizedLossCAD < $1.unrealizedLossCAD }
    }

    static func year(of date: Date) -> Int {
        Int(RankingTracking.month(of: date).prefix(4)) ?? 0
    }
}
