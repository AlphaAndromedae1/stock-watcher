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
    /// Why the list is missing, old or incomplete. A failed load must not read as "nothing is rated a buy".
    @Published var loadProblem: String?

    private enum Evaluation: Sendable {
        case rated(Idea), tooNew, failed
    }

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
        loadProblem = nil
        // With nothing loaded, opening the tab again tries again.
        defer { isLoading = false; hasLoaded = !ideas.isEmpty }

        // Each part shows as soon as it arrives, and a part that fails keeps what it had.
        async let moodDone: Void = refreshMood()
        async let overviewDone: Void = refreshOverview()
        await scan()
        _ = await (moodDone, overviewDone)
    }

    private func refreshMood() async {
        if let fresh = await StockMood.load() { mood = fresh }
    }

    private func refreshOverview() async {
        let fresh = await Self.loadOverview()
        let all = fresh + overview   // a gauge that failed falls back to its earlier value
        overview = (Self.overviewSymbols.map(\.symbol) + ["CAD=X"]).compactMap { id in all.first { $0.id == id } }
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
        var failed = 0
        let chunkSize = 6
        var index = 0

        while index < universe.count {
            let upper = min(index + chunkSize, universe.count)
            let chunk = Array(universe[index..<upper])
            let batch = await withTaskGroup(of: Evaluation.self) { group -> [Evaluation] in
                for entry in chunk {
                    group.addTask { await Self.evaluate(entry) }
                }
                var out: [Evaluation] = []
                for await result in group { out.append(result) }
                return out
            }
            for result in batch {
                switch result {
                case .rated(let idea): collected.append(idea)
                case .tooNew: break
                case .failed: failed += 1
                }
            }
            index = upper
            progress = Double(index) / Double(total)
        }

        guard !collected.isEmpty else {
            loadProblem = lastUpdated.map { "Couldn't refresh. This is the list from \(Fmt.time($0))." }
                ?? "Couldn't load the ratings. Check your connection, then pull to refresh."
            return
        }
        ideas = collected.sorted { $0.average > $1.average }
        lastUpdated = Date()
        if failed > 0 {
            loadProblem = "\(failed) of \(universe.count) names couldn't load, so they're missing here. Pull to refresh."
        }
    }

    /// Runs off the main actor (nonisolated, touches no isolated state).
    private nonisolated static func evaluate(_ entry: TSXCatalog.Entry) async -> Evaluation {
        // The rating and setups come from today's saved year of daily bars. The price is always a live request.
        guard let candles = await DailyBars.oneYear(symbol: entry.symbol), !candles.isEmpty,
              let quote = try? await YahooService.shared.fetchQuote(symbol: entry.symbol) else { return .failed }
        guard candles.count >= TechnicalAnalyzer.minimumBars else {
            DebugLog.shared.record(.warning, category: "ideas",
                                   "\(entry.symbol) has \(candles.count) days of history, so it isn't rated")
            return .tooNew
        }
        let rating = TechnicalAnalyzer.analyze(candles)
        let setups = SetupScanner.detect(candles)
        return .rated(Idea(entry: entry, quote: quote, rating: rating, setups: setups))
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
