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
    @Published private(set) var lastLoaded: Date?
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
        lastLoaded = Date()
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

    /// Holdings left out of the CAD totals, because the price or the currency rate is missing.
    var unpriced: [String] {
        snapshots.filter { $0.price == nil || $0.fxToCAD == nil }.map { $0.holding.symbol }
    }

    var risk: RiskSummary? {
        let positions = priced.map { item -> RiskPosition in
            let value = item.holding.shares * (item.price ?? 0) * (item.fxToCAD ?? 0)
            return RiskPosition(symbol: item.holding.symbol, marketValueCAD: value, currency: item.currency,
                                sector: item.sector, maxDrawdown: item.maxDrawdown)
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
                                    currency: item.currency, fxToCAD: fx, account: item.holding.account)
        }
        return DividendCalendar.summarize(positions, account: SettingsStore.shared.taxAccount)
    }

    /// Placement notes for each priced holding. Holdings without an account get a prompt only where withholding
    /// could matter.
    var placementHints: [PlacementHint] {
        priced.compactMap { item in
            PlacementHints.hint(symbol: item.holding.symbol, account: item.holding.account,
                                dividendYield: item.dividendYield,
                                marketValueCAD: item.holding.shares * (item.price ?? 0) * (item.fxToCAD ?? 0))
        }
    }

    /// The ledger and the tax figures from it. They're recomputed when the trades change, not on every redraw.
    private(set) var ledger: (positions: [String: TradeLedger.Position], sales: [TradeLedger.Sale]) = TradeLedger.build([])
    private(set) var superficial: [TradeLedger.SuperficialLoss] = []
    private(set) var realized: [TradeLedger.YearGains] = []

    private func recomputeTax() {
        ledger = TradeLedger.build(trades)
        superficial = TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)
        realized = TradeLedger.yearGains(sales: ledger.sales, denied: superficial)
    }

    var foreignPeaks: [Int: Double] {
        TradeLedger.foreignCostPeakByYear(trades: trades, throughYear: currentYear)
    }

    var taxLoss: [TradeLedger.TaxLossCandidate] {
        let prices = Dictionary(priced.map { item -> (String, Double) in
            (item.holding.symbol, (item.price ?? 0) * (item.fxToCAD ?? 0))
        }, uniquingKeysWith: { first, _ in first })
        return TradeLedger.taxLossCandidates(positions: ledger.positions, pricesCAD: prices,
                                             trades: trades, now: Date())
    }

    var currentYear: Int {
        TradeLedger.year(of: Date())
    }
}
