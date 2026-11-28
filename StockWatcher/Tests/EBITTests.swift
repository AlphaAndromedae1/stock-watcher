import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The EBIT rule, and the places that use it. Pre-tax income plus interest expense is the usual build.
/// When no interest expense is reported, the net interest figure can stand in, but only if it's income.
final class EBITTests: XCTestCase {

    /// Reported interest expense is used as it is, and it isn't flagged.
    func testReportedInterestIsUsedAndNotFlagged() {
        let e = EBIT.estimate(pretax: 100, interestExpense: 20, interestExpenseNonOperating: 30,
                              netNonOperatingInterest: -20)
        XCTAssertEqual(e?.ebit ?? .nan, 120, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, false)
    }

    /// With no reported interest expense, the non-operating interest field for the same year stands in.
    /// It's reported, so it isn't flagged. Weston's 2025 figures: 3,607 + 1,144 = 4,751.
    func testNonOperatingInterestIsTheFallback() {
        let e = EBIT.estimate(pretax: 3607, interestExpense: nil, interestExpenseNonOperating: 1144,
                              netNonOperatingInterest: -1493)
        XCTAssertEqual(e?.ebit ?? .nan, 4751, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, false)
    }

    /// Shopify's 2025 figures: no interest expense, and 331 of net interest income. 1,509 less 331 is 1,178,
    /// flagged as an estimate.
    func testNetInterestIncomeIsRemovedAndFlagged() {
        let e = EBIT.estimate(pretax: 1509, interestExpense: nil, interestExpenseNonOperating: nil,
                              netNonOperatingInterest: 331)
        XCTAssertEqual(e?.ebit ?? .nan, 1178, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, true)
    }

    /// A net interest expense can't be removed from pre-tax income to give EBIT, so the name stays unavailable.
    func testNetInterestExpenseWithoutReportedInterestGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: 93, interestExpense: nil, interestExpenseNonOperating: nil,
                                   netNonOperatingInterest: -11))
    }

    func testMissingNetFieldGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: 93, interestExpense: nil, interestExpenseNonOperating: nil,
                                   netNonOperatingInterest: nil))
    }

    func testMissingPretaxGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: nil, interestExpense: 20, interestExpenseNonOperating: nil,
                                   netNonOperatingInterest: nil))
    }

    // MARK: Magic Formula inputs

    /// The builder converts the net interest figure with the other amounts, and flags the row.
    /// USD 100 less 10 at 1.35 gives 121.5.
    func testBuilderConvertsAndFlagsTheNetInterestFallback() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "SHOP.TO", name: "Shop",
            latest: ["annualPretaxIncome": 100, "annualNetNonOperatingInterestIncomeExpense": 10,
                     "annualDilutedAverageShares": 1000],
            statementCurrency: "USD", price: 10, quoteCurrency: "CAD", usdToCad: 1.35)

        XCTAssertEqual(input.ebit ?? .nan, (100 - 10) * 1.35, accuracy: 1e-9)
        XCTAssertTrue(input.ebitEstimated)
    }

    func testBuilderDoesNotFlagReportedInterest() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "A.TO", name: "A",
            latest: ["annualPretaxIncome": 100, "annualInterestExpense": 20,
                     "annualNetNonOperatingInterestIncomeExpense": 10],
            statementCurrency: "CAD", price: 10, quoteCurrency: "CAD", usdToCad: nil)

        XCTAssertEqual(input.ebit ?? .nan, 120, accuracy: 1e-9)
        XCTAssertFalse(input.ebitEstimated)
    }

    /// The flag reaches the ranked row, so the card can label it. Rows without it carry nothing.
    func testEstimatedFlagReachesTheRankedRow() {
        let estimated = MagicInputs(symbol: "E.TO", name: "E", statementsAvailable: true, price: 10,
                                    dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                                    currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                                    netPPE: 30, ebitEstimated: true)
        let reported = MagicInputs(symbol: "R.TO", name: "R", statementsAvailable: true, price: 10,
                                   dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                                   currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                                   netPPE: 30)

        let ranking = MagicFormula.rank([estimated, reported])

        XCTAssertEqual(ranking.rows.first { $0.symbol == "E.TO" }?.ebitEstimated, true)
        XCTAssertNil(ranking.rows.first { $0.symbol == "R.TO" }?.ebitEstimated)
    }

    // MARK: Altman

    /// Altman uses the same rule. EBIT is 100 less 20, so 80.
    func testAltmanUsesTheSharedEBITRule() {
        let values: [String: Double] = [
            "annualCurrentAssets": 100, "annualCurrentLiabilities": 50, "annualTotalAssets": 300,
            "annualRetainedEarnings": 60, "annualStockholdersEquity": 150,
            "annualTotalLiabilitiesNetMinorityInterest": 150,
            "annualPretaxIncome": 100, "annualNetNonOperatingInterestIncomeExpense": 20
        ]
        let score = Altman.zScore([AnnualYear(asOf: "2025-12-31", values: values)])
        XCTAssertNotNil(score)
        XCTAssertEqual(score?.ebit ?? .nan, 80, accuracy: 1e-9)
    }

    /// With no interest figure of either kind, Altman still has no EBIT, so it stays unavailable.
    func testAltmanStaysUnavailableWithoutAnyInterestFigure() {
        let values: [String: Double] = [
            "annualCurrentAssets": 100, "annualCurrentLiabilities": 50, "annualTotalAssets": 300,
            "annualRetainedEarnings": 60, "annualStockholdersEquity": 150,
            "annualTotalLiabilitiesNetMinorityInterest": 150, "annualPretaxIncome": 100
        ]
        XCTAssertNil(Altman.zScore([AnnualYear(asOf: "2025-12-31", values: values)]))
    }
}
