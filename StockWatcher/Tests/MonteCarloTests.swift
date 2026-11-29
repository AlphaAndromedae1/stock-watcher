import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The simulator's trade-plan odds, checked with series whose outcome is known or limited.
final class MonteCarloTests: XCTestCase {

    /// Daily candles with the given closes. Only the closes matter to the simulator.
    private func candles(_ closes: [Double]) -> [Candle] {
        closes.enumerated().map { index, close in
            Candle(date: Date(timeIntervalSince1970: Double(index) * 86_400), open: close, high: close,
                   low: close, close: close, volume: 1)
        }
    }

    /// Closes that grow or fall by the same factor each day, so every replay follows one path.
    private func steady(_ factor: Double, days: Int = 60) -> [Candle] {
        candles((0...days).map { 100 * pow(factor, Double($0)) })
    }

    /// The chart's last step comes from the same paths as the quoted stats, so its values match them exactly.
    func testBandsMatchTheQuotedRanges() {
        let data = candles((0..<60).map { 100 + 5 * sin(Double($0) / 3) })
        guard let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 500) else {
            return XCTFail("The simulation returned nothing")
        }
        let last = result.bands.last ?? []
        XCTAssertEqual(last.count, 5)
        XCTAssertEqual(last[0], result.p5)
        XCTAssertEqual(last[1], result.p25)
        XCTAssertEqual(last[2], result.p50)
        XCTAssertEqual(last[3], result.p75)
        XCTAssertEqual(last[4], result.p95)
    }

    /// The no-trend view centres a steady move to flat, so its paths never reach a level 5% away from today.
    func testNoTrendPathsOfASteadyMoveNeverReachTheLevels() {
        for factor in [1.01, 0.99] {
            let data = steady(factor)
            let start = data.last?.close ?? 0
            let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200,
                                             target: start * 1.05, stop: start * 0.95)
            XCTAssertEqual(result?.probTarget ?? -1, 0, accuracy: 1e-9)
            XCTAssertEqual(result?.probStop ?? -1, 0, accuracy: 1e-9)
        }
    }

    /// The centre assumes no trend, so the median stays at today's price, and a steady rise has no chance of ending
    /// 10% higher.
    func testNoTrendKeepsTheMedianAtToday() {
        let data = steady(1.01)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200)
        XCTAssertEqual(result?.p50 ?? .nan, start, accuracy: 1e-9)
        XCTAssertEqual(result?.probUpTenPct ?? -1, 0, accuracy: 1e-9)
    }

    /// The past year's trend is carried forward as a comparison, so a steady rise ends well above today's price.
    func testTrendComparisonCarriesThePastYearForward() {
        let data = steady(1.01)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200)
        XCTAssertGreaterThan(result?.trendMedian.last ?? 0, start * 1.2)
    }

    /// A steady fall shows in the trend comparison and not in the centre, which stays at today's price.
    func testTrendComparisonShowsAFallThatNoTrendHides() {
        let data = steady(0.99)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200)
        XCTAssertLessThan(result?.trendMedian.last ?? .infinity, start * 0.9)
        XCTAssertEqual(result?.probDownTenPct ?? -1, 0, accuracy: 1e-9)
    }

    /// The two 10% tails are disjoint, so together they can't exceed 100%.
    func testTenPercentTailsNeverExceedOneTogether() {
        let data = candles((0..<60).map { 100 + 5 * sin(Double($0) / 3) })
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 500)
        XCTAssertLessThanOrEqual((result?.probDownTenPct ?? 0) + (result?.probUpTenPct ?? 0), 1 + 1e-9)
    }

    /// Each day either falls 10% or rises 20%, so a path can drop through the stop and then recover past the target.
    /// Such a path counts only for the stop, so the two odds never add up to more than 100%. Before, they could.
    func testEachPathCountsForOneOutcomeAtMost() {
        var closes = [100.0]
        for day in 0..<40 {
            closes.append(closes.last.map { $0 * (day % 2 == 0 ? 0.90 : 1.20) } ?? 100)
        }
        let data = candles(closes)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 2_000,
                                         target: start * 1.05, stop: start * 0.95)
        let total = (result?.probTarget ?? 0) + (result?.probStop ?? 0)
        XCTAssertLessThanOrEqual(total, 1 + 1e-9)
        XCTAssertGreaterThan(total, 0)
    }
}
