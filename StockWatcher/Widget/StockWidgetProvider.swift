import WidgetKit
import SwiftUI

/// One row shown in the widget.
struct WidgetRow: Identifiable, Hashable {
    let symbol: String        // display symbol, e.g. "RY"
    let fullSymbol: String    // Yahoo symbol, e.g. "RY.TO" (for deep links)
    let name: String
    let price: Double
    let changePercent: Double
    let isUp: Bool
    let hasData: Bool
    let score: Int?                       // Stock Watcher Score 0…100
    let band: CompositeEvaluator.Band?
    let spark: PriceLine
    var isTechnicalOnly: Bool = false     // the score comes from technicals alone, with no fundamentals
    var id: String { fullSymbol }
}

struct StockEntry: TimelineEntry {
    let date: Date
    let rows: [WidgetRow]
    let isPlaceholder: Bool
    let mood: MarketMood?

    static let sampleSpark = PriceLine(values: [
        36.4, 36.5, 36.45, 36.6, 36.55, 36.7, 36.72, 36.68, 36.8, 36.78, 36.9, 36.84
    ], coversDay: true)
    static let sampleGoldSpark = PriceLine(values: [
        49.9, 49.85, 49.8, 49.7, 49.75, 49.72, 49.68, 49.7, 49.73, 49.71, 49.74, 49.73
    ], coversDay: true)

    static let sample = StockEntry(
        date: Date(),
        rows: [
            WidgetRow(symbol: "XEQT", fullSymbol: "XEQT.TO", name: "iShares Core Equity ETF", price: 36.84, changePercent: 0.42, isUp: true, hasData: true, score: 68, band: .bullish, spark: sampleSpark),
            WidgetRow(symbol: "Gold 10K", fullSymbol: "GC=F", name: "Per gram · CAD", price: 49.73, changePercent: -0.56, isUp: false, hasData: true, score: nil, band: nil, spark: sampleGoldSpark)
        ],
        isPlaceholder: true,
        mood: MarketMood(vix: 17.4, vixChangePercent: -3.1, asOf: Date()))
}

struct StockProvider: TimelineProvider {
    func placeholder(in context: Context) -> StockEntry {
        StockEntry.sample
    }

