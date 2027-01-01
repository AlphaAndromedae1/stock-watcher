import Foundation

/// Ranks the whole TSX catalog on the four ideas, on the phone. It reuses the other rankings' inputs and cached
/// downloads, and leaves their saved results alone. The finished ranking is cached for a day.
public enum OverallRunner {
    public static let cacheKey = "overall.ranking.v1"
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
        if ranking.isComplete { DataCache.shared.save(ranking, key: cacheKey) }
        return ranking
    }

    private static func loadInputs(_ entry: TSXCatalog.Entry, usdToCad: Double?, refresh: Bool) async -> OverallInputs {
        // Loaded first, so the two calls below share this one fresh chart.
        let candles = await UniverseChart.load(symbol: entry.symbol, refresh: refresh)?.candles ?? []
        // The same finished daily bars as Strongest trends, so both show the same rating.
        let finished = SessionGuard.finished(candles, now: Date())
        let rating = finished.count >= TechnicalAnalyzer.minimumBars ? TechnicalAnalyzer.analyze(finished).summaryAverage : nil
        let factors = await FactorUniverseRunner.loadInputs(entry, usdToCad: usdToCad, refresh: false)
        if entry.sector == "Financials" {
            let latest = await YahooService.shared.fetchAnnualSeries(symbol: entry.symbol)
                .flatMap { AnnualYears.build($0, maxYears: 1).first?.values }
            return makeInputs(entry, rating: rating, factors: factors, magic: nil,
                              netIncome: latest?["annualNetIncome"], equity: latest?["annualStockholdersEquity"])
        }
        let magic = await MagicFormulaRunner.loadInputs(entry, usdToCad: usdToCad, refresh: false)
        return makeInputs(entry, rating: rating, factors: factors, magic: magic)
    }

    /// Sorts one stock's figures into the four ideas, with no network access. `magic` is nil for banks and insurers,
    /// which use net income and equity instead.
    static func makeInputs(_ entry: TSXCatalog.Entry, rating: Double?, factors: FactorInputs, magic: MagicInputs?,
                           netIncome: Double? = nil, equity: Double? = nil) -> OverallInputs {
        let cheapness: [Double?], quality: [Double?]
        if let magic {
            let row = MagicFormula.rank([magic]).rows.first
            // The Magic Formula leaves loss-makers out. Here a loss takes last place, so it can't be skipped over.
            let loss = (magic.ebit ?? 1) <= 0 ? -Double.infinity : nil
            cheapness = [row?.earningsYield ?? loss, factors.bookToMarket]
            quality = [row?.returnOnCapital ?? loss, factors.grossProfitability, factors.accruals.map { -$0 }]
        } else {
            let returnOnEquity = netIncome.flatMap { income in
                equity.flatMap { $0 > 0 ? income / $0 : nil }
            }
            // Income ÷ equity × equity ÷ market value is income ÷ market value, already in the price's currency.
            let earningsYield = returnOnEquity.flatMap { roe in factors.bookToMarket.map { roe * $0 } }
            cheapness = [earningsYield, factors.bookToMarket]
            quality = [returnOnEquity]
        }
        return OverallInputs(symbol: entry.symbol, name: entry.name, isFinancial: magic == nil,
                             trend: [rating, factors.momentum], cheapness: cheapness, quality: quality,
                             steadiness: [factors.volatility.map { -$0 }])
    }
}
