import Foundation
import Combine
import WidgetKit

@MainActor
final class StockDetailViewModel: ObservableObject {
    let symbol: String
    let name: String

    @Published var quote: Quote?
    @Published var chartCandles: [Candle] = []
    /// The range `chartCandles` covers, which trails `range` while new ones load.
    @Published private(set) var loadedRange: ChartRange?
    /// The close before that range, adjusted for splits. Nil while the candles are a saved copy.
    private(set) var closeBeforeRange: Double?
    @Published var rating: TechnicalRating?
    /// The direction over weeks and over months, from the same finished sessions as the rating.
    @Published private(set) var shortTrend: ChartSignal.Bias?
    @Published private(set) var longTrend: ChartSignal.Bias?
    @Published var fundamentals = Fundamentals()
    @Published var fundamentalChecks: [FundamentalAnalyzer.Check] = []
    @Published var healthScore: Int?
    @Published var profile: StockProfile?
    /// True for ETFs, funds and other listings without company statements. Those have no fundamentals to score.
    var hasNoCompanyFundamentals: Bool {
        guard let type = profile?.quoteType?.uppercased() else { return false }
        return type != "EQUITY"
    }

    /// Earnings history is company data too, so ETFs and funds skip that request as well.
    private func earningsIfCompany(symbol: String) async -> EarningsHistory? {
        if hasNoCompanyFundamentals { return nil }
        return await service.fetchEarnings(symbol: symbol)
    }
    @Published var earnings: EarningsHistory?
    @Published var relativeStrength: RelativeStrength?
    @Published var chartSignals: [ChartSignal] = []
    @Published private(set) var trendChanges: TrendChanges?
    @Published var quant: QuantSnapshot?
    @Published var piotroski: PiotroskiScore?
    /// Why there is no Piotroski score (not applicable, unavailable, or not enough history).
    @Published var piotroskiNote: String?
    @Published var altman: AltmanScore?
    /// Why there is no Altman score (not applicable, unavailable, or no EBIT).
    @Published var altmanNote: String?
    @Published var cashYields: CashYields?
    /// Why there are no cash yields (not applicable, or a missing price, share count or statement).
    @Published var cashYieldNote: String?
    @Published var factors: FactorProfile?
    /// Why there is no factor profile (not applicable, or statements unavailable).
    @Published var factorsNote: String?
    @Published var composite: CompositeEvaluator.Result?
    @Published var range: ChartRange = .oneYear

    @Published var isLoadingChart = false
    @Published var isLoadingRating = false
    @Published var errorMessage: String?
    /// Every account's row for this stock. The same stock can be held in more than one account.
    @Published private(set) var rows: [Holding] = []
    /// The stock's positions added together, for the summary figures.
    var holding: Holding? { HoldingsStore.combined(rows)[symbol] }
    @Published var scoreHistory: [ScoreSample] = []
    @Published var news: [NewsItem] = []
    /// True once Yahoo has answered, so an empty list can say so rather than hide the card.
    @Published var newsLoaded = false
    @Published var sim: MonteCarloResult?
    @Published var simHorizon: Int = 63      // 21=1M, 63=3M, 252=1Y

    @Published private(set) var ratingCandles: [Candle] = []

    /// True for the ranges whose RSI and MACD come from the daily history: 5D, 1M, 6M and 1Y.
    var usesDailyIndicators: Bool {
        [ChartRange.fiveDay, .oneMonth, .sixMonth, .oneYear].contains(range)
    }

    /// The latest split in the past year, from the one-year chart. `quote` can come from a shorter chart that misses it.
    private(set) var lastSplit: Date?

    private let service = YahooService.shared

    init(symbol: String, name: String) {
        self.symbol = symbol
        self.name = name
        self.range = SettingsStore.shared.defaultRange
        self.rows = HoldingsStore.shared.holdings(symbol: symbol)
    }