    func getSnapshot(in context: Context, completion: @escaping (StockEntry) -> Void) {
        if context.isPreview {
            completion(.sample)
            return
        }
        Task { completion(await Self.loadEntry(limit: maxItems(for: context.family))) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StockEntry>) -> Void) {
        Task {
            let entry = await Self.loadEntry(limit: maxItems(for: context.family))
            // Refresh ~every 30 min during TSX hours; otherwise park the next
            // wake-up at the following session's open so we don't poll overnight.
            // A row that didn't load is tried again in 30 minutes, not left blank until then.
            let next = entry.rows.allSatisfy(\.hasData) ? MarketHours.nextWidgetRefresh(intervalMinutes: 30)
                                                        : Date(timeIntervalSinceNow: 30 * 60)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private func maxItems(for family: WidgetFamily) -> Int {
        switch family {
        case .systemSmall: return 2
        case .systemMedium: return 3
        case .systemLarge: return 6
        case .accessoryRectangular: return 2
        default: return 3
        }
    }

    static func loadMood() async -> MarketMood? {
        guard let vix = await CboeVIX.latest() else { return nil }
        return MarketMood(vix: vix.price, vixChangePercent: vix.changePercent,
                          asOf: Date(), vixDate: vix.date)
    }

    /// Gold futures bars: the latest session's intraday bars when there are some. On a weekend, or any other time gold
    /// isn't trading, the intraday request is empty, so the last five days' bars are used instead. Yahoo can have no
    /// intraday futures bars at all, as after the close on New Year's Eve, so daily bars are the last resort.
    private static func goldSeries() async -> (candles: [Candle], meta: ChartResponse.Meta)? {
        let intraday = try? await YahooService.shared.fetchCandles(symbol: "GC=F", range: .oneDay)
        return await FirstWithData.pick(intraday, hasData: { !$0.candles.isEmpty }, fallback: {
            let fiveDay = try? await YahooService.shared.fetchCandles(symbol: "GC=F", range: .fiveDay)
            return await FirstWithData.pick(fiveDay, hasData: { !$0.candles.isEmpty }, fallback: {
                try? await YahooService.shared.fetchCandles(symbol: "GC=F", range: .oneMonth)
            })
        })
    }

    /// 10-karat gold price per gram in CAD, from gold futures × USD/CAD.
    /// Uses an intraday series so the % is the day's move and we get a sparkline.
    /// Without a price the row stays and shows a dash, so a failed load is visible.
    static func loadGoldRow() async -> WidgetRow {
        await pricedGoldRow() ?? WidgetRow(symbol: "Gold 10K", fullSymbol: "GC=F", name: "Price didn't load", price: 0,
                                           changePercent: 0, isUp: true, hasData: false, score: nil, band: nil, spark: PriceLine(values: [], coversDay: true))
    }

    private static func pricedGoldRow() async -> WidgetRow? {
        async let goldTask = goldSeries()
        async let fxTask = BankOfCanadaFX.latest()     // CAD per USD, Bank of Canada
        guard let goldRes = await goldTask, !goldRes.candles.isEmpty,
              let usdToCad = await fxTask?.usdToCad, usdToCad > 0 else { return nil }
        let goldQuote = YahooService.quote(from: goldRes.meta, fallbackSymbol: "GC=F", candles: goldRes.candles)  // USD/troy oz
        guard goldQuote.price > 0 else { return nil }

        let gramsPerTroyOz = 31.1035
        func perGram10K(_ usdPerOz: Double) -> Double {
            usdPerOz / gramsPerTroyOz * usdToCad * (10.0 / 24.0)   // 10K purity, CAD
        }
        let value = perGram10K(goldQuote.price)
        var spark = PriceLine(candles: goldRes.candles, quote: goldQuote)
        spark.values = spark.values.map(perGram10K)
        // Gold trades around the clock. When the bars aren't from today, the row says it's the last session.
        let isLatest = goldRes.candles.last.map { Calendar.current.isDateInToday($0.date) } ?? false
        let name = isLatest ? "Per gram · CAD" : "Per gram · CAD · last session"
        return WidgetRow(symbol: "Gold 10K", fullSymbol: "GC=F", name: name,
                         price: value, changePercent: goldQuote.changePercent, isUp: goldQuote.isUp,
                         hasData: true, score: nil, band: nil, spark: spark)
    }

    static func loadEntry(limit: Int) async -> StockEntry {
        async let moodTask = loadMood()
        async let goldTask = loadGoldRow()

        // Reserve one slot for the gold row.
        let stockLimit = max(limit - 1, 1)
        // For now the widget shows two fixed holdings, XEQT and gold, whatever the watchlist holds.
        let items = Array([WatchItem(symbol: "XEQT.TO", name: "iShares Core Equity ETF")].prefix(stockLimit))
        guard !items.isEmpty else {
            return StockEntry(date: Date(), rows: [await goldTask], isPlaceholder: false, mood: await moodTask)
        }

        // Fetch each symbol's year of daily data concurrently; derive the live
        // quote and the Stock Watcher Score (technical-based in the widget so it
        // stays fast and reliable — fundamentals are best-effort in the app).
        let rowsBySymbol = await withTaskGroup(of: (String, WidgetRow).self) { group -> [String: WidgetRow] in
            for item in items {
                group.addTask {
                    let display = item.symbol
                        .replacingOccurrences(of: ".TO", with: "")
                        .replacingOccurrences(of: ".V", with: "")
                    let niceName = TSXCatalog.name(for: item.symbol) ?? item.name

                    // Intraday (today) → true daily % + sparkline; one year → score.
                    async let intradayTask = YahooService.shared.fetchCandles(symbol: item.symbol, range: .oneDay)
                    let intraday = try? await intradayTask
                    let yearCandles = await DailyBars.oneYear(symbol: item.symbol) ?? []

                    guard !yearCandles.isEmpty else {
                        return (item.symbol, WidgetRow(symbol: display, fullSymbol: item.symbol, name: niceName, price: 0,
                                                       changePercent: 0, isUp: true, hasData: false,
                                                       score: nil, band: nil, spark: PriceLine(values: [], coversDay: true)))
                    }

                    // Prefer the intraday meta for the live quote (daily change);
                    // fall back to the yearly meta if intraday is unavailable.
                    let quote: Quote
                    let spark: PriceLine
                    if let intraday, !intraday.candles.isEmpty {
                        quote = YahooService.quote(from: intraday.meta, fallbackSymbol: item.symbol, candles: intraday.candles)
                        spark = PriceLine(candles: intraday.candles, quote: quote)
                    } else {
                        // Market closed: the last session's close is the price, and the day before it is the reference.
                        quote = YahooService.lastSessionQuote(symbol: item.symbol, candles: yearCandles)
                        spark = PriceLine(candles: yearCandles, quote: quote)
                    }

                    let rating = TechnicalAnalyzer.analyze(yearCandles)
                    let composite = CompositeEvaluator.evaluate(technical: rating,
                                                                fundamentals: Fundamentals(),
                                                                quote: quote)
                    let resolved = WidgetScore.resolve(technicalOnly: composite,
                                                       saved: FullScoreStore.shared.latest(symbol: item.symbol))
                    return (item.symbol, WidgetRow(symbol: display, fullSymbol: item.symbol, name: niceName, price: quote.price,
                                                   changePercent: quote.changePercent, isUp: quote.isUp,
                                                   hasData: true, score: resolved?.score, band: resolved?.band,
                                                   spark: spark, isTechnicalOnly: resolved?.isTechnicalOnly ?? false))
                }
            }
            var dict: [String: WidgetRow] = [:]
            for await (symbol, row) in group { dict[symbol] = row }
            return dict
        }

        var rows = items.compactMap { rowsBySymbol[$0.symbol] }
        rows.append(await goldTask)
        return StockEntry(date: Date(), rows: rows, isPlaceholder: false, mood: await moodTask)
    }
}
