import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

final class MagicFormulaTests: XCTestCase {

    private func inputs(_ symbol: String, price: Double, shares: Double, ebit: Double,
                        debt: Double = 0, cash: Double = 0, ca: Double, cl: Double,
                        currentDebt: Double = 0, ppe: Double) -> MagicInputs {
        MagicInputs(symbol: symbol, name: symbol, statementsAvailable: true, price: price,
                    dilutedShares: shares, ebit: ebit, totalDebt: debt, cash: cash,
                    currentAssets: ca, currentLiabilities: cl, currentDebt: currentDebt,
                    netPPE: ppe)
    }

    /// Hand-worked:
    /// A: market cap 100, EV 100, yield 20/100 = 0.20; capital 20 + 30 = 50, return 0.40.
    /// B: market cap 100, EV 100 + 50 - 10 = 140, yield 30/140 = 0.214;
    ///    capital (40 - 10) - 20 + 40 = 50, return 0.60.
    /// C: market cap 500, EV 500, yield 0.05; capital 0 + 10 = 10, return 2.50.
    /// Yield ranks: B 1, A 2, C 3. Return ranks: C 1, B 2, A 3.
    /// Combined sums: A 5, B 3, C 4, so the order is B, C, A.
    func testRankCombinesEarningsYieldAndReturnOnCapital() {
        let items = [
            inputs("A", price: 10, shares: 10, ebit: 20, ca: 50, cl: 30, ppe: 30),
            inputs("B", price: 10, shares: 10, ebit: 30, debt: 50, cash: 10, ca: 40, cl: 20, ppe: 40),
            inputs("C", price: 5, shares: 100, ebit: 25, ca: 20, cl: 20, ppe: 10)
        ]
        let ranking = MagicFormula.rank(items, savedAt: Date(timeIntervalSince1970: 0))

        XCTAssertEqual(ranking.rows.map(\.symbol), ["B", "C", "A"])
        XCTAssertEqual(ranking.rows.map(\.rank), [1, 2, 3])

        let a = ranking.rows.first { $0.symbol == "A" }
        XCTAssertEqual(a?.yieldRank, 2)
        XCTAssertEqual(a?.capitalRank, 3)
        XCTAssertEqual(a?.returnOnCapital ?? -1, 0.4, accuracy: 1e-9)

        let b = ranking.rows.first { $0.symbol == "B" }
        XCTAssertEqual(b?.earningsYield ?? -1, 30.0 / 140.0, accuracy: 1e-9)
        XCTAssertEqual(b?.marketCap ?? -1, 100, accuracy: 1e-9)
    }

    func testExcludesNonPositiveEbitAndMissingStatements() {
        let items = [
            inputs("D", price: 10, shares: 10, ebit: -5, ca: 50, cl: 30, ppe: 30),
            MagicInputs(symbol: "E", name: "E", statementsAvailable: false, price: 10,
                        dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0, currentAssets: 50,
                        currentLiabilities: 30, currentDebt: 0, netPPE: 30)
        ]
        let ranking = MagicFormula.rank(items)

        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertEqual(ranking.excluded.map(\.symbol), ["D", "E"])
        XCTAssertEqual(ranking.excluded.first?.reason, "EBIT not positive")
        XCTAssertEqual(ranking.universeSize, 2)
    }

    /// Other income of 8 against EBIT of 20 is 40%, above the 20% threshold, so the name is
    /// excluded. Other income of 3 is 15%, so the name stays in the ranking. A U.S.-dollar
    /// statement against a Canadian price is excluded because it wasn't converted.
    func testExcludesInflatedEbitAndUnconvertedCurrency() {
        let inflated = MagicInputs(symbol: "G", name: "G", statementsAvailable: true, price: 10,
                                   dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                                   currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                                   netPPE: 30, statementCurrency: "CAD", quoteCurrency: "CAD",
                                   otherIncome: 8)
        let modest = MagicInputs(symbol: "I", name: "I", statementsAvailable: true, price: 10,
                                 dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                                 currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                                 netPPE: 30, statementCurrency: "CAD", quoteCurrency: "CAD",
                                 otherIncome: 3)
        let usd = MagicInputs(symbol: "H", name: "H", statementsAvailable: true, price: 10,
                              dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                              currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                              netPPE: 30, statementCurrency: "USD", quoteCurrency: "CAD",
                              otherIncome: nil)

        let ranking = MagicFormula.rank([inflated, modest, usd])

        XCTAssertEqual(ranking.rows.map(\.symbol), ["I"])
        XCTAssertEqual(ranking.excluded.map(\.symbol), ["G", "H"])
        XCTAssertTrue(ranking.excluded.first?.reason.contains("40%") ?? false)
        XCTAssertEqual(ranking.excluded.last?.reason, "Statements in USD, price in CAD, not converted")
    }