    /// Saves one account's position. Moving a position to another account removes the original row, so the same
    /// position is never counted twice. The editor blocks saving into an account that already has a row.
    func saveHolding(shares: Double, costBasis: Double, account: TaxAccount?, replacing original: Holding?) {
        if let original, original.account != account {
            HoldingsStore.shared.remove(symbol: symbol, account: original.account)
        }
        if shares > 0 {
            HoldingsStore.shared.save(Holding(symbol: symbol, shares: shares, costBasis: costBasis, account: account))
        } else {
            HoldingsStore.shared.remove(symbol: symbol, account: account)
        }
        rows = HoldingsStore.shared.holdings(symbol: symbol)
    }

    /// Removes one account's position.
    func removeHolding(_ row: Holding) {
        HoldingsStore.shared.remove(symbol: symbol, account: row.account)
        rows = HoldingsStore.shared.holdings(symbol: symbol)
    }

    private func candleCacheKey(_ range: ChartRange) -> String {
        "candles.\(symbol).\(range.rawValue)"
    }

    func loadAll() async {
        async let chart: Void = loadChart()
        async let analysis: Void = loadRatingAndFundamentals()
        async let newsLoad: Void = loadNews()
        await chart
        await analysis
        await newsLoad
    }

    func loadNews() async {
        guard let items = await NewsService.shared.fetch(symbol: symbol) else { return }
        news = NewsFilter.pick(items, symbol: symbol,
                               name: TSXCatalog.name(for: symbol) ?? quote?.shortName ?? name)
        newsLoaded = true
    }

    func setRange(_ newRange: ChartRange) {
        guard newRange != range else { return }
        range = newRange
        Task { await loadChart() }
    }

