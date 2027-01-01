import Foundation
import XCTest

final class OverallRankingTests: XCTestCase {

    /// Every measure of an idea gets the same value, so a stock's place on that idea is easy to read.
    private func stock(_ symbol: String, financial: Bool = false, trend: Double?, cheap: Double?, quality: Double?,
                       steady: Double?) -> OverallInputs {
        OverallInputs(symbol: symbol, name: symbol, isFinancial: financial, trend: [trend, trend], cheapness: [cheap, cheap],
                      quality: financial ? [quality] : [quality, quality, quality], steadiness: [steady])
    }

    /// Places among four are 7/8, 5/8, 3/8 and 1/8. Cheapness and quality are among two: 3/4 and 1/4.
    func testBanksAreComparedWithEachOtherAndCanComeFirst() {
        let ranking = OverallScreen.rank([
            stock("RY.TO", financial: true, trend: 4, cheap: 0.01, quality: 0.2, steady: 4),
            stock("TD.TO", financial: true, trend: 3, cheap: 0.005, quality: 0.1, steady: 3),
            stock("L.TO", trend: 2, cheap: 9, quality: 9, steady: 2),
            stock("T.TO", trend: 1, cheap: 8, quality: 8, steady: 1)
        ])
        XCTAssertEqual(ranking.rows.map(\.symbol), ["RY.TO", "L.TO", "TD.TO", "T.TO"])
        XCTAssertEqual(ranking.top?.trend ?? 0, 7.0 / 8, accuracy: 1e-9)
        XCTAssertEqual(ranking.top?.cheapness ?? 0, 3.0 / 4, accuracy: 1e-9)
        XCTAssertEqual(ranking.top?.score ?? 0, 0.8125, accuracy: 1e-9)
        XCTAssertNil(ranking.nextWithoutCommodity)
    }

    /// A stock that leads on three mixed measures is ranked first on the idea, and gets the full first place for it.
    func testAnIdeaWithMoreMeasuresCountsNoMoreOrLess() {
        func item(_ symbol: String, _ quality: [Double?]) -> OverallInputs {
            OverallInputs(symbol: symbol, name: symbol, isFinancial: false, trend: [1], cheapness: [1],
                          quality: quality, steadiness: [1])
        }
        let ranking = OverallScreen.rank([item("A", [3, 2, 2]), item("B", [2, 3, 1]), item("C", [1, 1, 3])])
        XCTAssertEqual(ranking.top?.symbol, "A")
        XCTAssertEqual(ranking.top?.quality ?? 0, 5.0 / 6, accuracy: 1e-9)
        XCTAssertEqual(ranking.top?.trend ?? 0, 0.5, accuracy: 1e-9)
    }

    func testACommodityWinnerShowsTheNextStockWithoutOne() {
        let ranking = OverallScreen.rank([
            stock("K.TO", trend: 4, cheap: 4, quality: 4, steady: 4),
            stock("SU.TO", trend: 3, cheap: 3, quality: 3, steady: 3),
            stock("ENB.TO", trend: 2, cheap: 2, quality: 2, steady: 2),
            stock("L.TO", trend: 1, cheap: 1, quality: 1, steady: 1)
        ])
        XCTAssertEqual(ranking.top?.commodity, .gold)
        XCTAssertEqual(ranking.nextWithoutCommodity?.symbol, "ENB.TO")
    }

    func testEveryCommoditySymbolIsInTheCatalog() {
        XCTAssertEqual(TSXCatalog.all.filter { Commodity.driving($0.symbol) != nil }.count, 16)
    }

    func testAStockMissingAWholeIdeaIsLeftOutWithTheReason() {
        let ranking = OverallScreen.rank([
            stock("A", trend: 1, cheap: nil, quality: 1, steady: 1), stock("B", trend: 1, cheap: 1, quality: 1, steady: 1),
            stock("C", trend: 1, cheap: 1, quality: 1, steady: 1), stock("D", trend: 1, cheap: 1, quality: 1, steady: 1)
        ])
        XCTAssertEqual(ranking.rows.map(\.symbol), ["B", "C", "D"])
        XCTAssertEqual(ranking.excluded, [FactorExclusion(symbol: "A", reason: "No figures for cheapness")])
        XCTAssertTrue(ranking.isComplete)
    }

    /// Three of four companies loaded but no bank did, so there's no fair winner.
    func testTooFewBanksMakesItIncomplete() {
        let ranking = OverallScreen.rank([
            stock("RY.TO", financial: true, trend: nil, cheap: 1, quality: 1, steady: nil),
            stock("B", trend: 1, cheap: 1, quality: 1, steady: 1), stock("C", trend: 1, cheap: 1, quality: 1, steady: 1)
        ])
        XCTAssertFalse(ranking.isComplete)
        XCTAssertFalse(OverallScreen.rank([]).isComplete)
    }

    private func entry(_ symbol: String) -> TSXCatalog.Entry { TSXCatalog.all.first { $0.symbol == symbol }! }

    func testALossTakesLastPlaceInsteadOfBeingSkipped() {
        let magic = MagicInputs(symbol: "LSPD.TO", name: "L", statementsAvailable: true, price: 10, dilutedShares: 10, ebit: -5,
                                totalDebt: 0, cash: 0, currentAssets: 10, currentLiabilities: 5, currentDebt: 0, netPPE: 10)
        let inputs = OverallRunner.makeInputs(entry("LSPD.TO"), rating: 0.1,
                                              factors: FactorInputs(symbol: "LSPD.TO", name: "L", bookToMarket: 0.9, accruals: 0.2),
                                              magic: magic)
        XCTAssertEqual(inputs.cheapness, [-.infinity, 0.9])
        XCTAssertEqual(inputs.quality, [-.infinity, nil, -0.2])
    }

    /// US$10 of income on US$100 of equity is a 10% return. Equity is half of market value, so the earnings yield is 5%
    /// whatever the exchange rate.
    func testABankUsesNetIncomeAndEquity() {
        let inputs = OverallRunner.makeInputs(entry("FFH.TO"), rating: 0.1,
                                              factors: FactorInputs(symbol: "FFH.TO", name: "F", bookToMarket: 0.5, volatility: 0.2),
                                              magic: nil, netIncome: 10, equity: 100)
        XCTAssertTrue(inputs.isFinancial)
        XCTAssertEqual(inputs.cheapness[0] ?? 0, 0.05, accuracy: 1e-9)
        XCTAssertEqual(inputs.quality, [0.1])
        XCTAssertEqual(inputs.steadiness, [-0.2])
    }
}