    func testGoldMinersAreIdentified() {
        XCTAssertTrue(MagicFormula.isGoldMiner("K.TO"))
        XCTAssertTrue(MagicFormula.isGoldMiner("ABX.TO"))
        XCTAssertFalse(MagicFormula.isGoldMiner("RY.TO"))
        XCTAssertFalse(MagicFormula.isGoldMiner("TECK-B.TO"))
    }

    /// CGI would rank on these numbers, but it is excluded by a documented judgment.
    func testManualExclusionIsReportedWithItsReason() {
        let cgi = MagicInputs(symbol: "GIB-A.TO", name: "CGI", statementsAvailable: true, price: 10,
                              dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                              currentAssets: 50, currentLiabilities: 30, currentDebt: 0,
                              netPPE: 30, statementCurrency: "CAD", quoteCurrency: "CAD",
                              otherIncome: 0)

        let ranking = MagicFormula.rank([cgi])

        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertEqual(ranking.excluded.first?.symbol, "GIB-A.TO")
        XCTAssertTrue(ranking.excluded.first?.reason.contains("Client funds") ?? false)
    }

    /// Return on capital is EBIT ÷ capital, so a sliver of capital gives a meaningless return. Capital under 1% of
    /// enterprise value (here 0.5 against 100) excludes the name rather than ranking it on that return.
    func testTinyInvestedCapitalExcludesTheName() {
        let tiny = MagicInputs(symbol: "KXS.TO", name: "Kinaxis", statementsAvailable: true, price: 10,
                               dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                               currentAssets: 30, currentLiabilities: 30, currentDebt: 0,
                               netPPE: 0.5, statementCurrency: "CAD", quoteCurrency: "CAD",
                               otherIncome: 0)
        let ranking = MagicFormula.rank([tiny])
        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertTrue(ranking.excluded.first?.reason.contains("1% of enterprise value") ?? false)
    }

    /// Negative working capital counts as zero, so the capital base is net PP&E alone. Current liabilities exceed
    /// current assets by 20 and PP&E is 20, so capital is 20 (not 0), and the return is 20 ÷ 20 = 1.0.
    func testNegativeWorkingCapitalCountsAsZero() {
        let item = MagicInputs(symbol: "CSU.TO", name: "CSU", statementsAvailable: true, price: 10,
                               dilutedShares: 10, ebit: 20, totalDebt: 0, cash: 0,
                               currentAssets: 20, currentLiabilities: 40, currentDebt: 0,
                               netPPE: 20, statementCurrency: "CAD", quoteCurrency: "CAD",
                               otherIncome: 0)
        let ranking = MagicFormula.rank([item])
        XCTAssertTrue(ranking.excluded.isEmpty)
        XCTAssertEqual(ranking.rows.first?.returnOnCapital ?? -1, 1.0, accuracy: 1e-9)
    }

    /// Greenblatt's universe here is the catalog minus financials: 69 catalog names less 14 banks and insurers,
    /// which is 55 (NVEI.TO was removed earlier, ARX.TO and BIP-UN.TO as new listings with too little history, and BEP-UN.TO
    /// when its units became BEP.TO shares in December 2026).
    func testUniverseIsTheFiftyFiveNonFinancialNames() {
        let universe = MagicFormula.universe
        XCTAssertEqual(universe.count, 55)
        XCTAssertFalse(universe.contains { $0.sector == "Financials" })
        XCTAssertFalse(universe.contains { $0.symbol == "RY.TO" })
    }

    /// A name that passes every check: market cap 100, EV 100, capital 50, EBIT 20. Each test overrides
    /// the one field it is checking, so every other check still passes.
    private func make(_ symbol: String, price: Double? = 10, shares: Double? = 10, ebit: Double? = 20,
                      debt: Double? = 0, cash: Double? = 0, ca: Double? = 50, cl: Double? = 30,
                      currentDebt: Double? = 0, ppe: Double? = 30, other: Double? = nil) -> MagicInputs {
        MagicInputs(symbol: symbol, name: symbol, statementsAvailable: true, price: price,
                    dilutedShares: shares, ebit: ebit, totalDebt: debt, cash: cash,
                    currentAssets: ca, currentLiabilities: cl, currentDebt: currentDebt,
                    netPPE: ppe, otherIncome: other)
    }

    /// Each of these fails one check, and each is excluded with its own reason.
    func testEachMissingOrNonPositiveInputIsExcludedWithItsReason() {
        let items = [
            make("NP", price: nil),
            make("NS", shares: nil),
            make("NE", ebit: nil),
            make("NB", ca: nil),
            make("EV", cash: 150),                 // EV = 100 + 0 − 150 = −50
            make("IC", ca: 10, cl: 30, ppe: 0)     // capital = (10 − 30) + 0 = −20
        ]
        let ranking = MagicFormula.rank(items)

        XCTAssertTrue(ranking.rows.isEmpty)
        let reasons = Dictionary(uniqueKeysWithValues: ranking.excluded.map { ($0.symbol, $0.reason) })
        XCTAssertEqual(reasons["NP"], "No current price")
        XCTAssertEqual(reasons["NS"], "Share count missing")
        XCTAssertEqual(reasons["NE"], "EBIT unavailable (pre-tax income or interest not reported)")
        XCTAssertEqual(reasons["NB"], "Balance sheet incomplete")
        XCTAssertEqual(reasons["EV"], "Enterprise value not positive")
        XCTAssertEqual(reasons["IC"], "Invested capital not positive")
    }

