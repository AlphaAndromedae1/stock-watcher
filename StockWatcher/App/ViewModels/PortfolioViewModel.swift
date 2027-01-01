import Foundation
import Combine

/// The portfolio's data and the checks built from it. Market data loads when the screen opens and on refresh.
/// The decision record is measured only when the user asks, since that costs a request per traded name.
@MainActor
final class PortfolioViewModel: ObservableObject {
    @Published private(set) var trades: [TradeRecord] = [] {
        didSet { recomputeTax() }
    }
    /// Read from the store, not from market data, so the holdings check works before the network load and offline.
    @Published private(set) var holdings: [Holding] = []
    @Published private(set) var snapshots: [HoldingSnapshot] = []
    @Published private(set) var isLoading = false
    @Published private(set) var decisionRows: [DecisionRow]?
    @Published private(set) var isMeasuring = false

    func onAppear() {
        trades = TradeLogStore.shared.all()
        holdings = HoldingsStore.shared.all()
    }

    /// `force` skips the hour-old price cache, for a pull to refresh. Opening the screen uses the cache.
    func refresh(force: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        holdings = HoldingsStore.shared.all()
        snapshots = await PortfolioRunner.load(holdings, refresh: force)
    }

    /// Sets one holding to the trade log's shares and average cost, or removes it when the log shows no shares. The
    /// trade log isn't changed. Called only after the user confirms. Then the market figures are reloaded, so the
    /// risk and dividend numbers match the new holding.
    func adoptLog(_ item: ReconciliationItem) async {
        guard let account = item.account,
              [.noHolding, .sharesDiffer, .noTrades].contains(item.kind) else { return }
        if item.logShares > 1e-6 {
            guard let cost = Reconciliation.averageCost(symbol: item.symbol, account: account, trades: trades) else { return }
            HoldingsStore.shared.save(Holding(symbol: item.symbol, shares: item.logShares, costBasis: cost,
                                              account: account))
        } else {
            HoldingsStore.shared.remove(symbol: item.symbol, account: account)
        }
        holdings = HoldingsStore.shared.all()
        await refresh()
    }

    func addTrade(_ trade: TradeRecord) {
        TradeLogStore.shared.add(trade)
        trades = TradeLogStore.shared.all()
        decisionRows = nil
    }

    func removeTrade(id: UUID) {
        TradeLogStore.shared.remove(id: id)
        trades = TradeLogStore.shared.all()
        decisionRows = nil
    }

    func measureDecisions() async {
        guard !isMeasuring else { return }
        isMeasuring = true
        defer { isMeasuring = false }
        // Only buys with a setup are measured, so only their symbols are fetched.
        let tagged = trades.filter { $0.isBuy && !($0.setup ?? "").isEmpty }
        decisionRows = await PortfolioRunner.decisionRecord(buys: tagged)
    }

    // MARK: Derived views

    /// Holdings compared with the trade log, one account at a time. Nothing here changes either record.
    var reconciliation: [ReconciliationItem] {
        Reconciliation.compare(holdings: holdings, trades: trades)
    }

    /// Holdings with a price and a CAD rate, the only ones the CAD totals can include.
    var priced: [HoldingSnapshot] {
        snapshots.filter { $0.price != nil && $0.fxToCAD != nil }
    }

    var hasForeignListing: Bool { priced.contains { $0.currency != "CAD" } }

    /// Holdings left out of the CAD totals, because the price or the currency rate is missing.
    var unpriced: [String] {
        snapshots.filter { $0.price == nil || $0.fxToCAD == nil }.map { $0.holding.symbol }
    }

    /// Value and gain in CAD, worked out the same way as on the Watchlist.
    var summary: PortfolioSummary? {
        PortfolioSummary.inCAD(snapshots.map { ($0.holding, $0.price, $0.fxToCAD) })
    }

    var risk: RiskSummary? {
        let positions = priced.map { item -> RiskPosition in
            let value = item.holding.shares * (item.price ?? 0) * (item.fxToCAD ?? 0)
            // A linked ticker, such as SHOP for SHOP.TO, counts as the same stock and takes its sector.
            let stock = taxSymbol(item.holding.symbol)
            return RiskPosition(symbol: item.holding.symbol, marketValueCAD: value, currency: item.currency,
                                sector: TSXCatalog.all.first { $0.symbol == stock }?.sector ?? item.sector,
                                maxDrawdown: item.maxDrawdown, stock: stock)
        }
        return PortfolioRisk.summarize(positions)
    }

