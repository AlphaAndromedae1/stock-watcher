import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

final class FactorScreenTests: XCTestCase {

    /// Four names, A strongest and D weakest on every measure. Each measure has four scores:
    /// 1, 2/3, 1/3 and 0. A's accruals and volatility are the lowest, which is the good direction for both.
    private func fullUniverse(liquidity: Double? = nil) -> [FactorInputs] {
        [
            FactorInputs(symbol: "A.TO", name: "Alpha", bookToMarket: 0.9, grossProfitability: 0.9,
                         accruals: -0.1, momentum: 0.5, volatility: 0.1,
                         averageDollarVolume: liquidity, currency: "CAD"),
            FactorInputs(symbol: "B.TO", name: "Bravo", bookToMarket: 0.6, grossProfitability: 0.6,
                         accruals: 0.0, momentum: 0.2, volatility: 0.2,
                         averageDollarVolume: liquidity, currency: "CAD"),
            FactorInputs(symbol: "C.TO", name: "Charlie", bookToMarket: 0.3, grossProfitability: 0.3,
                         accruals: 0.05, momentum: 0.0, volatility: 0.3,
                         averageDollarVolume: liquidity, currency: "CAD"),
            FactorInputs(symbol: "D.TO", name: "Delta", bookToMarket: 0.1, grossProfitability: 0.1,
                         accruals: 0.2, momentum: -0.3, volatility: 0.5,
                         averageDollarVolume: liquidity, currency: "CAD")
        ]
    }

    /// Hand-worked: with four names on every measure, the scores are 1, 2/3, 1/3 and 0, so each
    /// composite is the mean of its five scores. A = 1, B = 2/3, C = 1/3, D = 0.
    func testFullUniverseGivesPercentileComposites() {
        let ranking = FactorScreen.rank(fullUniverse())
        XCTAssertEqual(ranking.rows.map(\.symbol), ["A.TO", "B.TO", "C.TO", "D.TO"])
        XCTAssertEqual(ranking.rows[0].composite, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[1].composite, 2.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[2].composite, 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[3].composite, 0.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows.map(\.rank), [1, 2, 3, 4])
        XCTAssertTrue(ranking.excluded.isEmpty)
    }

    /// Lower accruals and lower volatility are better, so A (the lowest of each) scores 1 and D scores 0.
    func testLowerAccrualsAndVolatilityScoreHigher() {
        let ranking = FactorScreen.rank(fullUniverse())
        let a = ranking.rows[0]
        XCTAssertEqual(a.accruals ?? .nan, 1.0, accuracy: 1e-9)
        XCTAssertEqual(a.lowVolatility ?? .nan, 1.0, accuracy: 1e-9)
        let d = ranking.rows[3]
        XCTAssertEqual(d.accruals ?? .nan, 0.0, accuracy: 1e-9)
        XCTAssertEqual(d.lowVolatility ?? .nan, 0.0, accuracy: 1e-9)
    }

    /// D has no accruals figure and is best on the other four. Its composite averages those four,
    /// so it scores 1.0. Counting the missing factor as zero would give 0.8 instead.
    /// Accruals is ranked among the three names that have it: A = 1, B = 1/2, C = 0.
    /// Hand-worked composites: A = 11/15, B = 11/30, C = 0.
    func testMissingMeasureIsSkippedNotCountedAsZero() {
        var inputs = fullUniverse()
        inputs[3] = FactorInputs(symbol: "D.TO", name: "Delta", bookToMarket: 0.95, grossProfitability: 0.95,
                                 accruals: nil, momentum: 0.6, volatility: 0.05, currency: "CAD")
        let ranking = FactorScreen.rank(inputs)
        XCTAssertEqual(ranking.rows.map(\.symbol), ["D.TO", "A.TO", "B.TO", "C.TO"])
        XCTAssertEqual(ranking.rows[0].composite, 1.0, accuracy: 1e-9)
        XCTAssertNil(ranking.rows[0].accruals)
        XCTAssertEqual(ranking.rows[1].composite, 11.0 / 15.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[2].composite, 11.0 / 30.0, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[3].composite, 0.0, accuracy: 1e-9)
    }

    /// E has only two measures, so it can't be scored fairly and is excluded. It doesn't affect the others.
    func testFewerThanThreeMeasuresIsExcluded() {
        var inputs = fullUniverse()
        inputs.append(FactorInputs(symbol: "E.TO", name: "Echo", bookToMarket: 0.5, momentum: 0.1))
        let ranking = FactorScreen.rank(inputs)
        XCTAssertFalse(ranking.rows.contains { $0.symbol == "E.TO" })
        let reason = ranking.excluded.first { $0.symbol == "E.TO" }?.reason ?? ""
        XCTAssertTrue(reason.contains("Only 2 of 5 factors"), reason)
        XCTAssertTrue(reason.contains("Profitability"), reason)
        XCTAssertEqual(ranking.universeSize, 5)
        XCTAssertEqual(ranking.rows.first?.composite ?? .nan, 1.0, accuracy: 1e-9)
    }

