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

    /// A steady 1% daily rise crosses +5% within 21 days and never reaches the stop.
    func testSteadyRiseReachesTheTargetFirst() {
        let data = steady(1.01)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200,
                                         target: start * 1.05, stop: start * 0.95)
        XCTAssertEqual(result?.probTarget ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(result?.probStop ?? -1, 0, accuracy: 1e-9)
    }

    /// A steady 1% daily fall crosses -5% within 21 days and never reaches the target.
    func testSteadyFallStopsOutFirst() {
        let data = steady(0.99)
        let start = data.last?.close ?? 0
        let result = MonteCarlo.simulate(candles: data, horizonDays: 21, replays: 200,
                                         target: start * 1.05, stop: start * 0.95)
        XCTAssertEqual(result?.probStop ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(result?.probTarget ?? -1, 0, accuracy: 1e-9)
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
