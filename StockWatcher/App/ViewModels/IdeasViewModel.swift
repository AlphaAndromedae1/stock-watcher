import Foundation
import Combine

/// Scans the TSX catalog's technical ratings and ranks them to surface
/// algorithmic "recommended buys", and loads the overall market mood.
@MainActor
final class IdeasViewModel: ObservableObject {

    struct Idea: Identifiable, Sendable {
        let entry: TSXCatalog.Entry
        let quote: Quote?
        let rating: TechnicalRating
        let setups: [Setup]
        var id: String { entry.symbol }
        var average: Double { rating.summaryAverage }
        var recommendation: Recommendation { rating.summary }
    }

    struct OverviewItem: Identifiable, Sendable {
        let name: String
        let quote: Quote
        /// 50/200-day cross for the stock indexes. Informational only: it never feeds a rating.
        var trend: ChartSignal? = nil
        var id: String { quote.symbol }
    }

    /// Indexes that get a 50/200-day trend line under their gauge.
    private static let trendSymbols: Set<String> = ["^GSPTSE", "^GSPC"]

    @Published var mood: MarketMood?
    @Published var overview: [OverviewItem] = []
    @Published var ideas: [Idea] = []          // sorted best-first
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var lastUpdated: Date?

    /// Macro gauges most relevant to a TSX investor.
    private static let overviewSymbols: [(name: String, symbol: String)] = [
        ("TSX", "^GSPTSE"),
        ("S&P 500", "^GSPC"),
        ("Oil WTI", "CL=F"),
        ("Gold", "GC=F")
    ]

    private let service = YahooService.shared
    private var hasLoaded = false

    /// Stocks our ranking rates as buys, best-first.
    var recommendedBuys: [Idea] {
        ideas.filter { $0.recommendation == .buy || $0.recommendation == .strongBuy }
    }

    func onAppear() {
        if !hasLoaded { Task { await refresh() } }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        progress = 0
        defer { isLoading = false; hasLoaded = true; lastUpdated = Date() }

        async let moodTask = StockMood.load()
        async let overviewTask = Self.loadOverview()
        await scan()
        mood = await moodTask
        overview = await overviewTask
    }

    nonisolated static func loadOverview() async -> [OverviewItem] {
        let items = await withTaskGroup(of: OverviewItem?.self) { group -> [OverviewItem] in
            for pair in overviewSymbols {
                group.addTask {
                    guard let q = try? await YahooService.shared.fetchQuote(symbol: pair.symbol) else { return nil }
                    var item = OverviewItem(name: pair.name, quote: q)
                    if trendSymbols.contains(pair.symbol),
                       let c = try? await YahooService.shared.fetchCandles(symbol: pair.symbol, range: .oneYear) {
                        item.trend = ChartSignalScanner.maCross(c.candles.map(\.close))
                    }
                    return item
                }
            }
            var out: [OverviewItem] = []
            for await item in group { if let item { out.append(item) } }
            return out
        }
        // Preserve the configured order. USD/CAD is the Bank of Canada's daily rate, shown last.
        var ordered = overviewSymbols.compactMap { pair in items.first { $0.quote.symbol == pair.symbol } }
        if let pair = await BankOfCanadaFX.latestPair() {
            let quote = Quote(symbol: "CAD=X", shortName: nil, currency: "CAD", price: pair.latest.usdToCad,
                              previousClose: pair.previous.usdToCad, exchange: nil, asOf: Date())
            ordered.append(OverviewItem(name: "USD/CAD", quote: quote))
        }
        return ordered
    }

    private func scan() async {
        let universe = TSXCatalog.all
        let total = max(universe.count, 1)
        var collected: [Idea] = []
        let chunkSize = 6
        var index = 0

        while index < universe.count {
            let upper = min(index + chunkSize, universe.count)
            let chunk = Array(universe[index..<upper])
            let batch = await withTaskGroup(of: Idea?.self) { group -> [Idea] in
                for entry in chunk {
                    group.addTask { await Self.evaluate(entry) }
                }
                var out: [Idea] = []
                for await result in group {
                    if let result { out.append(result) }
                }
                return out
            }
            collected.append(contentsOf: batch)
            index = upper
            progress = Double(index) / Double(total)
        }

        ideas = collected.sorted { $0.average > $1.average }
    }

    /// Runs off the main actor (nonisolated, touches no isolated state).
    private nonisolated static func evaluate(_ entry: TSXCatalog.Entry) async -> Idea? {
        // The rating and setups come from today's saved year of daily bars. The price is always a live request.
        guard let candles = await DailyBars.oneYear(symbol: entry.symbol), !candles.isEmpty,
              let quote = try? await YahooService.shared.fetchQuote(symbol: entry.symbol) else { return nil }
        guard candles.count >= TechnicalAnalyzer.minimumBars else {
            DebugLog.shared.record(.warning, category: "ideas",
                                   "\(entry.symbol) has \(candles.count) days of history, so it isn't rated")
            return nil
        }
        let rating = TechnicalAnalyzer.analyze(candles)
        let setups = SetupScanner.detect(candles)
        return Idea(entry: entry, quote: quote, rating: rating, setups: setups)
    }
}

/// Small helper to load the market mood from the two volatility indexes.
enum StockMood {
    static func load() async -> MarketMood? {
        guard let vix = await CboeVIX.latest() else { return nil }
        return MarketMood(vix: vix.price, vixChangePercent: vix.changePercent,
                          asOf: Date(), vixDate: vix.date)
    }
}