    /// When the statements don't load, every name is excluded, and that run must not count as usable, so it isn't saved.
    func testRunWithNoStatementsIsNotUsable() {
        let items = ["A", "B", "C"].map { symbol in
            MagicInputs(symbol: symbol, name: symbol, statementsAvailable: false, price: 10,
                        dilutedShares: 10, ebit: nil, totalDebt: nil, cash: nil,
                        currentAssets: nil, currentLiabilities: nil, currentDebt: nil, netPPE: nil)
        }
        let ranking = MagicFormula.rank(items)

        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertEqual(ranking.excluded.count, 3)
        XCTAssertFalse(MagicFormula.isUsable(ranking))
    }

    /// When the latest year has no share count, the share count's own newest value is used.
    func testShareCountFallsBackToItsNewestValue() {
        let inputs = MagicFormulaRunner.makeInputs(
            symbol: "X.TO", name: "X", latest: ["annualPretaxIncome": 100], statementCurrency: "CAD",
            price: 10, quoteCurrency: "CAD", usdToCad: nil, fallbackShares: 500,
            sharesDiagnosis: "newest count is dated 2025-12-31")

        XCTAssertEqual(inputs.dilutedShares, 500)
        XCTAssertEqual(inputs.sharesDiagnosis, "newest count is dated 2025-12-31")
    }

    /// A name with no share count at all says why in its exclusion reason.
    func testMissingShareCountReasonSaysWhy() {
        let item = MagicInputs(symbol: "S", name: "S", statementsAvailable: true, price: 10,
                               dilutedShares: nil, ebit: 20, totalDebt: 0, cash: 0,
                               currentAssets: 50, currentLiabilities: 30, currentDebt: 0, netPPE: 30,
                               sharesDiagnosis: "Yahoo reports no diluted share count for this name")
        let ranking = MagicFormula.rank([item])

        XCTAssertEqual(ranking.excluded.first?.reason,
                       "Share count missing (Yahoo reports no diluted share count for this name)")
    }

    /// Three ranked names is the smallest usable ranking, so a run with three rows counts.
    func testThreeRankedNamesAreUsable() {
        let items = [
            make("A", ebit: 20), make("B", ebit: 30), make("C", ebit: 40)
        ]
        let ranking = MagicFormula.rank(items)

        XCTAssertEqual(ranking.rows.count, 3)
        XCTAssertTrue(MagicFormula.isUsable(ranking))
    }

    /// Other income of exactly 20% of EBIT is excluded, because the rule is 20% or more. Just below it stays.
    func testTwentyPercentOtherIncomeIsExcludedAndJustBelowIsKept() {
        let atLimit = make("L", ebit: 20, other: 4)     // 4 ÷ 20 = 20%
        let below = make("U", ebit: 20, other: 3.8)     // 3.8 ÷ 20 = 19%

        let ranking = MagicFormula.rank([atLimit, below])

        XCTAssertEqual(ranking.rows.map(\.symbol), ["U"])
        XCTAssertTrue(ranking.excluded.first { $0.symbol == "L" }?.reason.contains("20%") ?? false)
    }

    /// X has the higher earnings yield (0.30 against 0.20), and Y the higher return on capital (0.50 against 0.30).
    /// Their rank sums are both 3, so the tie goes to the higher earnings yield, which is X.
    func testRankSumTieIsBrokenByEarningsYield() {
        let x = make("X", ebit: 30, ca: 100, cl: 0, ppe: 0)
        let y = make("Y", ebit: 20, ca: 40, cl: 0, ppe: 0)

        let ranking = MagicFormula.rank([y, x])

        XCTAssertEqual(ranking.rows.map(\.symbol), ["X", "Y"])
        XCTAssertEqual(ranking.rows[0].yieldRank, 1)
        XCTAssertEqual(ranking.rows[1].capitalRank, 1)
    }

    /// The ranking is cached as JSON, so it has to survive a round trip, including exclusions.
    func testRankingRoundTripsThroughTheCache() throws {
        let ranking = MagicFormula.rank([make("A"), make("G", other: 8)], savedAt: Date(timeIntervalSince1970: 1_000))

        let data = try JSONEncoder().encode(ranking)
        let decoded = try JSONDecoder().decode(MagicRanking.self, from: data)
        XCTAssertEqual(decoded, ranking)
        XCTAssertEqual(decoded.excluded.count, 1)
    }
}
