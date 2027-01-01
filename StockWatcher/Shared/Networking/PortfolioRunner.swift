import Foundation

/// One holding with the market data the portfolio screens need. Missing values stay nil rather than guessed.
public struct HoldingSnapshot: Sendable {
    public let holding: Holding
    /// The listing currency, or an empty string when the quote didn't report one.
    public let currency: String
    public let price: Double?
    /// CAD per one unit of the listing currency. Nil when the currency can't be converted, so the holding is left
    /// out of the CAD totals.
    public let fxToCAD: Double?
    public let maxDrawdown: Double?
    public let fundamentals: Fundamentals
    public let sector: String
    /// Cash per share over the last year, from the recorded dividends. Nil when none were recorded.
    public var trailingDividend: Double? = nil
    /// An ETF or mutual fund, whose payouts aren't a company's dividends.
    public var isFund = false

    /// Yahoo's yield, or else the annual cash (Yahoo's rate, else the recorded dividends) over the price.
    public var dividendYield: Double? {
        if let fromYahoo = fundamentals.dividendYield { return fromYahoo }
        guard let cash = fundamentals.dividendRate ?? trailingDividend, let price, price > 0 else { return nil }
        return cash / price
    }
}

/// Gathers the portfolio's market data and measures the decision record. Each holding costs one chart request,
/// shared through `UniverseChart`, and one fundamentals request. A dividend history request is added only when Yahoo
/// has no forward rate. Names are fetched four at a time, with a short
/// pause between batches, as the rankings are. Nothing here runs at launch.
public enum PortfolioRunner {

    /// One snapshot per holding row. A stock held in two accounts gets its market data fetched once and used for both.
    public static func load(_ holdings: [Holding], refresh: Bool = false) async -> [HoldingSnapshot] {
        let usdToCad = await BankOfCanadaFX.latest()?.usdToCad
        let firstBySymbol = Dictionary(holdings.map { ($0.symbol, $0) }, uniquingKeysWith: { first, _ in first })
        let market: [String: HoldingSnapshot] = await mapInBatches(Array(firstBySymbol.keys).sorted()) {
            (symbol: String) async -> HoldingSnapshot? in
            guard let representative = firstBySymbol[symbol] else { return nil }
            return await loadOne(representative, usdToCad: usdToCad, refresh: refresh)
        }
        return holdings.compactMap { row -> HoldingSnapshot? in
            guard let data = market[row.symbol] else { return nil }
            return HoldingSnapshot(holding: row, currency: data.currency, price: data.price,
                                   fxToCAD: data.fxToCAD, maxDrawdown: data.maxDrawdown,
                                   fundamentals: data.fundamentals, sector: data.sector,
                                   trailingDividend: data.trailingDividend, isFund: data.isFund)
        }
        .sorted { a, b in
            a.holding.symbol != b.holding.symbol ? a.holding.symbol < b.holding.symbol : a.holding.id < b.holding.id
        }
    }

    /// Monthly adjusted prices for every symbol with a buy, plus XIC.TO, then the decision record.
    public static func decisionRecord(buys: [TradeRecord], now: Date = Date()) async -> [DecisionRow] {
        let lastComplete = RankingTracking.lastCompleteMonth(now: now)
        let symbols = Array(Set(buys.filter { $0.isBuy }.map { $0.symbol })).sorted()
        let prices: [String: [String: Double]] = await mapInBatches(symbols) { symbol in
            await MonthlyPrices.fetch(symbol: symbol)
        }
        let benchmark = await MonthlyPrices.fetch(symbol: RankingTracking.benchmarkSymbol) ?? [:]
        return DecisionRecord.summarize(buys: buys, monthlyPrices: prices, benchmark: benchmark,
                                        lastComplete: lastComplete)
    }

