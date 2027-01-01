import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The portfolio rules with hand-worked numbers: average-cost ACB in CAD, the superficial-loss window, T1135 peaks,
/// tax-loss candidates, risk weights, dividend withholding, and the decision record.
final class PortfolioTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: 0)
    }

    /// A trade in AAA.TO unless a symbol is given.
    private func trade(_ day: Date, buy: Bool = true, shares: Double, price: Double, currency: String = "CAD",
                       fx: Double = 1, fees: Double = 0, account: TaxAccount = .nonRegistered,
                       setup: String? = nil) -> TradeRecord {
        trade("AAA.TO", day, buy: buy, shares: shares, price: price, currency: currency, fx: fx, fees: fees,
              account: account, setup: setup)
    }

    private func trade(_ symbol: String, _ day: Date, buy: Bool = true, shares: Double, price: Double,
                       currency: String = "CAD", fx: Double = 1, fees: Double = 0,
                       account: TaxAccount = .nonRegistered, setup: String? = nil) -> TradeRecord {
        TradeRecord(symbol: symbol, date: day, isBuy: buy, shares: shares, price: price, currency: currency,
                    fxToCAD: fx, feesCAD: fees, account: account, setup: setup)
    }

    // MARK: ACB and realized gains

    /// Buy 10 at 20 with a 5 fee: ACB 205. Buy 10 at 30: ACB 505 over 20 shares, so 25.25 each.
    /// Sell 5 at 40 with a 2 fee: cost 505 × 5/20 = 126.25, proceeds 198, gain 71.75. Left: 15 shares, ACB 378.75.
    func testAverageCostAndRealizedGain() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 20, fees: 5),
            trade(date(2026, 2, 5), shares: 10, price: 30),
            trade(date(2026, 3, 10), buy: false, shares: 5, price: 40, fees: 2)
        ]
        let result = TradeLedger.build(trades)

        XCTAssertEqual(result.positions["AAA.TO"]?.shares ?? .nan, 15, accuracy: 1e-9)
        XCTAssertEqual(result.positions["AAA.TO"]?.acbCAD ?? .nan, 378.75, accuracy: 1e-9)
        XCTAssertEqual(result.sales.count, 1)
        XCTAssertEqual(result.sales.first?.costCAD ?? .nan, 126.25, accuracy: 1e-9)
        XCTAssertEqual(result.sales.first?.gainCAD ?? .nan, 71.75, accuracy: 1e-9)
    }

    /// 100 USD at 1.35 on the trade date is 135 CAD. Ten shares at 100 USD is 1,350 CAD of ACB.
    func testForeignTradesCostInCADAtTheTradeDateRate() {
        let trades = [trade("XYZ", date(2026, 1, 5), shares: 10, price: 100, currency: "USD", fx: 1.35)]
        XCTAssertEqual(TradeLedger.build(trades).positions["XYZ"]?.acbCAD ?? .nan, 1350, accuracy: 1e-9)
    }

    /// Registered trades don't create ACB, so a TFSA buy leaves no non-registered position.
    func testRegisteredTradesDoNotCreateACB() {
        let trades = [trade(date(2026, 1, 5), shares: 10, price: 20, account: .tfsa)]
        XCTAssertTrue(TradeLedger.build(trades).positions.isEmpty)
    }

    // MARK: Superficial losses

    /// Bought 10 at 20 in January. Sold 10 at 15 on 10 March: a loss of 50. A TFSA buy on 25 March is inside
    /// the 30-day window, so the loss is denied and lost for good. Net gain for 2026 is then 0.
    func testSuperficialLossWithARegisteredRepurchaseIsPermanent() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 20),
            trade(date(2026, 3, 10), buy: false, shares: 10, price: 15),
            trade(date(2026, 3, 25), shares: 10, price: 14, account: .tfsa)
        ]
        let sales = TradeLedger.build(trades).sales
        let denied = TradeLedger.superficialLosses(trades: trades, sales: sales)

        XCTAssertEqual(denied.count, 1)
        XCTAssertEqual(denied.first?.replacedInRegisteredAccount, true)
        XCTAssertEqual(denied.first?.deniedShares ?? .nan, 10, accuracy: 1e-9)
        XCTAssertEqual(denied.first?.deniedLossCAD ?? .nan, 50, accuracy: 1e-9)
        // The whole loss is denied, so 2026 nets to zero.
        XCTAssertEqual(TradeLedger.yearGains(sales: sales, denied: denied).first?.netCAD ?? .nan, 0, accuracy: 1e-9)
    }

    /// A repurchase in a non-registered account is still inside the window, so the loss is denied for now and
    /// added to the cost of the new shares instead. It isn't lost for good.
    func testSuperficialLossWithANonRegisteredRepurchaseIsNotPermanent() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 20),
            trade(date(2026, 3, 10), buy: false, shares: 10, price: 15),
            trade(date(2026, 3, 20), shares: 10, price: 14)
        ]
        let denied = TradeLedger.superficialLosses(trades: trades, sales: TradeLedger.build(trades).sales)
        XCTAssertEqual(denied.first?.replacedInRegisteredAccount, false)
    }

    /// 9 April is 30 days after 10 March, so it's inside the window. 10 April is 31 days, so it's outside.
    func testWindowBoundaryIsThirtyDays() {
        let sale = trade(date(2026, 3, 10), buy: false, shares: 10, price: 15)
        let base = [trade(date(2026, 1, 5), shares: 10, price: 20), sale]
        let inside = base + [trade(date(2026, 4, 9), shares: 10, price: 14)]
        let outside = base + [trade(date(2026, 4, 10), shares: 10, price: 14)]

        XCTAssertEqual(TradeLedger.superficialLosses(trades: inside, sales: TradeLedger.build(inside).sales).count, 1)
        XCTAssertEqual(TradeLedger.superficialLosses(trades: outside, sales: TradeLedger.build(outside).sales).count, 0)
    }

    /// Bought 10 on 1 March at 20 and sold all 10 on 10 March at 15. Nothing was bought back, so nothing is denied.
    /// The 50 loss counts in full. This is the bug the superficial test used to get wrong.
    func testBuyThenSellEverythingAtALossIsNotSuperficial() {
        let trades = [
            trade(date(2026, 3, 1), shares: 10, price: 20),
            trade(date(2026, 3, 10), buy: false, shares: 10, price: 15)
        ]
        let sales = TradeLedger.build(trades).sales
        XCTAssertTrue(TradeLedger.superficialLosses(trades: trades, sales: sales).isEmpty)
        XCTAssertEqual(TradeLedger.yearGains(sales: sales, denied: []).first?.netCAD ?? .nan, -50, accuracy: 1e-9)
    }

    /// Sold 100 on 10 March at a loss of 500 (proceeds 1,500, cost 2,000). Then bought back 40 on 20 March.
    /// Only 40 of the 100 shares are matched, so 40% of the loss is denied: 200. The year nets to −300.
    func testPartialRebuyDeniesOnlyTheMatchedShare() {
        let trades = [
            trade(date(2026, 1, 1), shares: 100, price: 20),
            trade(date(2026, 3, 10), buy: false, shares: 100, price: 15),
            trade(date(2026, 3, 20), shares: 40, price: 14)
        ]
        let sales = TradeLedger.build(trades).sales
        let denied = TradeLedger.superficialLosses(trades: trades, sales: sales)

        XCTAssertEqual(denied.count, 1)
        XCTAssertEqual(denied.first?.deniedShares ?? .nan, 40, accuracy: 1e-9)
        XCTAssertEqual(denied.first?.deniedLossCAD ?? .nan, 200, accuracy: 1e-9)
        XCTAssertEqual(TradeLedger.yearGains(sales: sales, denied: denied).first?.netCAD ?? .nan, -300, accuracy: 1e-9)
    }

    /// Bought 10 at 10 in January, sold at 7 in February: a loss of 30. Rebought 10 at 7 on 20 February, inside the
    /// window, so the 30 is denied and added to their cost: 70 + 30 = 100. Selling them at 7 on 1 May realizes 30,
    /// so 2026 nets to −30, not 0.
    func testDeniedLossIsAddedBackToNonRegisteredReplacementCost() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 10),
            trade(date(2026, 2, 5), buy: false, shares: 10, price: 7),
            trade(date(2026, 2, 20), shares: 10, price: 7),
            trade(date(2026, 5, 1), buy: false, shares: 10, price: 7)
        ]
        let ledger = TradeLedger.build(trades)
        let denied = TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)

        XCTAssertEqual(denied.first?.addedToCostCAD ?? .nan, 30, accuracy: 1e-9)
        XCTAssertEqual(TradeLedger.yearGains(sales: ledger.sales, denied: denied).first?.netCAD ?? .nan, -30, accuracy: 1e-9)
        XCTAssertEqual(TradeLedger.build(Array(trades.prefix(3))).positions["AAA.TO"]?.acbCAD ?? .nan, 100, accuracy: 1e-9)
    }

    /// Bought 10 at 20 and sold all at 15 on 10 March: a loss of 50. In the window, 5 shares are bought in a TFSA and
    /// 5 in a non-registered account at 15. Half the denied loss goes to the non-registered shares: 75 + 25 = 100.
    /// The TFSA half is lost for good.
    func testMixedReplacementAddsBackOnlyTheNonRegisteredShare() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 20),
            trade(date(2026, 3, 10), buy: false, shares: 10, price: 15),
            trade(date(2026, 3, 15), shares: 5, price: 15, account: .tfsa),
            trade(date(2026, 3, 20), shares: 5, price: 15)
        ]
        let ledger = TradeLedger.build(trades)
        let denied = TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)

        XCTAssertEqual(denied.first?.replacedInRegisteredAccount, true)
        XCTAssertEqual(denied.first?.addedToCostCAD ?? .nan, 25, accuracy: 1e-9)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.shares ?? .nan, 5, accuracy: 1e-9)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.acbCAD ?? .nan, 100, accuracy: 1e-9)
    }

    /// Bought 10 at 20 in January and 10 at 14 on 25 February. Selling 10 at 15 on 10 March takes 170 of the 340
    /// pooled cost, a loss of 20. The 25 February shares are in the window and held, so the 20 is added to the pool
    /// after the sale: 170 + 20 = 190 is left for the 10 shares. The sale's own cost stays at 170.
    func testAddBackToAnEarlierReplacementIsNotChargedToTheSale() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 20),
            trade(date(2026, 2, 25), shares: 10, price: 14),
            trade(date(2026, 3, 10), buy: false, shares: 10, price: 15)
        ]
        let ledger = TradeLedger.build(trades)

        XCTAssertEqual(ledger.sales.first?.costCAD ?? .nan, 170, accuracy: 1e-9)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.shares ?? .nan, 10, accuracy: 1e-9)
        XCTAssertEqual(ledger.positions["AAA.TO"]?.acbCAD ?? .nan, 190, accuracy: 1e-9)
    }

    /// Only 10 shares are held, so selling 20 sells 10. The 4 CAD fee is on the whole trade, so only its half counts:
    /// proceeds are 100 − 2 = 98.
    func testSellFeeIsProratedToSharesActuallySold() {
        let trades = [
            trade(date(2026, 1, 5), shares: 10, price: 10),
            trade(date(2026, 2, 5), buy: false, shares: 20, price: 10, fees: 4)
        ]
        XCTAssertEqual(TradeLedger.build(trades).sales.first?.proceedsCAD ?? .nan, 98, accuracy: 1e-9)
    }

    // MARK: T1135 peaks

    /// 50 shares at 100 USD on 1 June 2025 at 1.4 is 7,000 CAD. In February 2026, 100 more at 150 USD at 1.35 adds
    /// 20,250 CAD, so 2026 peaks at 27,250. The cost carries into 2027. 2025 peaks at 7,000.
    func testForeignCostPeaksCarryForwardAcrossYears() {
        let trades = [
            trade("XYZ", date(2025, 6, 1), shares: 50, price: 100, currency: "USD", fx: 1.4),
            trade("XYZ", date(2026, 2, 1), shares: 100, price: 150, currency: "USD", fx: 1.35)
        ]
        let peaks = TradeLedger.foreignCostPeakByYear(trades: trades, throughYear: 2027)

        XCTAssertEqual(peaks[2025] ?? .nan, 7000, accuracy: 1e-9)
        XCTAssertEqual(peaks[2026] ?? .nan, 27250, accuracy: 1e-9)
        XCTAssertEqual(peaks[2027] ?? .nan, 27250, accuracy: 1e-9)
    }

    /// 1,000 shares at 100 USD at 1.4 is 140,000 CAD of cost, above the 100,000 threshold.
    func testLargeForeignHoldingExceedsTheT1135Threshold() {
        let trades = [trade("XYZ", date(2026, 2, 1), shares: 1000, price: 100, currency: "USD", fx: 1.4)]
        let peak = TradeLedger.foreignCostPeakByYear(trades: trades, throughYear: 2026)[2026] ?? 0
        XCTAssertGreaterThan(peak, TradeLedger.t1135Threshold)
    }

    /// A registered foreign holding doesn't count, because specified foreign property excludes registered plans.
    func testRegisteredForeignHoldingDoesNotCountTowardT1135() {
        let trades = [trade("XYZ", date(2026, 2, 1), shares: 1000, price: 100, currency: "USD", fx: 1.4, account: .tfsa)]
        XCTAssertTrue(TradeLedger.foreignCostPeakByYear(trades: trades, throughYear: 2026).isEmpty)
    }

    // MARK: Tax-loss candidates

    /// 10 shares at ACB 400 (40 each) trade at 30 CAD now: unrealized loss 100. The buy was 12 days ago, but selling the
    /// whole position leaves nothing held, so it isn't flagged. A position at a gain isn't a candidate.
    func testTaxLossCandidateWithNoRebuyIsNotFlagged() {
        let trades = [
            trade("AAA.TO", date(2026, 3, 20), shares: 10, price: 40),
            trade("BBB.TO", date(2025, 1, 5), shares: 10, price: 10)
        ]
        let positions = TradeLedger.build(trades).positions
        let prices = ["AAA.TO": 30.0, "BBB.TO": 20.0]
        let candidates = TradeLedger.taxLossCandidates(positions: positions, pricesCAD: prices, trades: trades,
                                                       now: date(2026, 4, 1))

        XCTAssertEqual(candidates.map { $0.symbol }, ["AAA.TO"])
        XCTAssertEqual(candidates.first?.unrealizedLossCAD ?? .nan, -100, accuracy: 1e-9)
        XCTAssertEqual(candidates.first?.recentBuy, false)
    }

    /// The same position, plus 5 shares bought in a TFSA on 21 March. Selling the non-registered 10 leaves those 5
    /// held, inside the 30-day window, so the loss could be denied. The flag is raised.
    func testTaxLossCandidateWithARegisteredRebuyIsFlagged() {
        let trades = [
            trade("AAA.TO", date(2026, 3, 20), shares: 10, price: 40),
            trade("AAA.TO", date(2026, 3, 21), shares: 5, price: 30, account: .tfsa)
        ]
        let positions = TradeLedger.build(trades).positions
        let candidates = TradeLedger.taxLossCandidates(positions: positions, pricesCAD: ["AAA.TO": 30],
                                                       trades: trades, now: date(2026, 4, 1))
        XCTAssertEqual(candidates.first?.recentBuy, true)
    }

    // MARK: Risk

    /// Three holdings worth 300 (Energy, CAD, fall −10%), 500 (Financials, CAD, fall −40%) and 200 (Technology, USD,
    /// fall −20%). Weights are 30%, 50% and 20%. Financials is over the 35% sector line, and the 50% holding is over
    /// the 20% position line. Rough fall: −3 − 20 − 4 = −27%.
    func testRiskWeightsAndFlagsWithHandWorkedNumbers() {
        let summary = PortfolioRisk.summarize([
            RiskPosition(symbol: "A.TO", marketValueCAD: 300, currency: "CAD", sector: "Energy", maxDrawdown: -0.10),
            RiskPosition(symbol: "B.TO", marketValueCAD: 500, currency: "CAD", sector: "Financials", maxDrawdown: -0.40),
            RiskPosition(symbol: "C", marketValueCAD: 200, currency: "USD", sector: "Technology", maxDrawdown: -0.20)
        ])

        XCTAssertEqual(summary?.totalCAD ?? .nan, 1000, accuracy: 1e-9)
        XCTAssertEqual(summary?.sectors.map { $0.sector }, ["Financials", "Energy", "Technology"])
        XCTAssertEqual(summary?.sectors.first?.weight ?? .nan, 0.5, accuracy: 1e-9)
        XCTAssertEqual(summary?.nonCADWeight ?? .nan, 0.2, accuracy: 1e-9)
        XCTAssertEqual(summary?.largestSymbol, "B.TO")
        XCTAssertEqual(summary?.oversizedPosition, true)
        XCTAssertEqual(summary?.concentratedSectors.map { $0.sector }, ["Financials"])
        XCTAssertEqual(summary?.approximateDrawdown ?? .nan, -0.27, accuracy: 1e-9)
        XCTAssertEqual(summary?.drawdowns.first?.symbol, "B.TO")
    }

    /// 15% in a TFSA and 15% in an RRSP is 30% of one stock. The U.S. ticker is linked to the Canadian one, and only
    /// its own 10% counts as listed outside CAD.
    func testSameStockInTwoAccountsCountsOnce() {
        func row(_ symbol: String, _ value: Double, _ currency: String = "CAD", stock: String? = nil) -> RiskPosition {
            RiskPosition(symbol: symbol, marketValueCAD: value, currency: currency, sector: symbol, maxDrawdown: nil, stock: stock)
        }
        let others = ["A", "B", "C", "D"].map { row($0 + ".TO", 17.5) }
        let accounts = PortfolioRisk.summarize(others + [row("RY.TO", 15), row("RY.TO", 15)])
        XCTAssertEqual(accounts?.largestSymbol, "RY.TO")
        XCTAssertEqual(accounts?.largestWeight ?? .nan, 0.30, accuracy: 1e-9)
        XCTAssertEqual(accounts?.oversizedPosition, true)

        let linked = PortfolioRisk.summarize(others + [row("SHOP.TO", 20), row("SHOP", 10, "USD", stock: "SHOP.TO")])
        XCTAssertEqual(linked?.largestSymbol, "SHOP.TO")
        XCTAssertEqual(linked?.largestWeight ?? .nan, 0.30, accuracy: 1e-9)
        XCTAssertEqual(linked?.nonCADWeight ?? .nan, 0.10, accuracy: 1e-9)
    }

    /// The Dividends and placement pages gave a fund the "eligible dividends" note the stock screen doesn't.
    func testFundPayoutsAreNotCalledEligibleDividends() {
        let line = DividendCalendar.summarize([
            DividendPosition(symbol: "XEQT.TO", shares: 10, marketValueCAD: 400, dividendRate: 0.5, dividendYield: 0.0125,
                             exDividendDate: nil, currency: "CAD", fxToCAD: 1, account: .nonRegistered, isFund: true)
        ], account: .tfsa).lines.first
        let hint = PlacementHints.hint(symbol: "XEQT.TO", account: .nonRegistered, dividendYield: 0.0125,
                                       marketValueCAD: 400, isFund: true)
        for text in [line?.withholdingNote, hint?.text] {
            XCTAssertEqual(text?.contains("Eligible Canadian"), false)
            XCTAssertEqual(text?.contains("U.S. withholding inside the fund"), true)
        }
        let registered = PlacementHints.hint(symbol: "XEQT.TO", account: .rrsp, dividendYield: 0.0125,
                                             marketValueCAD: 400, isFund: true)
        XCTAssertNotEqual(registered?.id, hint?.id)
    }

    /// No rate is guessed for a Taiwanese company, so the totals have to say its tax is missing.
    func testTotalsNameHoldingsWithUnknownForeignTax() {
        func position(_ symbol: String, _ country: String) -> DividendPosition {
            DividendPosition(symbol: symbol, shares: 100, marketValueCAD: 10_000, dividendRate: 1, dividendYield: 0.01,
                             exDividendDate: nil, currency: "USD", fxToCAD: 1, account: .tfsa, country: country)
        }
        let both = DividendCalendar.summarize([position("TSM", "Taiwan"), position("AAPL", "United States")], account: .tfsa)
        XCTAssertEqual(both.missingTaxNote, "Foreign tax isn't included for TSM.")
        XCTAssertEqual(both.totalWithholdingCAD, 15, accuracy: 1e-9)
        XCTAssertNil(DividendCalendar.summarize([position("AAPL", "United States")], account: .tfsa).missingTaxNote)
    }

    func testNoValueGivesNoRiskSummary() {
        XCTAssertNil(PortfolioRisk.summarize([]))
    }

    // MARK: Dividends

    /// AAA.TO: 100 shares at 2.00 a year is 200 CAD. Canadian, so no withholding. XYZ: 10 shares at 1.00 USD a year
    /// at 1.35 is 13.50 CAD. It's a U.S.-style listing in a TFSA, so 15% is withheld: 2.025 CAD. Next ex-dates
    /// put XYZ first (1 March), then AAA.TO (1 May).
    func testDividendLinesWithWithholdingAndOrder() {
        let positions = [
            DividendPosition(symbol: "AAA.TO", shares: 100, marketValueCAD: 5000, dividendRate: 2.0,
                             dividendYield: 0.04, exDividendDate: date(2026, 5, 1), currency: "CAD", fxToCAD: 1),
            DividendPosition(symbol: "XYZ", shares: 10, marketValueCAD: 540, dividendRate: 1.0,
                             dividendYield: 0.025, exDividendDate: date(2026, 3, 1), currency: "USD", fxToCAD: 1.35)
        ]
        let summary = DividendCalendar.summarize(positions, account: .tfsa, now: tsxDay(2026, 2, 1))

        XCTAssertEqual(summary.lines.map { $0.symbol }, ["XYZ", "AAA.TO"])
        XCTAssertEqual(summary.totalGrossCAD, 213.5, accuracy: 1e-9)
        XCTAssertEqual(summary.totalWithholdingCAD, 2.025, accuracy: 1e-9)
        XCTAssertEqual(summary.totalNetCAD, 211.475, accuracy: 1e-9)
    }

    /// With no annual rate, the yield on market value stands in: 5% of 1,000 is 50.
    func testYieldStandsInWhenNoRateIsReported() {
        let positions = [DividendPosition(symbol: "AAA.TO", shares: 10, marketValueCAD: 1000, dividendRate: nil,
                                          dividendYield: 0.05, exDividendDate: nil, currency: "CAD", fxToCAD: 1)]
        XCTAssertEqual(DividendCalendar.summarize(positions, account: .nonRegistered).totalGrossCAD, 50, accuracy: 1e-9)
    }

    /// Tuesday 5 May 2026 ex-date: the trading day before is Monday 4 May. Monday 4 May ex-date: Friday 1 May.
    func testLastDayToBuyIsTheTradingDayBeforeExDate() {
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: tsxDay(2026, 5, 5), now: tsxDay(2026, 5, 1)), tsxDay(2026, 5, 4))
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: tsxDay(2026, 5, 4), now: tsxDay(2026, 4, 28)), tsxDay(2026, 5, 1))
    }

    /// Once the last day to buy has passed there's no date to show, and a past ex-date is labelled "Last".
    func testPastExDateHasNoLastDayToBuyAndIsLabelledLast() {
        XCTAssertNil(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: tsxDay(2026, 5, 4), now: tsxDay(2026, 5, 4)))
        XCTAssertTrue(DividendCalendar.exDividendText(tsxDay(2026, 4, 1), now: tsxDay(2026, 5, 1)).hasPrefix("Last ex-dividend"))
        XCTAssertTrue(DividendCalendar.exDividendText(tsxDay(2026, 5, 4), now: tsxDay(2026, 5, 1)).hasPrefix("Next ex-dividend"))
    }

    /// Upcoming ex-dates come first, then past ones, then holdings with no date.
    func testUpcomingExDatesSortBeforePastOnes() {
        let positions = [
            DividendPosition(symbol: "OLD.TO", shares: 1, marketValueCAD: 100, dividendRate: 1, dividendYield: nil,
                             exDividendDate: tsxDay(2026, 4, 1), currency: "CAD", fxToCAD: 1),
            DividendPosition(symbol: "NONE.TO", shares: 1, marketValueCAD: 100, dividendRate: 1, dividendYield: nil,
                             exDividendDate: nil, currency: "CAD", fxToCAD: 1),
            DividendPosition(symbol: "NEXT.TO", shares: 1, marketValueCAD: 100, dividendRate: 1, dividendYield: nil,
                             exDividendDate: tsxDay(2026, 5, 20), currency: "CAD", fxToCAD: 1)
        ]
        let summary = DividendCalendar.summarize(positions, account: .nonRegistered, now: tsxDay(2026, 5, 1))
        XCTAssertEqual(summary.lines.map { $0.symbol }, ["NEXT.TO", "OLD.TO", "NONE.TO"])
    }

    /// A sale on 30 December 2025 settles on the 31st, so it counts in 2025, whatever time it was entered.
    func testEveningTradeCountsInItsTorontoYear() {
        let buy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2025, 6, 2), isBuy: true, shares: 10, price: 10,
                              currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let sell = TradeRecord(symbol: "AAA.TO", date: tsxDay(2025, 12, 30, hour: 21), isBuy: false, shares: 10,
                               price: 7, currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let ledger = TradeLedger.build([buy, sell])
        let gains = TradeLedger.yearGains(sales: ledger.sales, denied: [])
        XCTAssertEqual(gains.map { $0.year }, [2025])
        XCTAssertEqual(gains.first?.netCAD ?? .nan, -30, accuracy: 1e-9)
    }

    /// A sale logged earlier on the same day than its buy still counts, because a sale that would oversell takes the day's buy first.
    func testSameDaySaleAfterBuyIsRealized() {
        let buy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 3, 10, hour: 15), isBuy: true, shares: 10,
                              price: 10, currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let sell = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 3, 10, hour: 9), isBuy: false, shares: 10,
                               price: 12, currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let ledger = TradeLedger.build([buy, sell])
        XCTAssertEqual(ledger.sales.count, 1)
        XCTAssertEqual(ledger.sales.first?.gainCAD ?? .nan, 20, accuracy: 1e-9)
    }

    /// The sale settles on 5 February and the rebuy on 6 March, 29 days later. A rebuy on 6 March would settle on
    /// Monday 9 March, outside the window.
    func testWindowIsCountedBetweenSettlementDays() {
        let buy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 1, 5), isBuy: true, shares: 10, price: 10,
                              currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let sell = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 2, 4, hour: 10), isBuy: false, shares: 10,
                               price: 7, currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let rebuy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 3, 5, hour: 21), isBuy: true, shares: 10,
                                price: 7, currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .tfsa, setup: nil)
        let trades = [buy, sell, rebuy]
        let ledger = TradeLedger.build(trades)
        let denied = TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)
        XCTAssertEqual(denied.first?.deniedShares ?? -1, 10, accuracy: 1e-9)
        let late = [buy, sell, trade(tsxDay(2026, 3, 6), shares: 10, price: 7, account: .tfsa)]
        XCTAssertTrue(TradeLedger.superficialLosses(trades: late, sales: TradeLedger.build(late).sales).isEmpty)
    }

    /// A non-registered sale uses up only non-registered shares, so an older TFSA lot still counts as held.
    func testNonRegisteredSaleDoesNotUseUpTFSAShares() {
        let tfsaBuy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 1, 2), isBuy: true, shares: 10, price: 10,
                                  currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .tfsa, setup: nil)
        let nonRegBuy = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 1, 20), isBuy: true, shares: 10, price: 10,
                                    currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let sell = TradeRecord(symbol: "AAA.TO", date: tsxDay(2026, 2, 1), isBuy: false, shares: 10, price: 7,
                               currency: "CAD", fxToCAD: 1, feesCAD: 0, account: .nonRegistered, setup: nil)
        let trades = [tfsaBuy, nonRegBuy, sell]
        let ledger = TradeLedger.build(trades)
        let denied = TradeLedger.superficialLosses(trades: trades, sales: ledger.sales)
        XCTAssertEqual(denied.first?.deniedShares ?? -1, 10, accuracy: 1e-9)
        XCTAssertEqual(denied.first?.replacedInRegisteredAccount, true)
    }

    private func tsxDay(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }

    /// Entered in Vancouver at 22:30 on 31 December, the trade still belongs to 31 December in Toronto. Without the
    /// conversion it would be 1 January, 01:30 in Toronto, and fall in 2026.
    func testVancouverEveningEntryKeepsItsPickedDay() {
        let vancouver = TimeZone(identifier: "America/Vancouver") ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vancouver
        let picked = calendar.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 22, minute: 30)) ?? Date()
        let stored = TradeLedger.storedDate(picked: picked, in: vancouver)
        XCTAssertEqual(TradeLedger.year(of: stored), 2025)
        XCTAssertEqual(TradeLedger.tradeDay(stored), tsxDay(2025, 12, 31))
    }

    /// A 09:00 entry in Toronto keeps its day.
    func testTorontoMorningEntryKeepsItsDay() {
        let stored = TradeLedger.storedDate(picked: tsxDay(2026, 5, 15, hour: 9), in: SessionGuard.zone)
        XCTAssertEqual(TradeLedger.tradeDay(stored), tsxDay(2026, 5, 15))
    }

    // MARK: Decision record

    /// A: bought in January at 100, 110 at the end of March, so +10% over two months. XIC went 100 to 102, +2%.
    /// B: bought in February at 100, 95 at the end of March, so −5% over one month. XIC went 101 to 102, about +0.99%.
    /// Both are "20-day breakout", so the average stock return is 2.5%, the average XIC return about 1.495%,
    /// and one of the two beat XIC. The "Bull flag" trade has no prices, so it doesn't appear.
    func testDecisionRecordGroupsBySetupAgainstXIC() {
        let buys = [
            trade("A.TO", date(2026, 1, 15), shares: 10, price: 100, setup: "20-day breakout"),
            trade("B.TO", date(2026, 2, 10), shares: 10, price: 100, setup: "20-day breakout"),
            trade("C.TO", date(2026, 1, 20), shares: 10, price: 100, setup: "Bull flag"),
            trade("D.TO", date(2026, 1, 20), shares: 10, price: 100, setup: nil)
        ]
        let prices: [String: [String: Double]] = [
            "A.TO": ["2026-01": 100, "2026-03": 110],
            "B.TO": ["2026-02": 100, "2026-03": 95]
        ]
        let benchmark = ["2026-01": 100.0, "2026-02": 101.0, "2026-03": 102.0]

        let rows = DecisionRecord.summarize(buys: buys, monthlyPrices: prices, benchmark: benchmark,
                                            lastComplete: "2026-03")

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.setup, "20-day breakout")
        XCTAssertEqual(rows.first?.trades, 2)
        XCTAssertEqual(rows.first?.averageReturn ?? .nan, 0.025, accuracy: 1e-9)
        XCTAssertEqual(rows.first?.averageBenchmark ?? .nan, (0.02 + (102.0 / 101.0 - 1)) / 2, accuracy: 1e-9)
        XCTAssertEqual(rows.first?.beatBenchmark ?? .nan, 0.5, accuracy: 1e-9)
    }

    /// A buy in the last complete month has no finished window yet, so it's left out.
    func testBuyInTheLastCompleteMonthIsNotMeasured() {
        let buys = [trade("A.TO", date(2026, 3, 5), shares: 10, price: 100, setup: "20-day breakout")]
        let rows = DecisionRecord.summarize(buys: buys, monthlyPrices: ["A.TO": ["2026-03": 100]],
                                            benchmark: ["2026-03": 100], lastComplete: "2026-03")
        XCTAssertTrue(rows.isEmpty)
    }

    /// Funds get their own group, which is never flagged, and Yahoo's sectors join the app's own names.
    func testHoldingsOutsideTheListAreGrouped() {
        XCTAssertEqual(PortfolioRisk.group(yahooSector: "Consumer Defensive", isFund: false), "Consumer")
        XCTAssertEqual(PortfolioRisk.group(yahooSector: "Energy", isFund: false), "Energy")
        XCTAssertEqual(PortfolioRisk.group(yahooSector: nil, isFund: false), "Other")
        XCTAssertEqual(PortfolioRisk.group(yahooSector: nil, isFund: true), PortfolioRisk.funds)

        let summary = PortfolioRisk.summarize([
            RiskPosition(symbol: "XEQT.TO", marketValueCAD: 600, currency: "CAD", sector: PortfolioRisk.funds, maxDrawdown: nil),
            RiskPosition(symbol: "RY.TO", marketValueCAD: 400, currency: "CAD", sector: "Financials", maxDrawdown: nil),
        ])
        XCTAssertEqual(summary?.concentratedSectors.map(\.sector), ["Financials"])
    }
}