    func testStatementsUnavailableIsExcluded() {
        var inputs = fullUniverse()
        inputs.append(FactorInputs(symbol: "F.TO", name: "Foxtrot", statementsAvailable: false,
                                   momentum: 0.1, volatility: 0.2))
        let ranking = FactorScreen.rank(inputs)
        XCTAssertEqual(ranking.excluded.first { $0.symbol == "F.TO" }?.reason,
                       "Annual statements unavailable")
    }

    /// Liquidity is shown for context, so changing it must leave every score and rank unchanged.
    func testLiquidityIsShownButNotRanked() {
        let thin = FactorScreen.rank(fullUniverse(liquidity: 1_000_000))
        let deep = FactorScreen.rank(fullUniverse(liquidity: 1_000_000_000))
        XCTAssertEqual(thin.rows.map(\.symbol), deep.rows.map(\.symbol))
        for (a, b) in zip(thin.rows, deep.rows) {
            XCTAssertEqual(a.composite, b.composite, accuracy: 1e-9)
        }
        XCTAssertEqual(deep.rows[0].averageDollarVolume ?? .nan, 1_000_000_000, accuracy: 1)
    }

    /// With one ranked name there is nothing to compare against, so each measure gets the middle score.
    func testSingleNameGetsMiddleScore() {
        let ranking = FactorScreen.rank([
            FactorInputs(symbol: "A.TO", name: "Alpha", bookToMarket: 0.9, grossProfitability: 0.9,
                         accruals: -0.1, momentum: 0.5, volatility: 0.1)
        ])
        XCTAssertEqual(ranking.rows.count, 1)
        XCTAssertEqual(ranking.rows[0].composite, 0.5, accuracy: 1e-9)
    }

    /// Two names tie for the best on every measure, and a third is weakest on all of them. Tied names
    /// share the average of the two positions they occupy: (1 name strictly worse + ½ × 1 tied) ÷ 2 = 0.75.
    /// The weakest name gets 0.
    func testTiedNamesShareAScore() {
        func tiedName(_ symbol: String) -> FactorInputs {
            FactorInputs(symbol: symbol, name: symbol, bookToMarket: 0.9, grossProfitability: 0.9,
                         accruals: -0.1, momentum: 0.5, volatility: 0.1)
        }
        let weakest = FactorInputs(symbol: "C.TO", name: "C", bookToMarket: 0.1, grossProfitability: 0.1,
                                   accruals: 0.2, momentum: -0.3, volatility: 0.5)

        let ranking = FactorScreen.rank([tiedName("B.TO"), weakest, tiedName("A.TO")])

        XCTAssertEqual(ranking.rows.map(\.symbol), ["A.TO", "B.TO", "C.TO"])
        XCTAssertEqual(ranking.rows[0].composite, 0.75, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[1].composite, 0.75, accuracy: 1e-9)
        XCTAssertEqual(ranking.rows[2].composite, 0.0, accuracy: 1e-9)
    }

    /// The same names in a different order give the same ranking, because the screen sorts by symbol first.
    func testInputOrderDoesNotChangeTheRanking() {
        let forward = FactorScreen.rank(fullUniverse())
        let reversed = FactorScreen.rank(Array(fullUniverse().reversed()))
        XCTAssertEqual(forward.rows, reversed.rows)
        XCTAssertEqual(forward.excluded, reversed.excluded)
    }

    func testEmptyInputGivesAnEmptyRanking() {
        let ranking = FactorScreen.rank([])
        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertTrue(ranking.excluded.isEmpty)
        XCTAssertEqual(ranking.universeSize, 0)
    }

    func testWhenEveryNameIsExcludedNothingIsRanked() {
        let inputs = [
            FactorInputs(symbol: "X.TO", name: "X", statementsAvailable: false),
            FactorInputs(symbol: "Y.TO", name: "Y", bookToMarket: 0.5)
        ]
        let ranking = FactorScreen.rank(inputs)
        XCTAssertTrue(ranking.rows.isEmpty)
        XCTAssertEqual(ranking.excluded.map(\.symbol), ["X.TO", "Y.TO"])
        XCTAssertEqual(ranking.universeSize, 2)
    }

    /// The ranking is cached as JSON, so it has to survive a round trip, including excluded names and
    /// rows with a missing measure.
    func testRankingRoundTripsThroughTheCache() throws {
        var inputs = fullUniverse()
        inputs[3] = FactorInputs(symbol: "D.TO", name: "Delta", bookToMarket: 0.95, grossProfitability: 0.95,
                                 accruals: nil, momentum: 0.6, volatility: 0.05, currency: "CAD")
        inputs.append(FactorInputs(symbol: "F.TO", name: "F", statementsAvailable: false))
        let ranking = FactorScreen.rank(inputs, savedAt: Date(timeIntervalSince1970: 1_000))

        let data = try JSONEncoder().encode(ranking)
        let decoded = try JSONDecoder().decode(FactorRanking.self, from: data)
        XCTAssertEqual(decoded, ranking)
    }
}