    var dividends: DividendSummary {
        let positions = priced.map { item -> DividendPosition in
            let price = item.price ?? 0
            let fx = item.fxToCAD ?? 0
            return DividendPosition(symbol: item.holding.symbol, shares: item.holding.shares,
                                    marketValueCAD: item.holding.shares * price * fx,
                                    dividendRate: item.fundamentals.dividendRate ?? item.trailingDividend,
                                    dividendYield: item.dividendYield,
                                    exDividendDate: item.fundamentals.exDividendDate,
                                    currency: item.currency, fxToCAD: fx, account: item.holding.account,
                                    isFund: item.isFund, markedForeign: markedForeign(item.holding.symbol),
                                    country: item.fundamentals.country)
        }
        return DividendCalendar.summarize(positions, account: SettingsStore.shared.taxAccount)
    }

    /// Placement notes for each priced holding. Holdings without an account get a prompt only where withholding
    /// could matter.
    var placementHints: [PlacementHint] {
        priced.compactMap { item in
            PlacementHints.hint(symbol: item.holding.symbol, account: item.holding.account,
                                dividendYield: item.dividendYield,
                                marketValueCAD: item.holding.shares * (item.price ?? 0) * (item.fxToCAD ?? 0),
                                isFund: item.isFund, markedForeign: markedForeign(item.holding.symbol),
                                country: item.fundamentals.country)
        }
    }

    // MARK: Ticker links and residency

    @Published var tickerLinks = SettingsStore.shared.tickerLinks {
        didSet {
            SettingsStore.shared.tickerLinks = tickerLinks
            recomputeTax()
        }
    }
    @Published var foreignMarks = SettingsStore.shared.foreignMarks {
        didSet {
            SettingsStore.shared.foreignMarks = foreignMarks
            recomputeTax()
        }
    }

    /// Every stock in the trade log or the holdings.
    var taxSymbols: [String] {
        Set(trades.map(\.symbol) + holdings.map(\.symbol)).sorted()
    }

    /// The ticker a stock counts as in the tax checks.
    private func taxSymbol(_ symbol: String) -> String { tickerLinks[symbol] ?? symbol }

    private func markedForeign(_ symbol: String) -> Bool? { foreignMarks[taxSymbol(symbol)] }

    /// The trades as the tax checks see them, with linked tickers as one stock. The holdings check uses the raw log.
    private var taxTrades: [TradeRecord] = []

    /// The ledger and the tax figures from it. They're recomputed when the trades change, not on every redraw.
    private(set) var ledger: (positions: [String: TradeLedger.Position], sales: [TradeLedger.Sale]) = TradeLedger.build([])
    private(set) var superficial: [TradeLedger.SuperficialLoss] = []
    private(set) var realized: [TradeLedger.YearGains] = []
    private(set) var foreignPeaks: [Int: Double] = [:]

    private func recomputeTax() {
        taxTrades = TradeLedger.linked(trades, links: tickerLinks)
        ledger = TradeLedger.build(taxTrades)
        superficial = TradeLedger.superficialLosses(trades: taxTrades, sales: ledger.sales)
        realized = TradeLedger.yearGains(sales: ledger.sales, denied: superficial)
        foreignPeaks = TradeLedger.foreignCostPeakByYear(trades: taxTrades, throughYear: currentYear, marked: foreignMarks)
    }

    var taxLoss: [TradeLedger.TaxLossCandidate] {
        let prices = Dictionary(priced.map { item -> (String, Double) in
            (taxSymbol(item.holding.symbol), (item.price ?? 0) * (item.fxToCAD ?? 0))
        }, uniquingKeysWith: { first, _ in first })
        return TradeLedger.taxLossCandidates(positions: ledger.positions, pricesCAD: prices,
                                             trades: taxTrades, now: Date())
    }

    /// How many things on the Tax checks page need a look.
    var taxReviewCount: Int {
        foreignPeaks.values.filter { $0 > TradeLedger.t1135Threshold }.count + superficial.count + taxLoss.count
    }

    var tradingPatterns: [AccountPattern] { TradingPattern.summarize(trades: trades, now: Date()) }

    var currentYear: Int {
        TradeLedger.year(of: Date())
    }
}
