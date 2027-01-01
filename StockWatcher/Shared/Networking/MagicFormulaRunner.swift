import Foundation

/// Runs the Magic Formula on the phone. Each name's annual statements come from the
/// same daily cache the Piotroski and Altman scores use, and each name needs one price.
/// Names are processed four at a time with a short pause between batches, so Yahoo
/// isn't hit in bursts. The finished ranking is cached for a day.
public enum MagicFormulaRunner {
    public static let cacheKey = "magic.ranking.v2"
    /// A ranking older than this is not shown; the user runs it again.
    public static let cacheTTL: TimeInterval = 24 * 60 * 60

    /// The last ranking, if it is still fresh.
    public static func cachedRanking() -> MagicRanking? {
        let cache = DataCache.shared
        guard let age = cache.age(key: cacheKey), age < cacheTTL else { return nil }
        return cache.load(MagicRanking.self, key: cacheKey)
    }

    /// Ranks the universe and caches the result. `progress` reports 0...1 as batches finish.
    /// `refresh` ignores cached prices, as "Run again" does. Otherwise recent chart data is reused.
    public static func run(progress: @Sendable (Double) -> Void, refresh: Bool = false) async -> MagicRanking {
        let universe = MagicFormula.universe
        let batchSize = 4
        // One exchange rate for the whole run (CAD per USD), used to convert U.S.-dollar statements.
        let usdToCad = await BankOfCanadaFX.latest()?.usdToCad
        var inputs: [MagicInputs] = []
        var start = 0

        while start < universe.count {
            let end = min(start + batchSize, universe.count)
            let batch = Array(universe[start..<end])
            let results = await withTaskGroup(of: MagicInputs.self) { group -> [MagicInputs] in
                for entry in batch {
                    group.addTask { await loadInputs(entry, usdToCad: usdToCad, refresh: refresh) }
                }
                var out: [MagicInputs] = []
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

        let ranking = MagicFormula.rank(inputs)
        // Clear out anything else the app has stopped using.
        _ = DataCache.shared.purge(olderThan: 7 * 24 * 60 * 60)
        // A run that loads or ranks too few names is shown with its exclusion reasons, but not saved. Saving it would replace
        // the day's good ranking, and the held-name top third the alerts compare against.
        guard MagicFormula.isUsable(ranking),
              RankingTracking.isComplete(loaded: inputs.map { $0.statementsAvailable && $0.price != nil }, usdToCad: usdToCad) else { return ranking }
        DataCache.shared.save(ranking, key: cacheKey)
        // The first run of each month is that month's cohort, followed forward by the track record.
        RankingHistoryStore.shared.recordIfNeeded(
            source: "magic", names: ranking.rows.map { TrackedName(symbol: $0.symbol, rank: $0.rank) })
        // The held-name alerts compare against this saved top third, which doesn't expire with the cache.
        let cutoff = ranking.rows.count / 3
        HeldWatchStore.shared.saveRanking(SavedRanking(
            date: Date(),
            methodologyVersion: RankingTracking.methodologyVersion,
            rankedSymbols: ranking.rows.map { $0.symbol },
            topThirdSymbols: ranking.rows.filter { $0.rank <= cutoff }.map { $0.symbol }))
        return ranking
    }

    /// Fetches one name's statements and price, then builds its inputs.
    /// `withoutOneOffs` is for the overall ranking. The Magic Formula itself keeps reported income.
    static func loadInputs(_ entry: TSXCatalog.Entry, usdToCad: Double?, refresh: Bool, withoutOneOffs: Bool = false) async -> MagicInputs {
        let symbol = entry.symbol
        let series = await YahooService.shared.fetchAnnualSeries(symbol: symbol)
        let quote = await UniverseChart.load(symbol: symbol, refresh: refresh)?.quote
        let year = series.flatMap { AnnualYears.build($0, maxYears: 1).first }
        let latest = withoutOneOffs ? year.map { Self.withoutOneOffs($0.values) } : year?.values
        let split = AnnualYears.split(quote?.lastSplit,
                                      after: series?["annualDilutedAverageShares"]?.first?.asOfDate ?? year?.asOf)
        let statementCurrency = series?.values.compactMap { $0.first?.currency }.first
        // The latest year is the newest date any field has, so a share count dated earlier drops out of it. Use the
        // share count's own newest value then, and say so in the reason if the name is still excluded.
        var fallbackShares: Double? = nil
        var sharesDiagnosis: String? = nil
        if latest?["annualDilutedAverageShares"] == nil, !split {
            if let newest = series?["annualDilutedAverageShares"]?.first {
                fallbackShares = newest.value
                sharesDiagnosis = "newest count is dated \(newest.asOfDate)"
            } else if let outstanding = outstandingShares(latest: latest, series: series) {
                fallbackShares = outstanding
            } else {
                // Yahoo reports no share count in the statements for some names. Its market cap, divided by the
                // price, gives one, from the same quote summary the held-name checks already use.
                let marketCap = await YahooService.shared.fetchFundamentals(symbol: symbol).marketCap
                if let marketCap, let price = quote?.price, price > 0, marketCap > 0 {
                    fallbackShares = marketCap / price
                } else {
                    sharesDiagnosis = "Yahoo reports neither a diluted share count nor a market cap for this name"
                }
            }
        }
        return makeInputs(symbol: symbol, name: entry.name, latest: latest,
                          statementCurrency: statementCurrency, price: quote?.price,
                          quoteCurrency: quote?.currency, usdToCad: usdToCad,
                          fallbackShares: fallbackShares, sharesDiagnosis: sharesDiagnosis, splitSinceStatements: split)
    }

    /// A year's figures with one-off gains and charges taken out of pre-tax income. Yahoo leaves the field out when
    /// there were none.
    static func withoutOneOffs(_ values: [String: Double]) -> [String: Double] {
        var out = values
        if let pretax = values["annualPretaxIncome"], let items = values["annualTotalUnusualItems"] {
            out["annualPretaxIncome"] = pretax - items
        }
        return out
    }

    /// Shares outstanding at the latest year, for names that report no diluted average. Some names report only this, and
    /// it's close enough for market value. The latest year is preferred, so it matches the year's other figures.
    static func outstandingShares(latest: [String: Double]?, series: [String: [AnnualPoint]]?) -> Double? {
        latest?["annualOrdinarySharesNumber"] ?? series?["annualOrdinarySharesNumber"]?.first?.value
    }

    /// Builds one name's Magic Formula inputs from plain values, with no network access. Monetary
    /// amounts are converted into the price currency; share counts are counts, so they aren't.
    /// When the conversion isn't supported, the statement currency is kept, and the ranker excludes the name.
    public static func makeInputs(symbol: String, name: String, latest: [String: Double]?,
                                  statementCurrency: String?, price: Double?, quoteCurrency: String?,
                                  usdToCad: Double?, fallbackShares: Double? = nil,
                                  sharesDiagnosis: String? = nil, splitSinceStatements: Bool = false) -> MagicInputs {
        guard let latest else {
            return MagicInputs(symbol: symbol, name: name, statementsAvailable: false,
                               price: price, dilutedShares: nil, ebit: nil, totalDebt: nil,
                               cash: nil, currentAssets: nil, currentLiabilities: nil,
                               currentDebt: nil, netPPE: nil, quoteCurrency: quoteCurrency)
        }

        let conversion = Currency.conversion(from: statementCurrency, to: quoteCurrency, usdToCad: usdToCad)
        let factor = conversion.factor
        func scaled(_ key: String) -> Double? {
            latest[key].map { $0 * factor }
        }

        let estimate = EBIT.estimate(
            pretax: scaled("annualPretaxIncome"),
            interestExpense: scaled("annualInterestExpense"),
            interestExpenseNonOperating: scaled("annualInterestExpenseNonOperating"),
            interestIncome: scaled("annualInterestIncome"),
            netNonOperatingInterest: scaled("annualNetNonOperatingInterestIncomeExpense"))

        return MagicInputs(
            symbol: symbol,
            name: name,
            statementsAvailable: true,
            price: price,
            dilutedShares: splitSinceStatements ? nil : latest["annualDilutedAverageShares"] ?? fallbackShares,
            ebit: estimate?.ebit,
            totalDebt: scaled("annualTotalDebt"),
            cash: scaled("annualCashCashEquivalentsAndShortTermInvestments"),
            currentAssets: scaled("annualCurrentAssets"),
            currentLiabilities: scaled("annualCurrentLiabilities"),
            currentDebt: scaled("annualCurrentDebtAndCapitalLeaseObligation"),
            netPPE: scaled("annualNetPPE"),
            // If conversion wasn't possible, the currencies stay different and the ranker excludes the name.
            statementCurrency: conversion.converted ? quoteCurrency : statementCurrency,
            quoteCurrency: quoteCurrency,
            otherIncome: scaled("annualOtherIncomeExpense"),
            ebitEstimated: estimate?.estimated ?? false,
            sharesDiagnosis: splitSinceStatements ? AnnualYears.splitNote : sharesDiagnosis
        )
    }
}
