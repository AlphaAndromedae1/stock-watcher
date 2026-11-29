import Foundation
import Combine

/// The portfolio's data and the checks built from it. Market data loads when the screen opens and on refresh.
/// The decision record is measured only when the user asks, since that costs a request per traded name.
@MainActor
final class PortfolioViewModel: ObservableObject {
    @Published private(set) var trades: [TradeRecord] = []
    @Published private(set) var snapshots: [HoldingSnapshot] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastLoaded: Date?
    @Published private(set) var decisionRows: [DecisionRow]?
    @Published private(set) var isMeasuring = false

    func onAppear() {
        trades = TradeLogStore.shared.all()
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        snapshots = await PortfolioRunner.load(HoldingsStore.shared.all())
        lastLoaded = Date()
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
                                    dividendRate: item.fundamentals.dividendRate,
                                    dividendYield: item.fundamentals.dividendYield,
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
                                dividendYield: item.fundamentals.dividendYield,
                                marketValueCAD: item.holding.shares * (item.price ?? 0) * (item.fxToCAD ?? 0))
        }
    }

    var ledger: (positions: [String: TradeLedger.Position], sales: [TradeLedger.Sale]) {
        TradeLedger.build(trades)
    }

    var superficial: [TradeLedger.SuperficialLoss] {
        TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)
    }

    var realized: [TradeLedger.YearGains] {
        TradeLedger.yearGains(sales: ledger.sales, denied: superficial)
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
        Int(RankingTracking.month(of: Date()).prefix(4)) ?? 0
    }
}
