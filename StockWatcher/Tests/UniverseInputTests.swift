import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The input builders turn statement values into ranking inputs. These tests pin down the currency
/// conversion and the EBIT rule, because a mistake there shifts every ranking without raising an error.
final class UniverseInputTests: XCTestCase {

    // MARK: Magic Formula inputs

    /// EBIT is pre-tax income plus interest expense, less interest income. 100 + 20 − 5 = 115.
    func testEbitIsPretaxPlusInterestLessInterestIncome() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "A.TO", name: "A",
            latest: ["annualPretaxIncome": 100, "annualInterestExpense": 20, "annualInterestIncome": 5],
            statementCurrency: "CAD", price: 10, quoteCurrency: "CAD", usdToCad: nil)
        XCTAssertEqual(input.ebit ?? .nan, 115, accuracy: 1e-9)
    }

    /// With no interest figure of any kind, EBIT can't be formed, so the name is excluded downstream.
    func testEbitIsUnavailableWithoutAnyInterestFigure() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "A.TO", name: "A", latest: ["annualPretaxIncome": 100],
            statementCurrency: "CAD", price: 10, quoteCurrency: "CAD", usdToCad: nil)
        XCTAssertNil(input.ebit)
    }

    /// A U.S.-dollar reporter with a Canadian price: amounts scale by the rate, the share count doesn't.
    /// EBIT is (100 + 20 − 10) × 1.35 = 148.5.
    func testUSDStatementsScaleToCADExceptShares() {
        let latest: [String: Double] = [
            "annualPretaxIncome": 100, "annualInterestExpense": 20, "annualInterestIncome": 10,
            "annualTotalDebt": 50, "annualCashCashEquivalentsAndShortTermInvestments": 10,
            "annualCurrentAssets": 40, "annualCurrentLiabilities": 20,
            "annualCurrentDebtAndCapitalLeaseObligation": 5, "annualNetPPE": 30,
            "annualOtherIncomeExpense": 4, "annualDilutedAverageShares": 1000
        ]
        let input = MagicFormulaRunner.makeInputs(
            symbol: "B.TO", name: "B", latest: latest,
            statementCurrency: "USD", price: 10, quoteCurrency: "CAD", usdToCad: 1.35)

        XCTAssertEqual(input.ebit ?? .nan, 148.5, accuracy: 1e-9)         // 110 × 1.35
        XCTAssertEqual(input.totalDebt ?? .nan, 67.5, accuracy: 1e-9)     // 50 × 1.35
        XCTAssertEqual(input.cash ?? .nan, 13.5, accuracy: 1e-9)
        XCTAssertEqual(input.currentAssets ?? .nan, 54, accuracy: 1e-9)
        XCTAssertEqual(input.currentLiabilities ?? .nan, 27, accuracy: 1e-9)
        XCTAssertEqual(input.currentDebt ?? .nan, 6.75, accuracy: 1e-9)
        XCTAssertEqual(input.netPPE ?? .nan, 40.5, accuracy: 1e-9)
        XCTAssertEqual(input.otherIncome ?? .nan, 5.4, accuracy: 1e-9)
        XCTAssertEqual(input.dilutedShares ?? .nan, 1000, accuracy: 1e-9)  // a count, not an amount
        XCTAssertEqual(input.statementCurrency, "CAD")                     // now in the price currency
    }

    /// A pair the app can't convert keeps its own currency and unscaled amounts, so the ranker excludes it.
    func testUnsupportedCurrencyPairKeepsTheStatementCurrency() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "C.TO", name: "C",
            latest: ["annualPretaxIncome": 100, "annualInterestExpense": 20, "annualInterestIncome": 0,
                     "annualTotalDebt": 50, "annualDilutedAverageShares": 1000],
            statementCurrency: "EUR", price: 10, quoteCurrency: "CAD", usdToCad: 1.35)

        XCTAssertEqual(input.statementCurrency, "EUR")
        XCTAssertEqual(input.ebit ?? .nan, 120, accuracy: 1e-9)
        XCTAssertEqual(input.totalDebt ?? .nan, 50, accuracy: 1e-9)
        let ranking = MagicFormula.rank([input])
        XCTAssertEqual(ranking.excluded.first?.reason, "Statements in EUR, price in CAD, not converted")
    }

    func testMissingStatementsGiveAnUnavailableInput() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "D.TO", name: "D", latest: nil,
            statementCurrency: nil, price: 10, quoteCurrency: "CAD", usdToCad: nil)
        XCTAssertFalse(input.statementsAvailable)
        XCTAssertEqual(MagicFormula.rank([input]).excluded.first?.reason, "Annual statements unavailable")
    }

    // MARK: Factor ranking inputs

    /// Hand-worked: equity 60 over market value 20 × 10 = 200 gives 0.3.
    func testBookToMarketUsesPriceTimesShares() {
        let input = FactorUniverseRunner.makeInputs(
            symbol: "A.TO", name: "A",
            latest: ["annualStockholdersEquity": 60, "annualDilutedAverageShares": 10],
            prior: nil, statementCurrency: "CAD", currency: "CAD", price: 20, candles: [], usdToCad: nil)
        XCTAssertEqual(input.bookToMarket ?? .nan, 0.3, accuracy: 1e-9)
    }

    /// U.S.-dollar equity is converted into CAD before it's divided by the CAD market value: 81 ÷ 200.
    func testUSDEquityIsConvertedBeforeTheRatio() {
        let input = FactorUniverseRunner.makeInputs(
            symbol: "B.TO", name: "B",
            latest: ["annualStockholdersEquity": 60, "annualDilutedAverageShares": 10],
            prior: nil, statementCurrency: "USD", currency: "CAD", price: 20,
            candles: [], usdToCad: 1.35)
        XCTAssertEqual(input.bookToMarket ?? .nan, 0.405, accuracy: 1e-9)
    }

    /// An unsupported pair drops only book-to-market. Gross profitability and accruals are ratios
    /// within one currency, so they're still computed.
    func testUnsupportedPairDropsOnlyBookToMarket() {
        let latest: [String: Double] = [
            "annualStockholdersEquity": 60, "annualDilutedAverageShares": 10,
            "annualGrossProfit": 80, "annualTotalAssets": 100,
            "annualNetIncome": 10, "annualOperatingCashFlow": 15
        ]
        let input = FactorUniverseRunner.makeInputs(
            symbol: "C.TO", name: "C", latest: latest, prior: ["annualTotalAssets": 90],
            statementCurrency: "EUR", currency: "CAD", price: 20, candles: [], usdToCad: 1.35)

        XCTAssertNil(input.bookToMarket)
        XCTAssertEqual(input.grossProfitability ?? .nan, 0.8, accuracy: 1e-9)
        XCTAssertEqual(input.accruals ?? .nan, -5.0 / 95.0, accuracy: 1e-9)
    }

    /// Accruals average assets over two years, so without the prior year they're left out.
    func testAccrualsNeedThePriorYear() {
        let latest: [String: Double] = [
            "annualNetIncome": 10, "annualOperatingCashFlow": 15, "annualTotalAssets": 100
        ]
        let input = FactorUniverseRunner.makeInputs(
            symbol: "D.TO", name: "D", latest: latest, prior: nil,
            statementCurrency: "CAD", currency: "CAD", price: 20, candles: [], usdToCad: nil)
        XCTAssertNil(input.accruals)
    }

    func testMissingStatementsGiveAnUnavailableFactorInput() {
        let input = FactorUniverseRunner.makeInputs(
            symbol: "E.TO", name: "E", latest: nil, prior: nil,
            statementCurrency: nil, currency: "CAD", price: 20, candles: [], usdToCad: nil)
        XCTAssertFalse(input.statementsAvailable)
        XCTAssertNil(input.bookToMarket)
        XCTAssertEqual(FactorScreen.rank([input]).excluded.first?.reason, "Annual statements unavailable")
    }

    // MARK: Splits after the statements

    /// Granite REIT split 3-for-1 on 24 Nov 2026, and Yahoo's share count was still from December 2025.
    func testSplitAfterTheStatementsLeavesOutMarketValue() throws {
        let json = Data("""
        {"chart":{"result":[{"meta":{"symbol":"GRT-UN.TO","regularMarketPrice":29.32},"timestamp":[1795530600],
        "events":{"splits":{"1795530600":{"date":1795530600,"numerator":3,"denominator":1,"splitRatio":"3:1"}}},
        "indicators":{"quote":[{"open":[29],"high":[30],"low":[28],"close":[29.32],"volume":[1]}]}}]}}
        """.utf8)
        let result = try XCTUnwrap(JSONDecoder().decode(ChartResponse.self, from: json).chart.result?.first)
        let split = Date(timeIntervalSince1970: try XCTUnwrap(result.events?.splits?.values.first?.date))
        XCTAssertTrue(AnnualYears.split(split, after: "2025-12-31"))
        XCTAssertFalse(AnnualYears.split(split, after: "2026-12-31"))
        XCTAssertFalse(AnnualYears.split(nil, after: "2025-12-31"))

        let latest = ["annualStockholdersEquity": 100.0, "annualDilutedAverageShares": 10, "annualPretaxIncome": 5]
        func value(_ split: Bool) -> Double? {
            FactorUniverseRunner.makeInputs(symbol: "G.TO", name: "G", latest: latest, prior: nil, statementCurrency: "CAD",
                                            currency: "CAD", price: 20, candles: [], usdToCad: nil,
                                            splitSinceStatements: split).bookToMarket
        }
        XCTAssertEqual(value(false) ?? .nan, 0.5, accuracy: 1e-9)
        XCTAssertNil(value(true))
        let magic = MagicFormulaRunner.makeInputs(symbol: "G.TO", name: "G", latest: latest, statementCurrency: "CAD",
                                                  price: 20, quoteCurrency: "CAD", usdToCad: nil, fallbackShares: 30,
                                                  splitSinceStatements: true)
        XCTAssertNil(magic.dilutedShares)
        XCTAssertEqual(MagicFormula.rank([magic]).excluded.first?.reason.contains("split"), true)
    }

    // MARK: Shared chart snapshot

    /// The one-year chart is cached as JSON for an hour, so it has to survive a round trip.
    func testChartSnapshotRoundTripsThroughTheCache() throws {
        let quote = Quote(symbol: "A.TO", shortName: "Alpha", currency: "CAD", price: 20,
                          previousClose: 19.5, exchange: "TOR", asOf: Date(timeIntervalSince1970: 1_000))
        let candles = [Candle(date: Date(timeIntervalSince1970: 500), open: 19, high: 21,
                              low: 18.5, close: 20, volume: 1_000)]
        let snapshot = UniverseChart.Snapshot(candles: candles, quote: quote)

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(UniverseChart.Snapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }
}
