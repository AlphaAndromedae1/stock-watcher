import Foundation

/// Ranks the whole TSX catalog on the four ideas, on the phone. It reuses the other rankings' inputs and cached
/// downloads, and leaves their saved results alone. The finished ranking is cached for a day.
public enum OverallRunner {
    public static let cacheKey = "overall.ranking.v2"
    public static let cacheTTL: TimeInterval = 24 * 60 * 60

    public static func cachedRanking() -> OverallRanking? {
        let cache = DataCache.shared
        guard let age = cache.age(key: cacheKey), age < cacheTTL else { return nil }
        return cache.load(OverallRanking.self, key: cacheKey)
    }

    /// `refresh` ignores cached prices, as "Run again" does.
    public static func run(progress: @Sendable (Double) -> Void, refresh: Bool = false) async -> OverallRanking {
        let universe = TSXCatalog.all
        let usdToCad = await BankOfCanadaFX.latest()?.usdToCad
        var inputs: [OverallInputs] = []
        // Four at a time with a short pause, like the other rankings, so Yahoo isn't hit in bursts.
        for start in stride(from: 0, to: universe.count, by: 4) {
            if start > 0 { try? await Task.sleep(nanoseconds: 300_000_000) }
            let batch = universe[start..<min(start + 4, universe.count)]
            inputs += await withTaskGroup(of: OverallInputs.self) { group -> [OverallInputs] in
                for entry in batch {
                    group.addTask { await loadInputs(entry, usdToCad: usdToCad, refresh: refresh) }
                }
                var out: [OverallInputs] = []
                for await item in group { out.append(item) }
                return out
            }
            progress(Double(min(start + 4, universe.count)) / Double(universe.count))
        }
        let ranking = OverallScreen.rank(inputs)
        // A run with too much missing isn't saved, so it can't replace the day's good one.
        guard ranking.isComplete, usdToCad != nil else { return ranking }
        DataCache.shared.save(ranking, key: cacheKey)
        // The first run of each month is that month's cohort, followed forward by the track record.
        RankingHistoryStore.shared.recordIfNeeded(
            source: "overall", names: ranking.rows.enumerated().map { TrackedName(symbol: $1.symbol, rank: $0 + 1) })
        return ranking
    }

    private static func loadInputs(_ entry: TSXCatalog.Entry, usdToCad: Double?, refresh: Bool) async -> OverallInputs {
        // Loaded first, so the two calls below share this one fresh chart.
        let chart = await UniverseChart.load(symbol: entry.symbol, refresh: refresh)
        let candles = chart?.candles ?? []
        // The same finished daily bars as Strongest trends, so both show the same rating.
        let finished = SessionGuard.finished(candles, now: Date())
        let rating = finished.count >= TechnicalAnalyzer.minimumBars ? TechnicalAnalyzer.analyze(finished).summaryAverage : nil
        let factors = await FactorUniverseRunner.loadInputs(entry, usdToCad: usdToCad, refresh: false)
        let year = await YahooService.shared.fetchAnnualSeries(symbol: entry.symbol)
            .flatMap { AnnualYears.build($0, maxYears: 1).first }
        let split = AnnualYears.split(chart?.quote.lastSplit, after: year?.asOf)
        let magic = entry.sector == "Financials" ? nil
            : await MagicFormulaRunner.loadInputs(entry, usdToCad: usdToCad, refresh: false, withoutOneOffs: true)
        return makeInputs(entry, rating: rating, factors: factors, magic: magic, latest: year?.values, split: split)
    }

    /// Sorts one stock's figures into the four ideas, with no network access. `magic` is nil for banks and insurers,
    /// which use net income and equity instead. Income leaves out one-off gains and charges for every stock.
    static func makeInputs(_ entry: TSXCatalog.Entry, rating: Double?, factors: FactorInputs, magic: MagicInputs?,
                           latest: [String: Double]? = nil, split: Bool = false) -> OverallInputs {
        let cheapness: [Double?], quality: [Double?]
        if let magic {
            let (yield, returnOnCapital) = earningsMeasures(magic)
            cheapness = [yield, factors.bookToMarket]
            quality = [returnOnCapital, factors.grossProfitability, factors.accruals.map { -$0 }]
        } else {
            let income = latest?["annualNormalizedIncome"] ?? latest?["annualNetIncome"]
            let returnOnEquity = income.flatMap { income in
                latest?["annualStockholdersEquity"].flatMap { $0 > 0 ? income / $0 : nil }
            }
            // Income ÷ equity × equity ÷ market value is income ÷ market value, already in the price's currency.
            let earningsYield = returnOnEquity.flatMap { roe in factors.bookToMarket.map { roe * $0 } }
            cheapness = [earningsYield, factors.bookToMarket]
            quality = [returnOnEquity]
        }
        return OverallInputs(symbol: entry.symbol, name: entry.name, isFinancial: magic == nil,
                             trend: [rating, factors.momentum], cheapness: cheapness, quality: quality,
                             steadiness: [factors.volatility.map { -$0 }], split: split)
    }

    /// EBIT over enterprise value, and EBIT over invested capital. Each is left out only when its own figures can't be
    /// trusted, by the Magic Formula's rules. A loss takes last place on both, so it can't be skipped over.
    private static func earningsMeasures(_ magic: MagicInputs) -> (yield: Double?, returnOnCapital: Double?) {
        guard let ebit = magic.ebit else { return (nil, nil) }
        guard ebit > 0 else { return (-.infinity, -.infinity) }
        if let statements = magic.statementCurrency, let quote = magic.quoteCurrency, statements != quote { return (nil, nil) }
        guard let value = magic.enterpriseValue, value > 0 else { return (nil, nil) }
        var returnOnCapital: Double?
        if MagicFormula.manualExclusions[magic.symbol] == nil, let capital = magic.investedCapital, capital >= 0.01 * value, capital > 0 {
            returnOnCapital = ebit / capital
        }
        return (ebit / value, returnOnCapital)
    }
}
