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
        XCTAssertEqual(ranking.rows.first?.trend ?? 0, 7.0 / 8, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows.first?.cheapness ?? 0, 3.0 / 4, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows.first?.score ?? 0, 0.8125, accuracy: 1e-9)
    }

    /// A stock that leads on three mixed measures is ranked first on the idea, and gets the full first place for it.
    func testAnIdeaWithMoreMeasuresCountsNoMoreOrLess() {
        func item(_ symbol: String, _ quality: [Double?]) -> OverallInputs {
            OverallInputs(symbol: symbol, name: symbol, isFinancial: false, trend: [1], cheapness: [1],
                          quality: quality, steadiness: [1])
        }
        let ranking = OverallScreen.rank([item("A", [3, 2, 2]), item("B", [2, 3, 1]), item("C", [1, 1, 3])])
        XCTAssertEqual(ranking.rows.first?.symbol, "A")
        XCTAssertEqual(ranking.rows.first?.quality ?? 0, 5.0 / 6, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows.first?.trend ?? 0, 0.5, accuracy: 1e-9)
    }

    private func ranking(_ kinds: String) -> OverallRanking {
        let rows = kinds.enumerated().map { OverallRow(symbol: "\($1)\($0 + 1)", name: "", isFinancial: $1 == "F", score: 0, trend: 0, cheapness: 0, quality: 0, steadiness: 0) }
        return OverallRanking(savedAt: Date(), universeSize: rows.count, rows: rows, excluded: [], isComplete: true)
    }

    private func topList(_ kinds: String) -> (shown: [String], skipped: [String]) {
        let list = ranking(kinds).topList
        return (list.shown.map(\.symbol), list.skipped.map(\.symbol))
    }

    /// F is a financial company and C another one. The fourth and fifth financials make way for the next companies.
    func testTheTopTenHoldsAtMostThreeFinancials() {
        let list = topList("FFCFFCCCCFCCCF")
        XCTAssertEqual(list.shown, ["F1", "F2", "C3", "F4", "C6", "C7", "C8", "C9", "C11", "C12"])
        XCTAssertEqual(list.skipped, ["F5", "F10"])
    }

    /// The limit is only for the list. The track record keeps every stock in its own place.
    func testTheTrackRecordSavesTheFullRanking() {
        let names = ranking("FFFFFC").trackedNames
        XCTAssertEqual(names.map(\.symbol), ["F1", "F2", "F3", "F4", "F5", "C6"])
        XCTAssertEqual(names.map(\.rank), [1, 2, 3, 4, 5, 6])
    }

    /// With three or fewer financials nothing is skipped, one ranked below the tenth stock isn't named, and a short ranking is fine.
    func testTheTopTenLeavesAnOrdinaryListAlone() {
        XCTAssertEqual(topList("FCFCFCCCCCF").shown.last, "C10")
        XCTAssertEqual(topList("FCFCFCCCCCF").skipped, [])
        XCTAssertEqual(topList("FFFF").shown, ["F1", "F2", "F3"])
        XCTAssertEqual(topList("").shown, [])
    }

    func testAGoldProducerIsMarked() {
        let ranking = OverallScreen.rank([stock("K.TO", trend: 2, cheap: 2, quality: 2, steady: 2), stock("L.TO", trend: 1, cheap: 1, quality: 1, steady: 1)])
        XCTAssertEqual(ranking.rows.map(\.commodity), [.gold, nil])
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

    func testASplitIsNamedAsTheReason() {
        let ranking = OverallScreen.rank([OverallInputs(symbol: "GRT-UN.TO", name: "G", isFinancial: false, trend: [1], cheapness: [nil, nil],
                                                        quality: [1], steadiness: [1], split: true)])
        XCTAssertEqual(ranking.excluded.first?.reason, "Waiting for its next yearly statement: \(AnnualYears.splitNote)")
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

    private func magic(_ symbol: String = "L.TO", ebit: Double, capital: Double = 50) -> MagicInputs {
        // Market value 100, no debt or cash, so EBIT of 10 is a 10% yield, and a 20% return on capital of 50.
        MagicInputs(symbol: symbol, name: "L", statementsAvailable: true, price: 10, dilutedShares: 10, ebit: ebit, totalDebt: 0, cash: 0,
                    currentAssets: 5, currentLiabilities: 5, currentDebt: 0, netPPE: capital, otherIncome: 9)
    }

    /// Large other income used to drop both measures. Unreliable capital used to drop the yield as well.
    func testEachEarningsMeasureIsLeftOutOnlyForItsOwnReason() {
        let none = FactorInputs(symbol: "L.TO", name: "L")
        let normal = OverallRunner.makeInputs(entry("L.TO"), rating: nil, factors: none, magic: magic(ebit: 10))
        XCTAssertEqual(normal.cheapness, [0.1, nil])
        XCTAssertEqual(normal.quality, [0.2, nil, nil])
        let sliver = OverallRunner.makeInputs(entry("L.TO"), rating: nil, factors: none, magic: magic(ebit: 10, capital: 0.5))
        XCTAssertEqual(sliver.cheapness, [0.1, nil])
        XCTAssertEqual(sliver.quality, [nil, nil, nil])
        let clientFunds = OverallRunner.makeInputs(entry("GIB-A.TO"), rating: nil, factors: none, magic: magic("GIB-A.TO", ebit: 10))
        XCTAssertEqual(clientFunds.cheapness, [0.1, nil])
        XCTAssertNil(clientFunds.quality[0])
    }

    /// A charge of 30 is added back and a gain of 30 is taken off, whichever way it went.
    func testOneOffsComeOutOfIncomeBothWays() {
        func pretax(_ items: Double?) -> Double? {
            var values = ["annualPretaxIncome": 100.0]
            values["annualTotalUnusualItems"] = items
            return MagicFormulaRunner.withoutOneOffs(values)["annualPretaxIncome"]
        }
        XCTAssertEqual(pretax(-30), 130)
        XCTAssertEqual(pretax(30), 70)
        XCTAssertEqual(pretax(nil), 100)
    }

    /// US$10 of income on US$100 of equity is a 10% return. Equity is half of market value, so the earnings yield is 5%
    /// whatever the exchange rate.
    func testABankUsesNetIncomeAndEquity() {
        let inputs = OverallRunner.makeInputs(entry("FFH.TO"), rating: 0.1,
                                              factors: FactorInputs(symbol: "FFH.TO", name: "F", bookToMarket: 0.5, volatility: 0.2),
                                              magic: nil,
                                              latest: ["annualNetIncome": 25, "annualNormalizedIncome": 10, "annualStockholdersEquity": 100])
        XCTAssertTrue(inputs.isFinancial)
        XCTAssertEqual(inputs.cheapness[0] ?? 0, 0.05, accuracy: 1e-9)
        XCTAssertEqual(inputs.quality, [0.1])
        XCTAssertEqual(inputs.steadiness, [-0.2])
    }
}