    func loadChart() async {
        let range = range
        isLoadingChart = true
        defer { if range == self.range { isLoadingChart = false } }
        // Show cached candles instantly (also offline) while fresh data loads.
        if chartCandles.isEmpty,
           let cached = DataCache.shared.load([Candle].self, key: candleCacheKey(range)) {
            closeBeforeRange = nil
            chartCandles = cached
            loadedRange = range
        }
        do {
            let (candles, meta) = try await service.fetchCandles(symbol: symbol, range: range)
            // Another range was picked while this one loaded.
            guard range == self.range else { return }
            closeBeforeRange = meta.chartPreviousClose
            chartCandles = candles
            loadedRange = range
            // The five-year chart has weekly bars, which can't give the prior day's close. The rating's daily bars do,
            // so its quote is kept, or replaces this one when it arrives.
            if range != .fiveYear || quote == nil { quote = YahooService.quote(from: meta, fallbackSymbol: symbol, candles: candles) }
            errorMessage = nil
            if !candles.isEmpty {
                DataCache.shared.save(candles, key: candleCacheKey(range))
            }
        } catch {
            if chartCandles.isEmpty {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func loadRatingAndFundamentals() async {
        isLoadingRating = true
        defer { isLoadingRating = false }
        do {
            // Ratings always use ~1 year of daily bars so long MAs are defined.
            let (candles, meta) = try await service.fetchCandles(symbol: symbol, range: .oneYear)
            // Only the rating and the chart signals use finished sessions. The outcomes, quant metrics, relative strength
            // and the indicator panels keep the live bar, so they agree with the live price shown in the header.
            let finished = SessionGuard.finished(candles, now: Date())
            rating = finished.count >= TechnicalAnalyzer.minimumBars ? TechnicalAnalyzer.analyze(finished) : nil
            shortTrend = ChartSignalScanner.trend(finished.closes, fast: 10, slow: 20)
            longTrend = ChartSignalScanner.trend(finished.closes, fast: 50, slow: 200)
            ratingCandles = candles
            lastSplit = meta.lastSplit.map { Date(timeIntervalSince1970: $0) }
            chartSignals = ChartSignalScanner.scan(finished)
            Task { trendChanges = await Task.detached { TrendChanges.scan(finished) }.value }
            if quote == nil || range == .fiveYear {
                quote = YahooService.quote(from: meta, fallbackSymbol: symbol, candles: candles)
            }
        } catch {
            if errorMessage == nil {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }

        // Best-effort company data: the profile, fundamentals, earnings, and the benchmark series for relative
        // strength. The profile comes first, because ETFs and funds have no company statements. Asking for their
        // fundamentals only returns a 404, so that request is skipped for them. The rest run concurrently.
        let bench = YahooService.benchmark(for: symbol)
        let peerInfo = QuantMetrics.peers(for: symbol)
        profile = await service.fetchProfile(symbol: symbol)
        async let earningsTask = earningsIfCompany(symbol: symbol)
        async let indexTask = service.fetchCandles(symbol: bench.symbol, range: .oneYear)

        let f: Fundamentals
        if hasNoCompanyFundamentals {
            f = await service.fetchFundamentals(symbol: symbol, modules: YahooService.fundModules)
        } else {
            f = await service.fetchFundamentals(symbol: symbol)
        }
        fundamentals = f
        earnings = await earningsTask

        let index = try? await indexTask

        // Relative strength vs the market benchmark (informational only). Reuses
        // the year of daily bars already fetched for the rating.
        if !ratingCandles.isEmpty, let idx = index {
            relativeStrength = RelativeStrengthAnalyzer.compute(
                stock: ratingCandles, index: idx.candles, benchmarkName: bench.name)
        }

        // Tier-1 quant checks. Graham and sector P/E apply only to a confirmed
        // operating company, so peer lookups run only in that case. They start
        // after the main batch above and are cached for 24 hours.
        let isOperatingCompany = profile?.quoteType?.uppercased() == "EQUITY"
        var peerPEs: [Double] = []
        if isOperatingCompany, let info = peerInfo {
            let peerMap = await service.fetchPeerTrailingPEs(symbols: info.symbols)
            peerPEs = Array(peerMap.values)
        }
        let settings = SettingsStore.shared
        let markedForeign = settings.foreignMarks[settings.tickerLinks[symbol] ?? symbol]
        quant = QuantMetrics.snapshot(
            symbol: symbol,
            candles: ratingCandles,
            benchmark: index?.candles,
            price: quote?.price ?? ratingCandles.last?.close,
            trailingPE: f.trailingPE,
            priceToBook: f.priceToBook,
            dividendYield: f.dividendYield,
            isOperatingCompany: isOperatingCompany,
            isFund: profile?.isFund ?? false,
            sectorName: peerInfo?.group,
            peerPEs: peerPEs,
            account: SettingsStore.shared.taxAccount,
            markedForeign: markedForeign, country: profile?.country)

        // The fundamentals checks compare the P/E with the peer median, so they wait for the peer lookup.
        // Company checks and the health score don't apply to a fund. Its dividend fields are shown, not scored.
        let peerMedianPE = quant?.sector?.peerMedianPE
        let scorable = hasNoCompanyFundamentals ? Fundamentals() : FundamentalAnalyzer.scorable(f, symbol: symbol)
        fundamentalChecks = FundamentalAnalyzer.evaluate(scorable, peerMedianPE: peerMedianPE)
        healthScore = FundamentalAnalyzer.healthScore(scorable, peerMedianPE: peerMedianPE)

        // Balance-sheet scores (informational). Piotroski and Altman apply only to a
        // confirmed operating company outside financials.
        if let note = balanceSheetScoreNote {
            piotroski = nil
            altman = nil
            piotroskiNote = note
            altmanNote = note
            cashYields = nil
            cashYieldNote = note
            factors = nil
            factorsNote = note
        } else if let series = await service.fetchAnnualSeries(symbol: symbol) {
            let years = AnnualYears.build(series)
            piotroski = Piotroski.score(years)
            let exclusion = Altman.exclusion(sector: profile?.sector, industry: profile?.industry)
            altman = exclusion == nil ? Altman.zScore(years) : nil
            piotroskiNote = piotroski == nil ? "Not enough annual history to score." : nil
            altmanNote = exclusion ?? (altman == nil
                ? "This company doesn't report the pre-tax income and interest expense needed for EBIT in the latest year."
                : nil)
            // Convert statement amounts once, and share the result between the cash yields and factors.
            let conversion = await statementFactor(series: series)
            let cash = cashYieldsFor(series: series, conversion: conversion)
            cashYields = cash.yields
            cashYieldNote = cash.note
            factors = factorProfileFor(series: series, conversion: conversion)
            factorsNote = factors == nil ? "Annual statements are unavailable right now." : nil
        } else {
            piotroski = nil
            altman = nil
            piotroskiNote = "Annual statements are unavailable right now."
            altmanNote = piotroskiNote
            cashYields = nil
            cashYieldNote = piotroskiNote
            factors = nil
            factorsNote = piotroskiNote
        }

        // Custom Stock Watcher Score blends everything we have (user-tunable weights).
        composite = CompositeEvaluator.evaluate(technical: rating, fundamentals: scorable,
                                                quote: quote,
                                                weights: SettingsStore.shared.weights,
                                                peerMedianPE: peerMedianPE)

        // Only a score that includes fundamentals is recorded: the history and the widgets both use it. Without
        // fundamentals, any saved full score is removed, so a widget never shows a number the app has stopped
        // producing. The widgets reload only when the saved value changes.
        if let c = composite {
            let previous = FullScoreStore.shared.latest(symbol: symbol)?.score
            if c.components.contains(where: { $0.label == "Fundamentals" }) {
                ScoreHistoryStore.shared.record(symbol: symbol, score: c.score)
                FullScoreStore.shared.save(symbol: symbol, score: c.score, band: c.band)
                if previous != c.score { WidgetCenter.shared.reloadAllTimelines() }
            } else if previous != nil {
                FullScoreStore.shared.remove(symbol: symbol)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        // Only full scores are recorded, so the trend is for names with fundamentals. A fund's older entries were built
        // with company data it doesn't have, so they're dropped rather than shown.
        if hasNoCompanyFundamentals {
            ScoreHistoryStore.shared.clear(symbol: symbol)
            scoreHistory = []
        } else {
            scoreHistory = ScoreHistoryStore.shared.history(symbol: symbol)
        }

        await runSim()
    }

    /// Free cash flow yield and shareholder yield for the latest year. Statement amounts are
    /// converted into the price currency when the company reports in another currency, and the
    /// yields are skipped when that conversion isn't supported.
    private func cashYieldsFor(series: [String: [AnnualPoint]],
                               conversion: (factor: Double?, note: String?)) -> (yields: CashYields?, note: String?) {
        guard let price = quote?.price, price > 0 else {
            return (nil, "The current price is unavailable, so yields can't be calculated.")
        }
        guard let year = AnnualYears.build(series, maxYears: 1).first else {
            return (nil, "Annual statements are unavailable right now.")
        }
        guard !AnnualYears.split(lastSplit, after: year.asOf) else {
            return (nil, "Not shown, because \(AnnualYears.splitNote). They return with the next annual statements.")
        }
        guard let factor = conversion.factor else {
            return (nil, conversion.note)
        }

        let yields = CashYieldCalculator.compute(
            price: price,
            dilutedShares: year.values["annualDilutedAverageShares"] ?? year.values["annualOrdinarySharesNumber"],
            freeCashFlow: year.values["annualFreeCashFlow"].map { $0 * factor },
            dividendsPaid: year.values["annualCashDividendsPaid"].map { $0 * factor },
            buybacks: year.values["annualRepurchaseOfCapitalStock"].map { $0 * factor },
            latestYear: year.asOf,
            currency: quote?.currency)
        guard yields != nil else {
            return (nil, "The share count is unavailable, so yields can't be calculated.")
        }
        return (yields, nil)
    }

    /// Multiplier that turns statement amounts into the price currency. The note explains why
    /// conversion isn't possible, which happens only for currency pairs the app doesn't convert.
    private func statementFactor(series: [String: [AnnualPoint]]) async -> (factor: Double?, note: String?) {
        let statementCurrency = series.values.compactMap { $0.first?.currency }.first
        let quoteCurrency = quote?.currency
        guard statementCurrency != nil, quoteCurrency != nil, statementCurrency != quoteCurrency else {
            return (1, nil)
        }
        let usdToCad = await BankOfCanadaFX.latest()?.usdToCad
        let conversion = Currency.conversion(from: statementCurrency, to: quoteCurrency, usdToCad: usdToCad)
        guard conversion.converted else {
            return (nil, "Reports in \(statementCurrency ?? "") and trades in \(quoteCurrency ?? ""), and that conversion isn't supported.")
        }
        return (conversion.factor, nil)
    }

    /// Value, profitability and accrual ratios for the latest year. Book equity is converted into
    /// the price currency for the value ratio. The other two are ratios within one currency.
    private func factorProfileFor(series: [String: [AnnualPoint]],
                                  conversion: (factor: Double?, note: String?)) -> FactorProfile? {
        let years = AnnualYears.build(series, maxYears: 2)
        guard let t = years.first else { return nil }
        let prior: AnnualYear? = years.count > 1 ? years[1] : nil

        var marketCap: Double? = nil
        if let price = quote?.price, price > 0, !AnnualYears.split(lastSplit, after: t.asOf),
           let shares = t.values["annualDilutedAverageShares"] ?? t.values["annualOrdinarySharesNumber"], shares > 0 {
            marketCap = price * shares
        }
        var equity: Double? = nil
        if let factor = conversion.factor, let value = t.values["annualStockholdersEquity"] {
            equity = value * factor
        }

        return FactorProfile(
            bookToMarket: Factors.bookToMarket(equity: equity, marketCap: marketCap),
            grossProfitability: Factors.grossProfitability(grossProfit: t.values["annualGrossProfit"],
                                                           totalAssets: t.values["annualTotalAssets"]),
            accruals: Factors.accruals(netIncome: t.values["annualNetIncome"],
                                       operatingCashFlow: t.values["annualOperatingCashFlow"],
                                       totalAssets: t.values["annualTotalAssets"],
                                       priorTotalAssets: prior?.values["annualTotalAssets"]),
            latestYear: t.asOf)
    }

    /// Why the balance-sheet scores don't apply to this stock, or nil when they do.
    private var balanceSheetScoreNote: String? {
        guard let profile else {
            return "Company profile unavailable, so applicability couldn't be checked."
        }
        if profile.quoteType?.uppercased() != "EQUITY" {
            return "Not applicable to funds or other non-company securities."
        }
        if profile.sector == "Financial Services" {
            return "Not applicable to banks and insurers. Their leverage and liquidity don't read like an operating company's."
        }
        return nil
    }

    /// Counts simulation runs. Only the newest run may set `sim`, so a slower run for an earlier horizon or an
    /// earlier trade plan can't overwrite the newer result.
    private var simRun = 0

    func setSimHorizon(_ days: Int) {
        guard days != simHorizon else { return }
        simHorizon = days
        Task { await runSim() }
    }

    func runSim() async {
        guard !ratingCandles.isEmpty else { return }
        simRun += 1
        let run = simRun
        let candles = ratingCandles
        let horizon = simHorizon
        let plan = TradePlanStore.shared.plan(for: symbol)
        let result = await Task.detached(priority: .userInitiated) {
            MonteCarlo.simulate(candles: candles, horizonDays: horizon,
                                target: plan?.target, stop: plan?.stop)
        }.value
        guard run == simRun else { return }
        sim = result
    }
}
