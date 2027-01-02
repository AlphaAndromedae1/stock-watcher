import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The fundamentals health score. It should judge a company on what it earns and owns, judged against its
/// sector. Dividend yield, beta, short interest and insider trades are context, not quality.
final class FundamentalHealthTests: XCTestCase {

    /// Five scored checks, all good: P/E 15, margin 20%, ROE 25%, debt/equity 0.4, revenue growth 12%.
    private func base() -> Fundamentals {
        var f = Fundamentals()
        f.trailingPE = 15
        f.profitMargin = 0.2
        f.returnOnEquity = 0.25
        f.debtToEquity = 40
        f.revenueGrowth = 0.12
        return f
    }

    private func check(_ title: String, in f: Fundamentals, peerMedianPE: Double? = nil) -> FundamentalAnalyzer.Check? {
        FundamentalAnalyzer.evaluate(f, peerMedianPE: peerMedianPE).first { $0.title == title }
    }

    func testDividendYieldIsShownButNotScored() {
        var f = base()
        let without = FundamentalAnalyzer.healthScore(f)
        f.dividendYield = 0.05
        XCTAssertEqual(FundamentalAnalyzer.healthScore(f), without)
        XCTAssertEqual(check("Dividend yield", in: f)?.scored, false)
    }

    func testBetaAndShortInterestAreNotScored() {
        var f = base()
        let without = FundamentalAnalyzer.healthScore(f)
        f.beta = 2.0
        f.shortPercentOfFloat = 0.2
        XCTAssertEqual(FundamentalAnalyzer.healthScore(f), without)
        XCTAssertEqual(check("Volatility (beta)", in: f)?.scored, false)
        XCTAssertEqual(check("Short interest", in: f)?.scored, false)
    }

    /// A P/E of 30 against a sector median of 25 is a 20% premium, which is fair. At or below the median, it's good.
    func testPERatingFollowsThePeerMedian() {
        var f = base()
        f.trailingPE = 30
        XCTAssertEqual(check("Valuation (P/E)", in: f, peerMedianPE: 25)?.verdict, .fair)
        XCTAssertEqual(check("Valuation (P/E)", in: f, peerMedianPE: 40)?.verdict, .good)
        XCTAssertEqual(check("Valuation (P/E)", in: f, peerMedianPE: 20)?.verdict, .weak)
    }

    /// Without enough peers, the P/E falls back to the fixed bands. 30 is fair under 35.
    func testPEFallsBackToFixedBandsWithoutPeers() {
        var f = base()
        f.trailingPE = 30
        let c = check("Valuation (P/E)", in: f)
        XCTAssertEqual(c?.verdict, .fair)
        XCTAssertTrue(c?.detail.contains("fixed bands") ?? false)
    }

    /// The same P/E scores differently against a dear sector than against a cheap one.
    func testSectorMedianChangesTheHealthScore() {
        var f = base()
        f.trailingPE = 30
        let againstCheapPeers = FundamentalAnalyzer.healthScore(f, peerMedianPE: 20)
        let againstDearPeers = FundamentalAnalyzer.healthScore(f, peerMedianPE: 40)
        XCTAssertNotNil(againstCheapPeers)
        XCTAssertNotNil(againstDearPeers)
        XCTAssertLessThan(againstCheapPeers ?? 100, againstDearPeers ?? 0)
    }

    /// One or two scored checks would let a single reading decide the score, so no score is shown.
    func testHealthScoreNeedsThreeScoredChecks() {
        var f = Fundamentals()
        f.trailingPE = 15
        XCTAssertNil(FundamentalAnalyzer.healthScore(f))
        f.profitMargin = 0.2
        XCTAssertNil(FundamentalAnalyzer.healthScore(f))
        f.returnOnEquity = 0.25
        XCTAssertNotNil(FundamentalAnalyzer.healthScore(f))
    }

    /// Yahoo reports debt/equity as a percentage at every size, so 3 is 0.03×: a company with almost no debt.
    func testLowDebtReadsAsLowNotHigh() {
        var f = base()
        f.debtToEquity = 3
        XCTAssertEqual(check("Balance sheet (debt/equity)", in: f)?.verdict, .good)
        f.debtToEquity = 0.5
        XCTAssertEqual(check("Balance sheet (debt/equity)", in: f)?.verdict, .good)
    }

    /// Negative equity means liabilities exceed assets, so it can't read as low debt.
    func testNegativeEquityIsWeakNotGood() {
        var f = base()
        f.debtToEquity = -150
        XCTAssertEqual(check("Balance sheet (debt/equity)", in: f)?.verdict, .weak)
        f.debtToEquity = -0.5
        XCTAssertEqual(check("Balance sheet (debt/equity)", in: f)?.verdict, .weak)
    }

    /// A bank's ordinary debt doesn't count against it. Any other company's still does.
    func testDebtIsSkippedForFinancialsOnly() {
        var f = base()
        f.debtToEquity = 350
        XCTAssertNil(check("Balance sheet (debt/equity)", in: FundamentalAnalyzer.scorable(f, symbol: "RY.TO")))
        XCTAssertEqual(check("Balance sheet (debt/equity)", in: FundamentalAnalyzer.scorable(f, symbol: "L.TO"))?.verdict, .weak)
        // The score is the one the bank gets with no debt figure at all, not one with a weak mark.
        var missing = f
        missing.debtToEquity = nil
        let score = FundamentalAnalyzer.healthScore(FundamentalAnalyzer.scorable(f, symbol: "RY.TO"))
        XCTAssertEqual(score, FundamentalAnalyzer.healthScore(missing))
        XCTAssertGreaterThan(score ?? 0, FundamentalAnalyzer.healthScore(f) ?? 100)
        XCTAssertEqual(TSXCatalog.all.filter { TSXCatalog.isFinancial($0.symbol) }.count, 14)
    }
}
