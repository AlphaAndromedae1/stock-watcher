import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The holdings and the trade log are compared one account at a time. Each mismatch has a clear kind, and the
/// average cost is kept in the listing currency, as holdings are.
final class ReconciliationTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: 0)
    }

    private func trade(_ symbol: String, _ day: Date, buy: Bool = true, shares: Double, price: Double = 10,
                       account: TaxAccount = .nonRegistered) -> TradeRecord {
        TradeRecord(symbol: symbol, date: day, isBuy: buy, shares: shares, price: price, currency: "CAD",
                    fxToCAD: 1, feesCAD: 0, account: account, setup: nil)
    }

    func testMatchingRecordsGiveNoMismatch() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10, account: .nonRegistered)]
        let trades = [trade("RY.TO", date(2026, 1, 5), shares: 10)]
        XCTAssertTrue(Reconciliation.compare(holdings: holdings, trades: trades).isEmpty)
    }

    func testDifferentShareCountsAreFlagged() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10, account: .nonRegistered)]
        let trades = [trade("RY.TO", date(2026, 1, 5), shares: 8)]
        let items = Reconciliation.compare(holdings: holdings, trades: trades)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.kind, .sharesDiffer)
        XCTAssertEqual(items.first?.holdingShares ?? .nan, 10, accuracy: 1e-9)
        XCTAssertEqual(items.first?.logShares ?? .nan, 8, accuracy: 1e-9)
    }

    /// A holding in the TFSA with no trades in the TFSA means an opening trade is missing.
    func testHoldingWithNoTradesAsksForAnOpeningTrade() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10, account: .tfsa)]
        let items = Reconciliation.compare(holdings: holdings, trades: [])
        XCTAssertEqual(items.first?.kind, .noTrades)
        XCTAssertEqual(items.first?.account, .tfsa)
    }

    func testTradesWithNoHoldingAreFlagged() {
        let trades = [trade("RY.TO", date(2026, 1, 5), shares: 5, account: .tfsa)]
        let items = Reconciliation.compare(holdings: [], trades: trades)
        XCTAssertEqual(items.first?.kind, .noHolding)
    }

    /// The log sells 3 shares it never bought, so it's oversold and probably has a missing or mistyped trade.
    func testOversoldLogIsFlagged() {
        let trades = [trade("RY.TO", date(2026, 1, 5), buy: false, shares: 3)]
        let items = Reconciliation.compare(holdings: [], trades: trades)
        XCTAssertEqual(items.first?.kind, .tradesOversold)
        XCTAssertEqual(items.first?.logShares ?? .nan, -3, accuracy: 1e-9)
    }

    func testHoldingWithoutAnAccountCannotBeMatched() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10)]
        XCTAssertEqual(Reconciliation.compare(holdings: holdings, trades: []).first?.kind, .accountNotSet)
    }

    /// The same stock in two accounts is compared account by account. The TFSA holding matches its TFSA trades, so it
    /// isn't flagged. The 4 non-registered shares in the log have no non-registered holding, so only that row is flagged.
    func testAccountsAreComparedSeparately() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10, account: .tfsa)]
        let trades = [
            trade("RY.TO", date(2026, 1, 5), shares: 10, account: .tfsa),
            trade("RY.TO", date(2026, 2, 5), shares: 4, account: .nonRegistered)
        ]
        let items = Reconciliation.compare(holdings: holdings, trades: trades)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.account, .nonRegistered)
        XCTAssertEqual(items.first?.kind, .noHolding)
    }

    /// A holding with no account could be any account in the log. It gets one item, and the logged trade isn't also
    /// reported as a missing holding. Otherwise applying the log later would add a second row and double the shares.
    func testUnsetHoldingSuppressesAccountChecksForItsStock() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10)]
        let trades = [trade("RY.TO", date(2026, 1, 5), shares: 10)]
        let items = Reconciliation.compare(holdings: holdings, trades: trades)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.kind, .accountNotSet)
    }

    /// The sale is dated before its purchase. The net is 7 shares, but the ledger sells 3 shares it doesn't own yet.
    func testSellingBeforeBuyingIsFlagged() {
        let trades = [
            trade("RY.TO", date(2026, 1, 1), buy: false, shares: 3),
            trade("RY.TO", date(2026, 2, 1), shares: 10)
        ]
        let items = Reconciliation.compare(holdings: [], trades: trades)
        XCTAssertEqual(items.first?.kind, .tradesOversold)
    }

    /// Same-day trades are ordered buys first, so a buy and a sale on one day don't count as selling before buying.
    func testSameDayBuyThenSellIsNotOversold() {
        let day = date(2026, 1, 5)
        let trades = [
            trade("RY.TO", day, buy: false, shares: 4),
            trade("RY.TO", day, shares: 10)
        ]
        let holdings = [Holding(symbol: "RY.TO", shares: 6, costBasis: 10, account: .nonRegistered)]
        XCTAssertTrue(Reconciliation.compare(holdings: holdings, trades: trades).isEmpty)
    }

    /// A holding with no trades prefills its shares and average cost. The date is a placeholder, a year-start date
    /// when the log has nothing for the stock, so the user has to replace it.
    func testNoTradesDraftPrefillsSharesAndCostWithAPlaceholderDate() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 12, account: .tfsa)]
        let items = Reconciliation.compare(holdings: holdings, trades: [])
        let draft = Reconciliation.draft(for: items[0], holdings: holdings, trades: [], now: date(2026, 6, 1))

        XCTAssertEqual(draft?.shares ?? .nan, 10, accuracy: 1e-9)
        XCTAssertEqual(draft?.price ?? .nan, 12, accuracy: 1e-9)
        XCTAssertEqual(draft?.account, .tfsa)
        XCTAssertEqual(draft?.currency, "CAD")
        let calendar = Calendar(identifier: .gregorian)
        XCTAssertEqual(draft.map { calendar.component(.year, from: $0.date) }, 2026)
        XCTAssertEqual(draft.map { calendar.component(.month, from: $0.date) }, 1)
    }

    /// The missing shares are the gap between holding and log, and the price stays blank since the holding's
    /// average isn't theirs. The placeholder date is the day before the earliest logged trade.
    func testSharesDifferDraftAddsOnlyTheMissingShares() {
        let holdings = [Holding(symbol: "RY.TO", shares: 10, costBasis: 10, account: .nonRegistered)]
        let trades = [trade("RY.TO", date(2026, 2, 5), shares: 8, price: 9)]
        let items = Reconciliation.compare(holdings: holdings, trades: trades)
        let draft = Reconciliation.draft(for: items[0], holdings: holdings, trades: trades, now: date(2026, 6, 1))

        XCTAssertEqual(draft?.shares ?? .nan, 2, accuracy: 1e-9)
        XCTAssertNil(draft?.price)
        XCTAssertEqual(draft?.date, date(2026, 2, 4))
    }

    /// A U.S. listing defaults to USD, and the draft leaves the rate for the user.
    func testUSListingDraftDefaultsToUSD() {
        let holdings = [Holding(symbol: "XYZ", shares: 5, costBasis: 20, account: .nonRegistered)]
        let items = Reconciliation.compare(holdings: holdings, trades: [])
        XCTAssertEqual(Reconciliation.draft(for: items[0], holdings: holdings, trades: [], now: now)?.currency, "USD")
    }

    /// When the log has more shares than the holding, adding a trade isn't the fix, so no draft is offered.
    func testNoDraftWhenTheLogHasMoreShares() {
        let trades = [trade("RY.TO", date(2026, 1, 5), shares: 5)]
        let items = Reconciliation.compare(holdings: [], trades: trades)
        XCTAssertEqual(items.first?.kind, .noHolding)
        XCTAssertNil(Reconciliation.draft(for: items[0], holdings: [], trades: trades, now: now))
    }

    private let now = Date(timeIntervalSince1970: 1_780_272_000)   // 1 June 2026, midnight UTC.

    /// Buy 10 at 20 and 10 at 30 gives an average of 25. Selling 5 leaves the average at 25.
    func testAverageCostIsKeptInTheListingCurrency() {
        let trades = [
            trade("RY.TO", date(2026, 1, 5), shares: 10, price: 20),
            trade("RY.TO", date(2026, 2, 5), shares: 10, price: 30),
            trade("RY.TO", date(2026, 3, 5), buy: false, shares: 5, price: 40)
        ]
        XCTAssertEqual(Reconciliation.averageCost(symbol: "RY.TO", account: .nonRegistered, trades: trades) ?? .nan,
                       25, accuracy: 1e-9)
    }

    /// A 10 CAD buy fee on 10 shares at 20 raises the average to 21, the same as the ACB per share.
    func testAverageCostIncludesBuyFees() {
        let buy = TradeRecord(symbol: "RY.TO", date: date(2026, 1, 5), isBuy: true, shares: 10, price: 20,
                              currency: "CAD", fxToCAD: 1, feesCAD: 10, account: .nonRegistered, setup: nil)
        XCTAssertEqual(Reconciliation.averageCost(symbol: "RY.TO", account: .nonRegistered, trades: [buy]) ?? .nan,
                       21, accuracy: 1e-9)
    }

    func testAverageCostIsNilWhenNothingIsHeld() {
        let trades = [trade("RY.TO", date(2026, 1, 5), buy: false, shares: 5)]
        XCTAssertNil(Reconciliation.averageCost(symbol: "RY.TO", account: .nonRegistered, trades: trades))
    }
}
