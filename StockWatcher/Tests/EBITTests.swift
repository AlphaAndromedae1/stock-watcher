import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The EBIT rule, and the places that use it. EBIT is pre-tax income, plus interest expense, less interest
/// income. Where a reported figure is missing, the net interest figure fills the gap and the result is flagged.
final class EBITTests: XCTestCase {

    /// Reported expense and income are both used, and the result isn't flagged. 100 + 20 − 15 = 105.
    func testReportedExpenseAndIncomeGiveTheTextbookEBIT() {
        let e = EBIT.estimate(pretax: 100, interestExpense: 20, interestExpenseNonOperating: nil,
                              interestIncome: 15, netNonOperatingInterest: nil)
        XCTAssertEqual(e?.ebit ?? .nan, 105, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, false)
    }

    /// With no reported expense, the non-operating interest field for the same year stands in. Weston's 2025
    /// figures: 3,607 + 1,144 − 58 = 4,693. Nothing is estimated.
    func testNonOperatingExpenseStandsInForTheSameYear() {
        let e = EBIT.estimate(pretax: 3607, interestExpense: nil, interestExpenseNonOperating: 1144,
                              interestIncome: 58, netNonOperatingInterest: -1493)
        XCTAssertEqual(e?.ebit ?? .nan, 4693, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, false)
    }

    /// Reported expense but no income: income = net + expense = 110, so EBIT = 200 + 100 − 110 = 190. Flagged.
    func testMissingIncomeIsDerivedFromNetAndFlagged() {
        let e = EBIT.estimate(pretax: 200, interestExpense: 100, interestExpenseNonOperating: nil,
                              interestIncome: nil, netNonOperatingInterest: 10)
        XCTAssertEqual(e?.ebit ?? .nan, 190, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, true)
    }

    /// Expense is reported but neither income nor net is, so interest income can't be removed. The name stays unavailable.
    func testMissingIncomeAndNetGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: 200, interestExpense: 100, interestExpenseNonOperating: nil,
                                   interestIncome: nil, netNonOperatingInterest: nil))
    }

    /// Shopify's 2025 figures: no expense reported, and 331 of interest income. 1,509 − 331 = 1,178, flagged.
    func testReportedIncomeIsRemovedWhenExpenseIsMissing() {
        let e = EBIT.estimate(pretax: 1509, interestExpense: nil, interestExpenseNonOperating: nil,
                              interestIncome: 331, netNonOperatingInterest: 331)
        XCTAssertEqual(e?.ebit ?? .nan, 1178, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, true)
    }

    /// Kinaxis's 2025 figures: no expense and no income, but net interest of +11. 93 − 11 = 82, flagged.
    func testNetIncomeAloneIsRemovedAndFlagged() {
        let e = EBIT.estimate(pretax: 93, interestExpense: nil, interestExpenseNonOperating: nil,
                              interestIncome: nil, netNonOperatingInterest: 11)
        XCTAssertEqual(e?.ebit ?? .nan, 82, accuracy: 1e-9)
        XCTAssertEqual(e?.estimated, true)
    }

    /// A net expense with no reported expense or income can't be removed from pre-tax income, so the name stays unavailable.
    func testNetExpenseWithNothingElseGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: 93, interestExpense: nil, interestExpenseNonOperating: nil,
                                   interestIncome: nil, netNonOperatingInterest: -11))
    }

    func testMissingNetFieldGivesNilWhenNothingElseIsReported() {
        XCTAssertNil(EBIT.estimate(pretax: 93, interestExpense: nil, interestExpenseNonOperating: nil,
                                   interestIncome: nil, netNonOperatingInterest: nil))
    }

    func testMissingPretaxGivesNil() {
        XCTAssertNil(EBIT.estimate(pretax: nil, interestExpense: 20, interestExpenseNonOperating: nil,
                                   interestIncome: 5, netNonOperatingInterest: nil))
    }

    // MARK: Magic Formula inputs

    /// The builder converts the net interest figure with the other amounts, and flags the row.
    /// USD (100 − 10) at 1.35 gives 121.5.
    func testBuilderConvertsAndFlagsTheNetFallback() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "SHOP.TO", name: "Shop",
            latest: ["annualPretaxIncome": 100, "annualNetNonOperatingInterestIncomeExpense": 10,
                     "annualDilutedAverageShares": 1000],
            statementCurrency: "USD", price: 10, quoteCurrency: "CAD", usdToCad: 1.35)

        XCTAssertEqual(input.ebit ?? .nan, (100 - 10) * 1.35, accuracy: 1e-9)
        XCTAssertTrue(input.ebitEstimated)
    }

    /// Reported interest income is removed from a name's EBIT, and the figure is reported, so it isn't flagged.
    func testBuilderRemovesReportedInterestIncome() {
        let input = MagicFormulaRunner.makeInputs(
            symbol: "A.TO", name: "A",
            latest: ["annualPretaxIncome": 100, "annualInterestExpense": 20, "annualInterestIncome": 15,
                     "annualNetNonOperatingInterestIncomeExpense": 5],
            statementCurrency: "CAD", price: 10, quoteCurrency: "CAD", usdToCad: nil)

        XCTAssertEqual(input.ebit ?? .nan, 105, accuracy: 1e-9)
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

    /// Altman uses the same rule. With only net interest income of 20, EBIT is 100 − 20 = 80, flagged.
    func testAltmanUsesTheSharedEBITRuleAndFlagsIt() {
        let values: [String: Double] = [
            "annualCurrentAssets": 100, "annualCurrentLiabilities": 50, "annualTotalAssets": 300,
            "annualRetainedEarnings": 60, "annualStockholdersEquity": 150,
            "annualTotalLiabilitiesNetMinorityInterest": 150,
            "annualPretaxIncome": 100, "annualNetNonOperatingInterestIncomeExpense": 20
        ]
        let score = Altman.zScore([AnnualYear(asOf: "2025-12-31", values: values)])
        XCTAssertEqual(score?.ebit ?? .nan, 80, accuracy: 1e-9)
        XCTAssertEqual(score?.ebitEstimated, true)
    }

    /// Reported expense and income are both used, so Altman's EBIT is 100 + 20 − 15 = 105, and it isn't flagged.
    func testAltmanRemovesReportedInterestIncome() {
        let values: [String: Double] = [
            "annualCurrentAssets": 100, "annualCurrentLiabilities": 50, "annualTotalAssets": 300,
            "annualRetainedEarnings": 60, "annualStockholdersEquity": 150,
            "annualTotalLiabilitiesNetMinorityInterest": 150, "annualPretaxIncome": 100,
            "annualInterestExpense": 20, "annualInterestIncome": 15
        ]
        let score = Altman.zScore([AnnualYear(asOf: "2025-12-31", values: values)])
        XCTAssertEqual(score?.ebit ?? .nan, 105, accuracy: 1e-9)
        XCTAssertEqual(score?.ebitEstimated, false)
    }

    /// With no interest figure of any kind, Altman still has no EBIT, so it stays unavailable.
    func testAltmanStaysUnavailableWithoutAnyInterestFigure() {
        let values: [String: Double] = [
            "annualCurrentAssets": 100, "annualCurrentLiabilities": 50, "annualTotalAssets": 300,
            "annualRetainedEarnings": 60, "annualStockholdersEquity": 150,
            "annualTotalLiabilitiesNetMinorityInterest": 150, "annualPretaxIncome": 100
        ]
        XCTAssertNil(Altman.zScore([AnnualYear(asOf: "2025-12-31", values: values)]))
    }
}