    private static func loadOne(_ holding: Holding, usdToCad: Double?, refresh: Bool) async -> HoldingSnapshot {
        let symbol = holding.symbol
        let chart = await UniverseChart.load(symbol: symbol, refresh: refresh)
        // ETFs and funds get only the dividend fields, since their yield is what the holding's income uses. An unknown
        // type (an older cached chart) still asks for the full set, as before.
        let type = chart?.quote.instrumentType?.uppercased()
        let fundamentals: Fundamentals
        if type == nil || type == "EQUITY" {
            fundamentals = await cachedFundamentals("equity-fundamentals-\(symbol)", ttl: 6 * 3600, refresh: refresh) {
                // The profile's country separates a U.S. company from a foreign one listed in the U.S.
                await YahooService.shared.fetchFundamentals(symbol: symbol,
                                                            modules: YahooService.equityModules + ",assetProfile")
            }
        } else {
            fundamentals = await cachedFundamentals("fund-fundamentals-\(symbol)", ttl: 12 * 3600, refresh: refresh) {
                await YahooService.shared.fetchFundamentals(symbol: symbol, modules: YahooService.fundModules)
            }
        }
        let currency = chart?.quote.currency?.uppercased() ?? ""

        let fx = Currency.toCAD(currency, usdToCad: usdToCad)

        let closes = chart?.candles.map { $0.close } ?? []
        let isFund = type == "ETF" || type == "MUTUALFUND"
        let sector = TSXCatalog.all.first { $0.symbol == symbol }?.sector
            ?? PortfolioRisk.group(yahooSector: fundamentals.sector, isFund: isFund)
        // Yahoo's forward rate wins whenever it exists, so the history is fetched only without one.
        let trailing = fundamentals.dividendRate == nil ? await trailingDividend(symbol) : nil
        return HoldingSnapshot(holding: holding, currency: currency, price: chart?.quote.price, fxToCAD: fx,
                               maxDrawdown: QuantMetrics.maxDrawdown(closes), fundamentals: fundamentals,
                               sector: sector, trailingDividend: trailing,
                               isFund: isFund)
    }

    /// Runs `fetch` for each symbol, four at a time with a pause between batches. Symbols that return nil are
    /// left out of the result.
    /// Dividend fields change slowly, so opens reuse them and don't spend a request per name. Pull-to-refresh fetches
    /// again. A failed fetch keeps the last good data and restarts its clock, so a failing name isn't retried on every
    /// open. With no good data, the empty result is kept for an hour only.
    private static func cachedFundamentals(_ key: String, ttl: TimeInterval, refresh: Bool,
                                           fetch: () async -> Fundamentals) async -> Fundamentals {
        let cached = DataCache.shared.load(Fundamentals.self, key: key)
        if !refresh, let cached, let age = DataCache.shared.age(key: key), age < (cached.isEmpty ? 3600 : ttl) {
            return cached
        }
        let fresh = await fetch()
        if fresh.isEmpty, let cached, !cached.isEmpty {
            DataCache.shared.save(cached, key: key)
            return cached
        }
        DataCache.shared.save(fresh, key: key)
        return fresh
    }

    /// Cash dividends over the last year, from Yahoo's recorded history. Kept a day, or an hour when the history came
    /// back empty, as with the fund fields.
    private static func trailingDividend(_ symbol: String) async -> Double? {
        let key = "dividend-events-\(symbol)"
        let events: [DividendEvent]
        if let cached = DataCache.shared.load([DividendEvent].self, key: key),
           let age = DataCache.shared.age(key: key),
           age < (cached.isEmpty ? 3600 : 86_400) {
            events = cached
        } else {
            events = await YahooService.shared.fetchDividendEvents(symbol: symbol)
            DataCache.shared.save(events, key: key)
        }
        return DividendHistory.annualRate(events, now: Date())
    }

    static func mapInBatches<T: Sendable>(_ symbols: [String],
                                          _ fetch: @escaping @Sendable (String) async -> T?) async -> [String: T] {
        var out: [String: T] = [:]
        var start = 0
        while start < symbols.count {
            let end = min(start + 4, symbols.count)
            let batch = Array(symbols[start..<end])
            let results = await withTaskGroup(of: (String, T?).self) { group -> [(String, T?)] in
                for symbol in batch {
                    group.addTask { (symbol, await fetch(symbol)) }
                }
                var collected: [(String, T?)] = []
                for await item in group {
                    collected.append(item)
                }
                return collected
            }
            for (symbol, value) in results {
                if let value { out[symbol] = value }
            }
            start = end
            if start < symbols.count {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        return out
    }
}
