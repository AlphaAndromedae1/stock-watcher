import Foundation
import Combine
import WidgetKit

@MainActor
final class WatchlistViewModel: ObservableObject {
    @Published var items: [WatchItem] = []
    @Published var quotes: [String: Quote] = [:]
    @Published var sparks: [String: [Double]] = [:]   // intraday closes per symbol
    @Published private(set) var holdings: [String: Holding] = [:]
    @Published var isLoading = false
    @Published var lastUpdated: Date?
    /// How many stocks the last refresh couldn't load, so any price they show is an older one.
    @Published private var missed = 0
    /// Whether the last refresh loaded nothing at all.
    @Published private var refreshFailed = false

    /// When the prices were loaded, and whether any are older. Nil before the first refresh ends.
    var updatedText: String? {
        if refreshFailed { return "Couldn't refresh · prices may be old" }
        guard let lastUpdated else { return nil }
        return "Updated \(Fmt.time(lastUpdated)) · \(missed > 0 ? "\(missed) didn't load" : "delayed")"
    }

    /// CAD per U.S. dollar, for holdings priced in U.S. dollars.
    @Published private var usdToCad: Double?

    /// Value and gain in CAD across the holdings that have a quote, on the watchlist or not. Reads the
    /// cached `holdings` snapshot (no per-render disk decode).
    var portfolio: PortfolioSummary? {
        PortfolioSummary.inCAD(holdings.values.map { holding in
            let quote = quotes[holding.symbol]
            return (holding, quote?.price, Currency.toCAD(quote?.currency, usdToCad: usdToCad))
        })
    }

    /// Refresh the holdings cache from the store (cheap; call on appear/refresh).
    func refreshHoldings() {
        // One row per stock, with the accounts added together, so the watchlist and its summary count each share once.
        holdings = HoldingsStore.combined(HoldingsStore.shared.all())
    }

    private let store = WatchlistStore.shared
    private let service = YahooService.shared

    private let cacheKey = "watchlist.quotes"

    func onAppear() {
        items = store.load()
        refreshHoldings()
        if quotes.isEmpty {
            // Show last-known quotes instantly (also works offline), then refresh.
            if let cached = DataCache.shared.load([String: Quote].self, key: cacheKey) {
                quotes = cached
            }
            Task { await refresh() }
        }
    }

    func refresh() async {
        items = store.load()
        refreshHoldings()
        let symbols = Array(Set(items.map(\.symbol) + holdings.keys))
        guard !symbols.isEmpty else { quotes = [:]; sparks = [:]; return }
        isLoading = true
        async let rate = BankOfCanadaFX.latest()

        // One intraday request per symbol gives both an accurate *daily* quote
        // and the closes for the row's sparkline (so the app matches the widget).
        let service = self.service
        let (results, failures) = await withTaskGroup(of: Result<(String, Quote, [Double])?, Error>.self) { group -> ([(String, Quote, [Double])], Int) in
            for symbol in symbols {
                group.addTask {
                    let res: (candles: [Candle], meta: ChartResponse.Meta)
                    do { res = try await service.fetchCandles(symbol: symbol, range: .oneDay) } catch { return .failure(error) }
                    guard !res.candles.isEmpty else { return .success(nil) } // no trades yet today, which isn't a failure
                    let q = YahooService.quote(from: res.meta, fallbackSymbol: symbol, candles: res.candles)
                    let spark = res.candles.map(\.close).filter { $0.isFinite }
                    return .success((symbol, q, Array(spark.suffix(60))))
                }
            }
            var out: [(String, Quote, [Double])] = []
            var failures = 0
            for await r in group {
                switch r {
                case .success(let row): if let row { out.append(row) }
                case .failure: failures += 1
                }
            }
            return (out, failures)
        }

        for (sym, q, spark) in results {
            quotes[sym] = q
            sparks[sym] = spark
        }
        if !results.isEmpty {
            DataCache.shared.save(quotes, key: cacheKey)
            lastUpdated = Date()
        }
        // A cancelled refresh didn't fail, so it leaves the line as it was.
        if !Task.isCancelled {
            missed = failures
            refreshFailed = failures == symbols.count
        }
        usdToCad = await rate?.usdToCad ?? usdToCad
        isLoading = false
    }

    func contains(_ symbol: String) -> Bool {
        items.contains { $0.symbol == symbol.uppercased() }
    }

    func add(_ item: WatchItem) {
        items = store.add(item)
        reloadWidgets()
        Task { await refresh() }
    }

    func remove(atOffsets offsets: IndexSet) {
        let symbols = offsets.map { items[$0].symbol }
        for s in symbols { items = store.remove(symbol: s) }  // its quote stays: the portfolio total may use it
        reloadWidgets()
    }

    func remove(symbol: String) {
        items = store.remove(symbol: symbol)
        reloadWidgets()
    }

    func move(from source: IndexSet, to destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
        store.save(items)
        reloadWidgets()
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
