import Foundation

/// Adjusted cost base (ACB) and tax checks from the trade log, all in CAD. Pure: no network, no storage, so the
/// rules can be tested with hand-worked numbers.
///
/// ACB is pooled across the non-registered trades of each security, at average cost. TFSA and RRSP/RRIF trades
/// don't create ACB, but they do count toward the superficial-loss rule. Everything here is a check to review,
/// not tax advice.
public enum TradeLedger {
    /// The share of a net capital gain that's taxable. The CRA's inclusion rate is one-half. The proposed rise to two-thirds was cancelled in March 2025.
    public static let inclusionRate = 0.5
    /// Foreign property above this total cost (CAD), held at any time in a year, must be reported on Form T1135.
    public static let t1135Threshold = 100_000.0
    /// The superficial-loss window in days, on either side of a sale.
    public static let superficialWindowDays = 30.0

    /// Trades are dated by the Toronto day the user sees, whatever time of day they were entered.
    private static var tradeCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar
    }

    /// Midnight in Toronto on the trade's day. Trades compare by this, so a buy and a sell on one day compare equal.
    static func tradeDay(_ date: Date) -> Date {
        tradeCalendar.startOfDay(for: date)
    }

    /// Midnight in Toronto, `days` days from the trade's day.
    static func tradeDay(_ date: Date, shiftedBy days: Int) -> Date {
        tradeCalendar.date(byAdding: .day, value: days, to: tradeDay(date)) ?? tradeDay(date)
    }

    /// The date to store for a trade the user picked: Toronto noon on the calendar day picked in `zone`. The Toronto
    /// trade day then matches the day picked, and the date still shows as that day from the Americas to Europe.
    /// shortcut: east of about UTC+7 the stored date shows a day late, since Toronto noon falls the next local day.
    public static func storedDate(picked: Date, in zone: TimeZone) -> Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let day = local.dateComponents([.year, .month, .day], from: picked)
        let noon = DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        return tradeCalendar.date(from: noon) ?? picked
    }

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

    /// A sale at a loss that shares of the same security, bought in the window and still held afterwards, make
    /// superficial. Only the part of the sale those shares match is denied, in the same proportion.
    public struct SuperficialLoss: Equatable, Sendable {
        public let sale: Sale
        /// Shares of the sale whose loss is denied.
        public let deniedShares: Double
        /// The denied part of the loss, in CAD, as a positive amount.
        public let deniedLossCAD: Double
        /// True when a registered account holds some of the replacing shares. That part of the loss is lost for good.
        public let replacedInRegisteredAccount: Bool
        /// The part of the denied loss added to the cost of non-registered replacing shares, in CAD.
        public var addedToCostCAD: Double = 0
    }

    /// Shares bought and not yet sold, in one lot, for the first-in, first-out matching of the superficial test.
    struct Acquisition: Equatable {
        let tradeID: UUID
        let date: Date
        var shares: Double
        let isRegistered: Bool
    }

    /// Net capital gain or loss for one calendar year, and the taxable share of it.
    public struct YearGains: Equatable, Sendable {
        public let year: Int
        public let netCAD: Double
        public var taxableCAD: Double { netCAD * TradeLedger.inclusionRate }
    }

    /// A non-registered holding with an unrealized loss. `recentBuy` means shares bought in the last 30 days would
    /// still be held after selling the position, so a loss on that sale could be denied.
    public struct TaxLossCandidate: Equatable, Sendable {
        public let symbol: String
        public let unrealizedLossCAD: Double
        public let recentBuy: Bool
    }

    private struct State {
        var shares: Double
        var acb: Double
    }

    /// Trades in day order, with buys before sells on the same day, whatever time each was entered.
    static func ordered(_ trades: [TradeRecord]) -> [TradeRecord] {
        trades.sorted { a, b in
            let dayA = tradeDay(a.date), dayB = tradeDay(b.date)
            if dayA != dayB { return dayA < dayB }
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
        // The fee belongs to the whole trade, so only its share for the shares actually sold counts.
        let proceeds = sold * trade.price * fx - (trade.shares > 0 ? trade.feesCAD * sold / trade.shares : 0)
        state.acb -= cost
        state.shares -= sold
        if state.shares < 1e-9 {
            state.shares = 0
            state.acb = 0
        }
        return Sale(tradeID: trade.id, symbol: trade.symbol, date: trade.date, shares: sold,
                    proceedsCAD: proceeds, costCAD: cost)
    }

    /// The non-registered positions still held, and every non-registered sale, in date order. A denied loss is added to
    /// the cost of the non-registered replacing shares, so it's recovered when they're sold.
    public static func build(_ trades: [TradeRecord]) -> (positions: [String: Position], sales: [Sale]) {
        var states: [String: State] = [:]
        var sales: [Sale] = []
        var processedBuys: Set<UUID> = []
        // Add-backs for replacement buys that come later, keyed by that buy's trade ID.
        var waiting: [UUID: Double] = [:]
        for trade in ordered(trades) where !trade.isRegistered {
            var state = states[trade.symbol] ?? State(shares: 0, acb: 0)
            if let sale = apply(trade, to: &state) {
                sales.append(sale)
                // Added after apply, so this sale's own cost doesn't include its add-back.
                if let found = denial(for: sale, trades: trades) {
                    let replacingShares = found.replacing.reduce(0) { $0 + $1.shares }
                    for lot in found.replacing where !lot.isRegistered {
                        let addBack = found.loss.deniedLossCAD * lot.shares / replacingShares
                        if processedBuys.contains(lot.tradeID) {
                            state.acb += addBack
                        } else {
                            waiting[lot.tradeID, default: 0] += addBack
                        }
                    }
                }
            }
            if trade.isBuy {
                processedBuys.insert(trade.id)
                state.acb += waiting.removeValue(forKey: trade.id) ?? 0
            }
            states[trade.symbol] = state
        }
        var positions: [String: Position] = [:]
        for (symbol, state) in states where state.shares > 1e-9 {
            positions[symbol] = Position(symbol: symbol, shares: state.shares, acbCAD: state.acb)
        }
        return (positions, sales)
    }

    /// A loss is superficial when shares of the same security were bought within 30 days either side of the sale and
    /// are still held at the end of that window, across every account. Only the part of the sale those shares match
    /// is denied. Buying and then selling the same shares within the window doesn't count, so selling a whole
    /// position at a loss, with no rebuy, is not superficial.
    public static func superficialLosses(trades: [TradeRecord], sales: [Sale]) -> [SuperficialLoss] {
        sales.compactMap { denial(for: $0, trades: trades)?.loss }
    }

    /// The denial for one sale, with the replacing lots it matches. Shared by `build` and `superficialLosses`, so the
    /// two can't disagree. The denied loss is split across the replacing lots by shares.
    static func denial(for sale: Sale, trades: [TradeRecord]) -> (loss: SuperficialLoss, replacing: [Acquisition])? {
        let days = Int(superficialWindowDays)
        guard sale.gainCAD < 0, sale.shares > 1e-9 else { return nil }
        let replacing = heldAcquisitions(symbol: sale.symbol, trades: trades,
                                         from: tradeDay(sale.date, shiftedBy: -days),
                                         through: tradeDay(sale.date, shiftedBy: days))
        let replacingShares = replacing.reduce(0) { $0 + $1.shares }
        guard replacingShares > 1e-9 else { return nil }
        let denied = min(sale.shares, replacingShares)
        let deniedLoss = -sale.gainCAD * denied / sale.shares
        let nonRegisteredShares = replacing.filter { !$0.isRegistered }.reduce(0) { $0 + $1.shares }
        var loss = SuperficialLoss(
            sale: sale,
            deniedShares: denied,
            deniedLossCAD: deniedLoss,
            replacedInRegisteredAccount: replacing.contains { $0.isRegistered })
        loss.addedToCostCAD = deniedLoss * nonRegisteredShares / replacingShares
        return (loss, replacing)
    }

    /// The shares bought from `start` onward that are still held at `end`, across every account, compared by trade
    /// day. Each account keeps its own lots, and a sale uses up only its own account's shares, oldest first. So a
    /// sale followed by a rebuy keeps only the rebuy, and a non-registered sale can't use up TFSA shares.
    static func heldAcquisitions(symbol: String, trades: [TradeRecord], from start: Date,
                                 through end: Date) -> [Acquisition] {
        let first = tradeDay(start), last = tradeDay(end)
        var lotsByAccount: [TaxAccount: [Acquisition]] = [:]
        for trade in ordered(trades.filter { $0.symbol == symbol && tradeDay($0.date) <= last }) {
            if trade.isBuy {
                lotsByAccount[trade.account, default: []].append(
                    Acquisition(tradeID: trade.id, date: trade.date, shares: trade.shares, isRegistered: trade.isRegistered))
                continue
            }
            var lots = lotsByAccount[trade.account] ?? []
            var remaining = trade.shares
            while remaining > 1e-9, !lots.isEmpty {
                let matched = min(remaining, lots[0].shares)
                remaining -= matched
                lots[0].shares -= matched
                if lots[0].shares <= 1e-9 { lots.removeFirst() }
            }
            lotsByAccount[trade.account] = lots
        }
        return lotsByAccount.values.joined().filter { tradeDay($0.date) >= first }
    }

    /// Net gains by calendar year. The denied part of a loss doesn't count. Losses offset gains within a year only
    /// here. Carrying losses forward between years isn't modelled.
    public static func yearGains(sales: [Sale], denied: [SuperficialLoss]) -> [YearGains] {
        var deniedByID: [UUID: Double] = [:]
        for item in denied {
            deniedByID[item.sale.tradeID] = item.deniedLossCAD
        }
        var byYear: [Int: Double] = [:]
        for sale in sales {
            // A denied loss is taken back out of the loss, so the net is higher by that amount.
            byYear[year(of: sale.date), default: 0] += sale.gainCAD + (deniedByID[sale.tradeID] ?? 0)
        }
        return byYear.keys.sorted().map { YearGains(year: $0, netCAD: byYear[$0] ?? 0) }
    }

    /// The highest total ACB (CAD) of foreign property held outside registered plans, in each year from the
    /// first foreign trade through `throughYear`. Form T1135 uses cost, so market value isn't used here.
    public static func foreignCostPeakByYear(trades: [TradeRecord], throughYear: Int) -> [Int: Double] {
        let events = ordered(trades).filter { !$0.isRegistered && $0.isForeign }
        guard let first = events.first else { return [:] }
        let firstYear = year(of: first.date)

        // shortcut: ignores superficial-loss add-backs, which raise non-registered cost, so a peak can read low; use build's pass if T1135 needs exact cost.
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
        return positions.values.compactMap { position -> TaxLossCandidate? in
            guard let price = pricesCAD[position.symbol] else { return nil }
            let unrealized = position.shares * price - position.acbCAD
            guard unrealized < 0 else { return nil }
            // Selling the whole non-registered position now. A recent buy matters only if shares bought in the last
            // 30 days are still held afterwards, which is the case for shares in a registered account.
            let sellAll = TradeRecord(symbol: position.symbol, date: now, isBuy: false, shares: position.shares,
                                      price: 0, currency: "CAD", fxToCAD: 1, feesCAD: 0,
                                      account: .nonRegistered, setup: nil)
            let remaining = heldAcquisitions(symbol: position.symbol, trades: trades + [sellAll],
                                             from: tradeDay(now, shiftedBy: -Int(superficialWindowDays)), through: now)
            let recent = remaining.reduce(0) { $0 + $1.shares } > 1e-9
            return TaxLossCandidate(symbol: position.symbol, unrealizedLossCAD: unrealized, recentBuy: recent)
        }
        .sorted { $0.unrealizedLossCAD < $1.unrealizedLossCAD }
    }

    static func year(of date: Date) -> Int {
        tradeCalendar.component(.year, from: date)
    }

    /// The Toronto calendar month, "YYYY-MM", that a trade falls in.
    static func month(of date: Date) -> String {
        let parts = tradeCalendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 1970, parts.month ?? 1)
    }
}
