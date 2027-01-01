import Foundation
import XCTest

/// Settlement dates, linked tickers, splits, return of capital, residency marks and withholding, with hand-worked numbers.
final class TaxRulesTests: XCTestCase {

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    private func trade(_ symbol: String, _ date: Date, buy: Bool = true, _ shares: Double, at price: Double,
                       fx: Double = 1, account: TaxAccount = .nonRegistered) -> TradeRecord {
        TradeRecord(symbol: symbol, date: date, isBuy: buy, shares: shares, price: price,
                    currency: Listing.isUS(symbol) ? "USD" : "CAD", fxToCAD: fx, feesCAD: 0, account: account, setup: nil)
    }

    private func split(_ symbol: String, _ date: Date, _ ratio: Double) -> TradeRecord {
        TradeRecord(symbol: symbol, date: date, isBuy: false, shares: ratio, price: 0, currency: "CAD", fxToCAD: 1,
                    feesCAD: 0, account: .nonRegistered, setup: nil, action: .split)
    }

    private func capitalReturned(_ date: Date, _ amount: Double) -> TradeRecord {
        TradeRecord(symbol: "AAA.TO", date: date, isBuy: false, shares: 0, price: amount, currency: "CAD", fxToCAD: 1,
                    feesCAD: 0, account: .nonRegistered, setup: nil, action: .returnOfCapital)
    }

    private func denied(_ trades: [TradeRecord]) -> [TradeLedger.SuperficialLoss] {
        TradeLedger.superficialLosses(trades: trades, sales: TradeLedger.build(trades).sales)
    }

    // MARK: Records

    /// A trade saved before splits existed has no `actionRaw`. It must still decode, or the whole log would read as empty.
    func testTradeSavedByAnOlderVersionStillDecodes() throws {
        let json = """
        [{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","symbol":"RY.TO","date":790000000,"isBuy":false,"shares":5,\
        "price":100,"currency":"CAD","fxToCAD":1,"feesCAD":0,"accountRaw":"tfsa"}]
        """
        let trades = try JSONDecoder().decode([TradeRecord].self, from: Data(json.utf8))
        XCTAssertEqual(trades.first?.isSell, true)
        XCTAssertNil(trades.first?.action)
    }

    // MARK: Settlement

    func testSettlementDayForEachEra() {
        func settles(_ symbol: String, _ date: Date) -> Date { TradeLedger.settlementDay(trade(symbol, date, 1, at: 1)) }
        XCTAssertEqual(settles("AAA.TO", day(2025, 12, 31)), day(2026, 1, 2))
        XCTAssertEqual(settles("AAA.TO", day(2024, 5, 24)), day(2024, 5, 28))   // Friday, still two days
        XCTAssertEqual(settles("AAA.TO", day(2024, 5, 27)), day(2024, 5, 28))   // first one-day Monday in Canada
        XCTAssertEqual(settles("XYZ", day(2024, 5, 28)), day(2024, 5, 29))      // first one-day Tuesday in the U.S.
        XCTAssertEqual(settles("AAA.TO", day(2016, 3, 7)), day(2016, 3, 10))
    }

    /// The last TSX trade of 2025 settles on 2 January, so its gain counts in 2026.
    func testSaleOnTheLastTradingDayCountsInTheNextYear() {
        let trades = [trade("AAA.TO", day(2025, 6, 2), 10, at: 10), trade("AAA.TO", day(2025, 12, 31), buy: false, 10, at: 7)]
        XCTAssertEqual(TradeLedger.yearGains(sales: TradeLedger.build(trades).sales, denied: []).map(\.year), [2026])
    }

    /// The NYSE's published closures for 2026 to 2028. 4 July 2026 is a Saturday, and 1 January 2028 isn't made up.
    func testUSClosuresMatchThePublishedSchedule() {
        XCTAssertEqual(MarketHours.usClosures(year: 2026), [
            "2026-01-01", "2026-01-19", "2026-02-16", "2026-04-03", "2026-05-25", "2026-06-19", "2026-07-03",
            "2026-09-07", "2026-11-26", "2026-12-25"
        ])
        XCTAssertEqual(MarketHours.usClosures(year: 2027), [
            "2027-01-01", "2027-01-18", "2027-02-15", "2027-03-26", "2027-05-31", "2027-06-18", "2027-07-05",
            "2027-09-06", "2027-11-25", "2027-12-24"
        ])
        XCTAssertEqual(MarketHours.usClosures(year: 2028), [
            "2028-01-17", "2028-02-21", "2028-04-14", "2028-05-29", "2028-06-19", "2028-07-04", "2028-09-04",
            "2028-11-23", "2028-12-25"
        ])
    }

