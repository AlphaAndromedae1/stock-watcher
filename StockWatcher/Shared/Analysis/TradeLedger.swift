import Foundation

/// Adjusted cost base (ACB) and tax checks from the trade log, all in CAD. Pure: no network, no storage, so the
/// rules can be tested with hand-worked numbers.
///
/// ACB is pooled across the non-registered trades of each security, at average cost. TFSA and RRSP/RRIF trades
/// don't create ACB, but they do count toward the superficial-loss rule. Dates are settlement dates. A stock held under two
/// tickers must be mapped to one before it gets here. Everything here is a check to review,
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
        /// The settlement day, which sets the tax year.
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

    /// A sale at a loss that's superficial, because shares of the same security were bought in the window and some are
    /// still held afterwards. Only the part of the sale those shares match is denied, in the same proportion.
    public struct SuperficialLoss: Equatable, Sendable {
        public let sale: Sale
        /// Shares of the sale whose loss is denied.
        public let deniedShares: Double
        /// The denied part of the loss, in CAD, as a positive amount.
        public let deniedLossCAD: Double
        /// True when a registered account holds some of the replacing shares. That part of the loss is lost for good.
        public let replacedInRegisteredAccount: Bool
        /// True when part of the denial rests on older shares in a registered account, which the CRA may or may not count.
        public var countsOlderRegisteredShares = false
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

    /// A non-registered holding with an unrealized loss. `recentBuy` means shares were bought in the last 30 days and some
    /// would still be held after selling the position, so a loss on that sale could be denied.
    public struct TaxLossCandidate: Equatable, Sendable {
        public let symbol: String
        public let unrealizedLossCAD: Double
        public let recentBuy: Bool
    }

    private struct State {
        var shares: Double
        var acb: Double
    }

    /// The day a trade settles. The CRA dates a sale, and the superficial-loss window, by settlement (T5008 guide, box 14).
    /// Trades settle the next business day since late May 2024, two days after since September 2017, and three before that.
    /// shortcut: uses exchange holidays, so a U.S. trade just before Columbus or Veterans Day can read a day early.
    static func settlementDay(_ trade: TradeRecord) -> Date {
        trade.actionRaw == nil ? settlementDay(symbol: trade.symbol, tradedOn: trade.date) : tradeDay(trade.date)
    }

    /// The day a buy or sell of `symbol` made on `date` settles.
    public static func settlementDay(symbol: String, tradedOn date: Date) -> Date {
        var day = tradeDay(date)
        let us = Listing.isUS(symbol)
        func start(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
            tradeCalendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth)) ?? .distantPast
        }
        var left = day >= start(2024, 5, us ? 28 : 27) ? 1 : (day >= start(2017, 9, 5) ? 2 : 3)
        while left > 0 {
            day = tradeDay(day, shiftedBy: 1)
            if MarketHours.isTradingDay(day, us: us) { left -= 1 }
        }
        return day
    }

    /// The trades with each linked ticker renamed to the one it counts as. A split logged once under each ticker then
    /// shows up twice, so the repeat is dropped.
    /// shortcut: a U.S. trade linked to a TSX ticker settles on the TSX's holidays, which can be a day out.
    public static func linked(_ trades: [TradeRecord], links: [String: String]) -> [TradeRecord] {
        var splits: Set<String> = []
        return trades.map { $0.withSymbol(links[$0.symbol] ?? $0.symbol) }.filter { trade in
            trade.action != .split
                || splits.insert("\(trade.symbol)|\(tradeDay(trade.date).timeIntervalSince1970)|\(trade.shares)").inserted
        }
    }

    /// Trades in day order. Within a day, splits come first, then trades in the order given, which is the order they were
    /// entered. A sale that would oversell takes a later buy from the same day first, so a mis-ordered pair still counts.
    static func ordered(_ trades: [TradeRecord]) -> [TradeRecord] {
        let sorted = trades.enumerated().sorted { a, b in
            let dayA = tradeDay(a.element.date), dayB = tradeDay(b.element.date)
            if dayA != dayB { return dayA < dayB }
            let splitA = a.element.action == .split, splitB = b.element.action == .split
            if splitA != splitB { return splitA }
            return a.offset < b.offset
        }.map(\.element)

        struct Key: Hashable { let symbol: String, account: TaxAccount }
        func key(_ trade: TradeRecord) -> Key { Key(symbol: trade.symbol, account: trade.account) }
        var held: [Key: Double] = [:]
        var out: [TradeRecord] = []
        var index = 0
        while index < sorted.count {
            let day = tradeDay(sorted[index].date)
            var today: [TradeRecord] = []
            while index < sorted.count, tradeDay(sorted[index].date) == day {
                today.append(sorted[index])
                index += 1
            }
            while let first = today.first {
                var take = 0
                if first.isSell, (held[key(first)] ?? 0) + 1e-9 < first.shares,
                   let buy = today.firstIndex(where: { $0.isBuy && key($0) == key(first) }) {
                    take = buy
                }
                let trade = today.remove(at: take)
                if trade.action == .split {
                    for (place, shares) in held where place.symbol == trade.symbol { held[place] = shares * trade.shares }
                } else if trade.actionRaw == nil {
                    held[key(trade)] = max(0, (held[key(trade)] ?? 0) + (trade.isBuy ? trade.shares : -trade.shares))
                }
                out.append(trade)
            }
        }
        return out
    }

    /// Applies one trade to a running position. Returns the sale it made, if it's a sale.
    private static func apply(_ trade: TradeRecord, to state: inout State) -> Sale? {
        let fx = trade.fxToCAD
        switch trade.action {
        case .split:
            state.shares *= trade.shares
            return nil
        case .returnOfCapital:
            let excess = trade.price - state.acb
            state.acb = max(0, -excess)
            // Cost can't go below zero. The rest is a capital gain that year.
            return excess > 1e-9 ? Sale(tradeID: trade.id, symbol: trade.symbol, date: settlementDay(trade), shares: 0,
                                        proceedsCAD: excess, costCAD: 0) : nil
        case nil:
            break
        }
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
        return Sale(tradeID: trade.id, symbol: trade.symbol, date: settlementDay(trade), shares: sold,
                    proceedsCAD: proceeds, costCAD: cost)
    }

    /// The non-registered positions still held, and every non-registered sale, in date order. A denied loss is added to
    /// the cost of the non-registered replacing shares, so it's recovered when they're sold.
    public static func build(_ trades: [TradeRecord]) -> (positions: [String: Position], sales: [Sale]) {
        walk(trades) { _, _ in }
    }

    /// `afterEach` gets each trade with the cost of every position after it, add-backs included.
    private static func walk(_ trades: [TradeRecord], afterEach: (TradeRecord, [String: State]) -> Void)
        -> (positions: [String: Position], sales: [Sale]) {
        var states: [String: State] = [:]
        var sales: [Sale] = []
        var processedBuys: Set<UUID> = []
        var bought: Set<String> = []
        // Add-backs for replacement buys that come later, keyed by that buy's trade ID.
        var waiting: [UUID: Double] = [:]
        for trade in ordered(trades) where !trade.isRegistered || trade.action == .split {
            // With no purchase logged the cost is unknown, so the amount can't be called a gain.
            if trade.action == .returnOfCapital, !bought.contains(trade.symbol) { continue }
            var state = states[trade.symbol] ?? State(shares: 0, acb: 0)
            if let sale = apply(trade, to: &state) {
                sales.append(sale)
                // Added after apply, so this sale's own cost doesn't include its add-back.
                if let found = denial(for: sale, trades: trades) {
                    let nonRegistered = found.replacing.filter { !$0.isRegistered }.reduce(0) { $0 + $1.shares }
                    for lot in found.replacing where !lot.isRegistered {
                        let addBack = found.loss.addedToCostCAD * lot.shares / nonRegistered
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
                bought.insert(trade.symbol)
                state.acb += waiting.removeValue(forKey: trade.id) ?? 0
            }
            states[trade.symbol] = state
            afterEach(trade, states)
        }
        var positions: [String: Position] = [:]
        for (symbol, state) in states where state.shares > 1e-9 {
            positions[symbol] = Position(symbol: symbol, shares: state.shares, acbCAD: state.acb)
        }
        return (positions, sales)
    }

    /// A loss is superficial when shares of the same security were bought within 30 days either side of the sale and
    /// shares of it, whenever bought, are still held at the end of that window, across every account. Only the part of
    /// the sale those shares match is denied. Buying and then selling the same shares within the window doesn't count, so selling a whole
    /// position at a loss, with no rebuy, is not superficial.
    public static func superficialLosses(trades: [TradeRecord], sales: [Sale]) -> [SuperficialLoss] {
        sales.compactMap { denial(for: $0, trades: trades)?.loss }
    }

    /// The denial for one sale, with the replacing lots it matches. Shared by `build` and `superficialLosses`, so the
    /// two can't disagree. The denied loss is split across the replacing lots by shares.
    static func denial(for sale: Sale, trades: [TradeRecord]) -> (loss: SuperficialLoss, replacing: [Acquisition])? {
        let days = Int(superficialWindowDays)
        guard sale.gainCAD < 0, sale.shares > 1e-9 else { return nil }
        let start = tradeDay(sale.date, shiftedBy: -days), end = tradeDay(sale.date, shiftedBy: days)
        let mine = trades.filter { $0.symbol == sale.symbol }
        let soldOn = mine.first { $0.id == sale.tradeID }.map { tradeDay($0.date) } ?? sale.date
        // Turns shares counted on `day` into the units of the sale, so a split in the window doesn't skew the match.
        func inSaleUnits(_ shares: Double, on day: Date) -> Double {
            mine.filter { $0.action == .split }.reduce(shares) { total, split in
                let splitDay = tradeDay(split.date)
                if splitDay > day, splitDay <= soldOn { return total * split.shares }
                if splitDay > soldOn, splitDay <= day { return total / split.shares }
                return total
            }
        }
        // The CRA's formula: the least of the shares sold, bought in the window, and held at its end. The held ones count
        // whenever they were bought (2023-0972451E5). Older shares in other accounts count too: 2022-0940941C6 treats affiliated
        // parties as one person and counts every identical share.
        let bought = mine.filter { $0.isBuy && settlementDay($0) >= start && settlementDay($0) <= end }
            .reduce(0) { $0 + inSaleUnits($1.shares, on: tradeDay($1.date)) }
        guard bought > 1e-9, !soldFromFirstPurchase(mine, start: start, end: end) else { return nil }
        let held = heldAcquisitions(symbol: sale.symbol, trades: mine, from: .distantPast, through: end)
        let heldAtEnd = inSaleUnits(held.reduce(0) { $0 + $1.shares }, on: end)
        let denied = min(sale.shares, bought, heldAtEnd)
        guard denied > 1e-9 else { return nil }
        // Shares bought in the window and still held take the loss first. Anything beyond them matches older shares in a
        // registered account, where the loss can't be recovered.
        let replacing = held.filter { $0.date >= start }
        let replacingShares = replacing.reduce(0) { $0 + $1.shares }
        let matched = min(denied, inSaleUnits(replacingShares, on: end))
        let deniedLoss = -sale.gainCAD * denied / sale.shares
        let nonRegisteredShares = replacing.filter { !$0.isRegistered }.reduce(0) { $0 + $1.shares }
        var loss = SuperficialLoss(
            sale: sale,
            deniedShares: denied,
            deniedLossCAD: deniedLoss,
            replacedInRegisteredAccount: replacing.contains { $0.isRegistered })
        loss.countsOlderRegisteredShares = matched < denied - 1e-9
        loss.addedToCostCAD = replacingShares > 1e-9
            ? deniedLoss * (matched / denied) * nonRegisteredShares / replacingShares : 0
        return (loss, replacing)
    }

    /// True when the window's only purchase opened the position before the sale, with no identical shares held in any
    /// account just before it. The CRA says such a sale needs a second purchase to be a superficial loss
    /// (2005-0150811E5). A sale in the window before that purchase makes it a rebuy, which still counts.
    private static func soldFromFirstPurchase(_ mine: [TradeRecord], start: Date, end: Date) -> Bool {
        let inWindow = mine.filter { $0.isBuy && settlementDay($0) >= start && settlementDay($0) <= end }
        guard inWindow.count == 1, let purchase = inWindow.first else { return false }
        let before = Array(ordered(mine).prefix { $0.id != purchase.id })
        return !before.contains { $0.isSell && settlementDay($0) >= start }
            && heldAcquisitions(symbol: purchase.symbol, trades: before, from: .distantPast, through: end).isEmpty
    }

    /// The shares bought from `start` onward that are still held at `end`, across every account, compared by settlement
    /// day. Each account keeps its own lots, and a sale uses up only its own account's shares, oldest first. So a
    /// sale followed by a rebuy keeps only the rebuy, and a non-registered sale can't use up TFSA shares.
    static func heldAcquisitions(symbol: String, trades: [TradeRecord], from start: Date,
                                 through end: Date) -> [Acquisition] {
        let first = tradeDay(start), last = tradeDay(end)
        var lotsByAccount: [TaxAccount: [Acquisition]] = [:]
        for trade in ordered(trades.filter { $0.symbol == symbol && settlementDay($0) <= last }) {
            if trade.action == .split {
                lotsByAccount = lotsByAccount.mapValues { lots in
                    lots.map { lot in
                        var lot = lot
                        lot.shares *= trade.shares
                        return lot
                    }
                }
            }
            if trade.isBuy {
                lotsByAccount[trade.account, default: []].append(
                    Acquisition(tradeID: trade.id, date: settlementDay(trade), shares: trade.shares, isRegistered: trade.isRegistered))
                continue
            }
            guard trade.isSell else { continue }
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
        return lotsByAccount.values.joined().filter { $0.date >= first }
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

    /// The stocks that count as foreign property: those the user marked, or else those with no CAD trade in the log.
    /// The listing is only a guess. What matters is where the company is resident, so the user can correct it.
    public static func foreignSymbols(trades: [TradeRecord], marked: [String: Bool]) -> Set<String> {
        let bySymbol = Dictionary(grouping: trades.filter { $0.actionRaw == nil }, by: \.symbol)
        return Set(bySymbol.filter { symbol, list in marked[symbol] ?? list.allSatisfy(\.isForeign) }.keys)
    }

    /// The highest total ACB (CAD) of foreign property held outside registered plans, in each year from the first foreign
    /// trade through `throughYear`. Form T1135 uses cost, so market value isn't used here. Denied losses added to cost count.
    public static func foreignCostPeakByYear(trades: [TradeRecord], throughYear: Int,
                                             marked: [String: Bool] = [:]) -> [Int: Double] {
        let foreign = foreignSymbols(trades: trades, marked: marked)
        var total = 0.0
        var peaks: [Int: Double] = [:]
        var firstYear: Int?
        var cursor = 0
        // Years with no trades keep the cost they started with.
        func advance(to year: Int) {
            while cursor < year {
                cursor += 1
                peaks[cursor] = max(peaks[cursor] ?? 0, total)
            }
        }
        _ = walk(trades) { trade, states in
            guard foreign.contains(trade.symbol), !trade.isRegistered else { return }
            let year = year(of: settlementDay(trade))
            if firstYear == nil {
                firstYear = year
                cursor = year
            }
            advance(to: year)
            total = states.filter { foreign.contains($0.key) }.reduce(0) { $0 + $1.value.acb }
            peaks[year] = max(peaks[year] ?? 0, total)
        }
        guard let firstYear else { return [:] }
        advance(to: throughYear)
        return peaks.filter { $0.key >= firstYear && $0.key <= throughYear }
    }

    /// Non-registered holdings with an unrealized loss at today's prices, largest loss first.
    public static func taxLossCandidates(positions: [String: Position], pricesCAD: [String: Double],
                                         trades: [TradeRecord], now: Date) -> [TaxLossCandidate] {
        return positions.values.compactMap { position -> TaxLossCandidate? in
            guard let price = pricesCAD[position.symbol] else { return nil }
            let unrealized = position.shares * price - position.acbCAD
            guard unrealized < 0 else { return nil }
            let settles = settlementDay(TradeRecord(symbol: position.symbol, date: now, isBuy: false, shares: 1, price: 0,
                                                    currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered,
                                                    setup: nil))
            // Selling the whole non-registered position now. A recent buy matters only if shares bought in the last
            // 30 days are still held afterwards, which is the case for shares in a registered account.
            let sellAll = TradeRecord(symbol: position.symbol, date: now, isBuy: false, shares: position.shares,
                                      price: 0, currency: "CAD", fxToCAD: 1, feesCAD: 0,
                                      account: .nonRegistered, setup: nil)
            let remaining = heldAcquisitions(symbol: position.symbol, trades: trades + [sellAll],
                                             from: .distantPast, through: settles)
            let start = tradeDay(settles, shiftedBy: -Int(superficialWindowDays))
            let recent = !remaining.isEmpty
                && trades.contains { $0.isBuy && $0.symbol == position.symbol && settlementDay($0) >= start }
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
