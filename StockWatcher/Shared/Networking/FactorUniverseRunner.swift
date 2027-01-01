import Foundation

/// Scores the Magic Formula universe on the five factors, on the phone. Annual statements come from
/// the same daily cache the other scores use. Each name also needs a year of daily prices, which
/// come from one chart request that supplies the quote too. Names are processed four at a time with
/// a short pause between batches. The finished ranking is cached for a day.
public enum FactorUniverseRunner {
    public static let cacheKey = "factor.ranking.v1"
    /// A ranking older than this is not shown; the user runs it again.
    public static let cacheTTL: TimeInterval = 24 * 60 * 60

    /// The last ranking, if it is still fresh.
    public static func cachedRanking() -> FactorRanking? {
        let cache = DataCache.shared
        guard let age = cache.age(key: cacheKey), age < cacheTTL else { return nil }
        return cache.load(FactorRanking.self, key: cacheKey)
    }

    /// Ranks the universe and caches the result. `progress` reports 0...1 as batches finish.
    /// `refresh` ignores cached prices, as "Run again" does. Otherwise recent chart data is reused.
    public static func run(progress: @Sendable (Double) -> Void, refresh: Bool = false) async -> FactorRanking {
        let universe = MagicFormula.universe
        let batchSize = 4
        // One exchange rate for the whole run (CAD per USD), used to convert U.S.-dollar statements.
        let usdToCad = await BankOfCanadaFX.latest()?.usdToCad
        var inputs: [FactorInputs] = []
        var start = 0

        while start < universe.count {
            let end = min(start + batchSize, universe.count)
            let batch = Array(universe[start..<end])
            let results = await withTaskGroup(of: FactorInputs.self) { group -> [FactorInputs] in
                for entry in batch {
                    group.addTask { await loadInputs(entry, usdToCad: usdToCad, refresh: refresh) }
                }
                var out: [FactorInputs] = []
                for await item in group {
                    out.append(item)
                }
                return out
            }
            inputs.append(contentsOf: results)
            start = end
            progress(Double(start) / Double(universe.count))
            if start < universe.count {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }

        let ranking = FactorScreen.rank(inputs)
        // Clear out anything else the app has stopped using.
        _ = DataCache.shared.purge(olderThan: 7 * 24 * 60 * 60)
        // Volatility needs the year of prices, so it shows whether they loaded.
        guard RankingTracking.isComplete(loaded: inputs.map { $0.statementsAvailable && $0.volatility != nil }, usdToCad: usdToCad) else { return ranking }
        DataCache.shared.save(ranking, key: cacheKey)
        // The first run of each month is that month's cohort, followed forward by the track record.
        RankingHistoryStore.shared.recordIfNeeded(
            source: "factor", names: ranking.rows.map { TrackedName(symbol: $0.symbol, rank: $0.rank) })
        return ranking
    }

    /// Fetches one name's statements and a year of prices, then builds its inputs.
    static func loadInputs(_ entry: TSXCatalog.Entry, usdToCad: Double?, refresh: Bool) async -> FactorInputs {
        let symbol = entry.symbol
        let series = await YahooService.shared.fetchAnnualSeries(symbol: symbol)
        // A year of daily closes and the quote, from the same response. The Magic Formula run shares
        // this chart when it's fresh, so running both rankings together makes one request per name.
        let snapshot = await UniverseChart.load(symbol: symbol, refresh: refresh)
        let candles = snapshot?.candles ?? []
        let quote = snapshot?.quote
        let years = series.map { AnnualYears.build($0, maxYears: 2) } ?? []
        return makeInputs(
            symbol: symbol,
            name: entry.name,
            latest: years.first?.values,
            prior: years.count > 1 ? years[1].values : nil,
            statementCurrency: series?.values.compactMap { $0.first?.currency }.first,
            currency: quote?.currency,
            price: quote?.price,
            candles: candles,
            usdToCad: usdToCad,
            splitSinceStatements: AnnualYears.split(quote?.lastSplit, after: years.first?.asOf))
    }

    /// Builds one name's factor inputs from plain values, with no network access. Book equity is the
    /// only value input that meets a price, so it's the only one converted. Gross profit, accruals and
    /// momentum are ratios within one currency. Differing currencies that can't be converted leave book
    /// equity out, so the name still counts on the other factors.
    public static func makeInputs(symbol: String, name: String, latest: [String: Double]?,
                                  prior: [String: Double]?, statementCurrency: String?,
                                  currency: String?, price: Double?, candles: [Candle],
                                  usdToCad: Double?, splitSinceStatements: Bool = false) -> FactorInputs {
        let closes = candles.map(\.close)
        let momentum = QuantMetrics.momentum(closes)
        let volatility = QuantMetrics.volatility(closes)
        let liquidity = QuantMetrics.averageDollarVolume(candles)

        guard let latest else {
            return FactorInputs(symbol: symbol, name: name, statementsAvailable: false,
                                momentum: momentum, volatility: volatility,
                                averageDollarVolume: liquidity, currency: currency)
        }

        let conversion = Currency.conversion(from: statementCurrency, to: currency, usdToCad: usdToCad)
        // Currencies that differ and can't be converted leave equity out. Same or unknown currencies use 1.
        let mismatch = statementCurrency != nil && currency != nil && statementCurrency != currency
        var equity: Double? = nil
        if !mismatch || conversion.converted, let value = latest["annualStockholdersEquity"] {
            equity = value * conversion.factor
        }

        var marketCap: Double? = nil
        if !splitSinceStatements, let price, price > 0, let shares = latest["annualDilutedAverageShares"] ?? latest["annualOrdinarySharesNumber"], shares > 0 {
            marketCap = price * shares
        }

        return FactorInputs(
            symbol: symbol,
            name: name,
            statementsAvailable: true,
            bookToMarket: Factors.bookToMarket(equity: equity, marketCap: marketCap),
            grossProfitability: Factors.grossProfitability(
                grossProfit: latest["annualGrossProfit"],
                totalAssets: latest["annualTotalAssets"]),
            accruals: Factors.accruals(
                netIncome: latest["annualNetIncome"],
                operatingCashFlow: latest["annualOperatingCashFlow"],
                totalAssets: latest["annualTotalAssets"],
                priorTotalAssets: prior?["annualTotalAssets"]),
            momentum: momentum,
            volatility: volatility,
            averageDollarVolume: liquidity,
            currency: currency)
    }
}