    /// A Friday 27 November 2026 ex-date: U.S. markets close on Thursday for Thanksgiving, and the TSX doesn't.
    func testLastDayToBuyUsesTheListingsOwnHolidays() {
        let exDate = day(2026, 11, 27), now = day(2026, 11, 2)
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "XYZ", exDate: exDate, now: now), day(2026, 11, 25))
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: exDate, now: now), day(2026, 11, 26))
    }

    // MARK: Linked tickers and residency

    /// 100 SHOP.TO cost C$15,000 and sold at 100: a loss of 5,000. 100 SHOP bought ten days later for C$10,000 replace them,
    /// so the loss is denied and their cost becomes C$15,000. Unlinked, the app can't see that.
    func testLinkedTickersShareTheSuperficialLossRule() {
        let raw = [trade("SHOP.TO", day(2026, 1, 5), 100, at: 150), trade("SHOP.TO", day(2026, 3, 10), buy: false, 100, at: 100),
                   trade("SHOP", day(2026, 3, 20), 100, at: 80, fx: 1.25)]
        XCTAssertTrue(denied(raw).isEmpty)
        let linked = TradeLedger.linked(raw, links: ["SHOP": "SHOP.TO"])
        XCTAssertEqual(denied(linked).first?.deniedLossCAD ?? .nan, 5_000, accuracy: 1e-6)
        XCTAssertEqual(TradeLedger.build(linked).positions["SHOP.TO"]?.acbCAD ?? .nan, 15_000, accuracy: 1e-6)
    }

    /// A 2-for-1 split logged under both tickers applies once: 10 + 10 shares become 40, not 80.
    func testSplitLoggedUnderBothLinkedTickersCountsOnce() {
        let raw = [trade("SHOP.TO", day(2026, 1, 5), 10, at: 10), trade("SHOP", day(2026, 1, 5), 10, at: 10),
                   split("SHOP.TO", day(2026, 2, 2), 2), split("SHOP", day(2026, 2, 2), 2)]
        let linked = TradeLedger.linked(raw, links: ["SHOP": "SHOP.TO"])
        XCTAssertEqual(TradeLedger.build(linked).positions["SHOP.TO"]?.shares ?? .nan, 40, accuracy: 1e-9)
    }

    /// Cost C$98,000, sold for C$92,400, rebought for that: the C$5,600 denied loss goes back on the cost. With C$5,600
    /// more bought after, the peak is C$103,600, over the T1135 line that the trades alone (C$98,000) stay under.
    func testT1135PeakIncludesDeniedLosses() {
        let trades = [trade("XYZ", day(2026, 1, 5), 100, at: 700, fx: 1.4),
                      trade("XYZ", day(2026, 3, 10), buy: false, 100, at: 660, fx: 1.4),
                      trade("XYZ", day(2026, 3, 20), 100, at: 660, fx: 1.4),
                      trade("ABC", day(2026, 4, 6), 40, at: 100, fx: 1.4)]
        XCTAssertEqual(TradeLedger.foreignCostPeakByYear(trades: trades, throughYear: 2026)[2026] ?? .nan, 103_600, accuracy: 1e-6)
    }

    func testResidencyMarkOverridesTheListing() {
        let trades = [trade("XYZ", day(2026, 1, 5), 1, at: 1), trade("AAA.TO", day(2026, 1, 5), 1, at: 1)]
        XCTAssertEqual(TradeLedger.foreignSymbols(trades: trades, marked: [:]), ["XYZ"])
        XCTAssertEqual(TradeLedger.foreignSymbols(trades: trades, marked: ["XYZ": false, "AAA.TO": true]), ["AAA.TO"])
    }

    // MARK: Return of capital and splits

    /// Cost 10,000 less 2,500 returned is 7,500. Sold for 15,000, the gain is 7,500.
    func testReturnOfCapitalLowersTheCost() {
        let trades = [trade("AAA.TO", day(2025, 1, 6), 100, at: 100), capitalReturned(day(2025, 12, 31), 2_500),
                      trade("AAA.TO", day(2026, 3, 10), buy: false, 100, at: 150)]
        XCTAssertEqual(TradeLedger.build(trades).sales.map(\.gainCAD), [7_500])
    }

    /// 1,200 returned on a cost of 1,000: the cost stops at zero, and the other 200 is a gain that year.
    func testReturnOfCapitalBelowZeroIsAGain() {
        let trades = [trade("AAA.TO", day(2025, 1, 6), 100, at: 10), capitalReturned(day(2025, 12, 31), 1_200)]
        let ledger = TradeLedger.build(trades)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.acbCAD, 0)
        XCTAssertEqual(TradeLedger.yearGains(sales: ledger.sales, denied: []),
                       [TradeLedger.YearGains(year: 2025, netCAD: 200)])
    }

    /// With no purchase logged, the cost is unknown and nothing is a gain. After a full sale, a year-end amount still is.
    func testReturnOfCapitalNeedsALoggedPurchase() {
        let amount = capitalReturned(day(2025, 12, 31), 300)
        XCTAssertTrue(TradeLedger.build([amount]).sales.isEmpty)
        let sold = [trade("AAA.TO", day(2025, 1, 6), 10, at: 10), trade("AAA.TO", day(2025, 6, 2), buy: false, 10, at: 10), amount]
        XCTAssertEqual(TradeLedger.build(sold).sales.map(\.gainCAD), [0, 300])
    }

    /// 10 shares at 400, then 4-for-1: 40 shares at 100. Selling 20 at 120 gains 400. The TFSA shares split too.
    func testSplitKeepsTheCostInEveryAccount() {
        let trades = [trade("AAA.TO", day(2026, 1, 5), 10, at: 400), trade("AAA.TO", day(2026, 1, 5), 5, at: 400, account: .tfsa),
                      split("AAA.TO", day(2026, 2, 2), 4), trade("AAA.TO", day(2026, 3, 10), buy: false, 20, at: 120)]
        XCTAssertEqual(TradeLedger.build(trades).sales.first?.gainCAD ?? .nan, 400, accuracy: 1e-9)
        XCTAssertEqual(Reconciliation.netShares(symbol: "AAA.TO", account: .tfsa, trades: trades), 20, accuracy: 1e-9)
    }

    /// 100 shares sold at a loss of 1,000, a 2-for-1 split, then 100 new shares bought. Those equal 50 old ones, so half the
    /// loss is denied.
    func testSplitInsideTheWindowIsMatchedInOldShares() {
        let trades = [trade("AAA.TO", day(2026, 1, 5), 100, at: 30), trade("AAA.TO", day(2026, 3, 10), buy: false, 100, at: 20),
                      split("AAA.TO", day(2026, 3, 16), 2), trade("AAA.TO", day(2026, 3, 20), 100, at: 10)]
        XCTAssertEqual(denied(trades).first?.deniedShares ?? .nan, 50, accuracy: 1e-9)
        XCTAssertEqual(denied(trades).first?.deniedLossCAD ?? .nan, 500, accuracy: 1e-9)
    }

    // MARK: Order and the CRA's formula

    /// Sold 100 at 20 in the morning (cost 10, gain 1,000), then rebought at 20: the new cost is 2,000.
    func testSaleThenRebuyOnOneDayKeepsTheOrderEntered() {
        let trades = [trade("AAA.TO", day(2026, 1, 5), 100, at: 10), trade("AAA.TO", day(2026, 3, 10), buy: false, 100, at: 20),
                      trade("AAA.TO", day(2026, 3, 10), 100, at: 20)]
        let ledger = TradeLedger.build(trades)
        XCTAssertEqual(ledger.sales.first?.gainCAD ?? .nan, 1_000, accuracy: 1e-9)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.acbCAD ?? .nan, 2_000, accuracy: 1e-9)
    }

    /// Every identical share left at the end is counted, the cautious reading of 2023-0972451E5. 100 old TFSA shares are still held, and 50 were
    /// bought in the window and sold, so 50 of the 150 sold are denied, a third of the loss of 300. Nothing takes it back.
    func testOlderTFSASharesCountAsHeld() {
        let trades = [trade("AAA.TO", day(2025, 1, 6), 100, at: 12, account: .tfsa), trade("AAA.TO", day(2025, 1, 6), 100, at: 12),
                      trade("AAA.TO", day(2026, 3, 2), 50, at: 12), trade("AAA.TO", day(2026, 3, 10), buy: false, 150, at: 10)]
        let loss = denied(trades).first
        XCTAssertEqual(loss?.deniedShares ?? .nan, 50, accuracy: 1e-9)
        XCTAssertEqual(loss?.deniedLossCAD ?? .nan, 100, accuracy: 1e-9)
        XCTAssertEqual(loss?.countsOlderRegisteredShares, true)
        XCTAssertEqual(loss?.addedToCostCAD ?? .nan, 0, accuracy: 1e-9)
    }

    // MARK: First purchase

    /// A first purchase, then part of it sold at a loss within 30 days: allowed (2005-0150811E5). A second purchase, older
    /// shares in a TFSA, or selling everything and rebuying brings the rule back.
    func testFirstPurchaseSoldInPartIsNotSuperficial() {
        let first = trade("AAA.TO", day(2026, 3, 2), 100, at: 20), sale = trade("AAA.TO", day(2026, 3, 10), buy: false, 50, at: 10)
        XCTAssertTrue(denied([first, sale]).isEmpty)
        XCTAssertEqual(TradeLedger.build([first, sale]).positions["AAA.TO"]?.acbCAD ?? .nan, 1_000, accuracy: 1e-9)

        let again = trade("AAA.TO", day(2026, 3, 20), 10, at: 10)
        XCTAssertEqual(denied([first, sale, again]).first?.deniedLossCAD ?? .nan, 500, accuracy: 1e-9)
        let older = trade("AAA.TO", day(2025, 1, 6), 100, at: 20, account: .tfsa)
        XCTAssertEqual(denied([older, first, sale]).first?.deniedLossCAD ?? .nan, 500, accuracy: 1e-9)

        let rebuy = [trade("AAA.TO", day(2025, 1, 6), 100, at: 20), trade("AAA.TO", day(2026, 3, 2), buy: false, 100, at: 15),
                     trade("AAA.TO", day(2026, 3, 9), 100, at: 15), trade("AAA.TO", day(2026, 3, 16), buy: false, 50, at: 10)]
        XCTAssertEqual(denied(rebuy).count, 2)
    }

    /// The CRA's own example: 100 bought at 3 in January, 100 at 1 on 1 March, and 100 sold at 1 the next day. All of the
    /// 100 loss is superficial, because the March purchase was a second one.
    func testTheCRAsSecondPurchaseExampleIsStillDenied() {
        let trades = [trade("AAA.TO", day(2005, 1, 4), 100, at: 3), trade("AAA.TO", day(2005, 3, 1), 100, at: 1),
                      trade("AAA.TO", day(2005, 3, 2), buy: false, 100, at: 1)]
        XCTAssertEqual(denied(trades).first?.deniedLossCAD ?? .nan, 100, accuracy: 1e-9)
    }

    /// The rate is asked for by the settlement day in Toronto: a Friday trade settles on Monday.
    func testRateDayIsTheSettlementDay() {
        XCTAssertEqual(BankOfCanadaFX.dayText(TradeLedger.settlementDay(symbol: "XYZ", tradedOn: day(2026, 3, 6))), "2026-03-09")
    }

    // MARK: Withholding

    /// 1,000 U.S. shares at US$1 and 1.35 pay C$1,350. 15%, or C$202.50, is withheld in both accounts, and only the
    /// non-registered one can usually claim it. A Canadian company pays it all.
    func testWithheldAndClaimableAreSeparate() {
        func line(_ account: TaxAccount, canadian: Bool = false) -> DividendSummary {
            DividendCalendar.summarize([
                DividendPosition(symbol: "XYZ", shares: 1_000, marketValueCAD: 50_000, dividendRate: 1, dividendYield: 0.027,
                                 exDividendDate: nil, currency: "USD", fxToCAD: 1.35, markedForeign: canadian ? false : nil)
            ], account: account)
        }
        XCTAssertEqual(line(.nonRegistered).totalWithholdingCAD, 202.5, accuracy: 1e-9)
        XCTAssertEqual(line(.nonRegistered).totalCreditableCAD, 202.5, accuracy: 1e-9)
        XCTAssertEqual(line(.tfsa).totalWithholdingCAD, 202.5, accuracy: 1e-9)
        XCTAssertEqual(line(.tfsa).totalCreditableCAD, 0)
        XCTAssertEqual(line(.rrsp).totalWithholdingCAD, 0)
        XCTAssertEqual(line(.tfsa, canadian: true).totalWithholdingCAD, 0)
    }

    func testTrustUnitsDoNotPromiseTheDividendTaxCredit() {
        func text(_ symbol: String) -> String? {
            QuantMetrics.withholding(symbol: symbol, dividendYield: 0.05, account: .nonRegistered)?.text
        }
        XCTAssertEqual(text("CAR-UN.TO")?.contains("return of capital"), true)
        XCTAssertEqual(text("RY.TO")?.contains("get the dividend tax credit"), true)
    }
}
