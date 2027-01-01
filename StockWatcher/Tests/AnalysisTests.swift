import Foundation
import XCTest
// The Shared sources are compiled directly into this test target, so the
// analysis types are available without importing the app module.

final class AnalysisTests: XCTestCase {

    // MARK: helpers

    /// Build daily candles from a close-price series (H/L padded around close).
    private func candles(from closes: [Double]) -> [Candle] {
        var day = Date(timeIntervalSince1970: 1_600_000_000)
        return closes.map { c in
            defer { day = day.addingTimeInterval(86_400) }
            return Candle(date: day, open: c, high: c * 1.01, low: c * 0.99, close: c, volume: 1_000_000)
        }
    }

    // MARK: 50/200-day cross (index gauges)

    func testMACrossDeathCrossThenTrendState() {
        let up = (0..<200).map { 100.0 + Double($0) }
        // 60 falling bars put the 50-day below the 200-day about 10 bars ago.
        let fall = (1...60).map { 299.0 - 3.0 * Double($0) }
        XCTAssertEqual(ChartSignalScanner.maCross(up + fall)?.title, "Death cross")
        XCTAssertEqual(ChartSignalScanner.maCross(up)?.title, "50-day above 200-day")
        XCTAssertNil(ChartSignalScanner.maCross(Array(up.prefix(199))))
    }

    /// A long rise, then a short dip: down over weeks, still up over months. Flat prices and short histories say nothing.
    func testShortAndLongTrendCanDiffer() {
        let rise = (0..<220).map { 100.0 + Double($0) }
        let fall = (1...10).map { 319.0 - 4.0 * Double($0) }
        let dip = rise + fall
        XCTAssertEqual(ChartSignalScanner.trend(dip, fast: 10, slow: 20), .bearish)
        XCTAssertEqual(ChartSignalScanner.trend(dip, fast: 50, slow: 200), .bullish)
        XCTAssertEqual(ChartSignalScanner.trend([Double](repeating: 50, count: 220), fast: 50, slow: 200), .neutral)
        XCTAssertNil(ChartSignalScanner.trend(Array(dip.prefix(199)), fast: 50, slow: 200))
    }

    // MARK: indicator math

    func testSMA() {
        let s = Indicators.sma([1, 2, 3, 4, 5], 5)
        XCTAssertEqual(s.last ?? .nan, 3.0, accuracy: 1e-9)
    }

    func testSMARolling() {
        let s = Indicators.sma([2, 4, 6, 8], 2)
        XCTAssertTrue(s[0].isNaN)
        XCTAssertEqual(s[1], 3, accuracy: 1e-9)
        XCTAssertEqual(s[3], 7, accuracy: 1e-9)
    }

    /// Leading warm-up NaNs must not stop the average once the window is clean. The Stochastic %K relies on this.
    func testSMARecoversAfterLeadingNaN() {
        let s = Indicators.sma([.nan, .nan, 2, 4, 6, 8], 2)
        XCTAssertTrue(s[2].isNaN)
        XCTAssertEqual(s[3], 3, accuracy: 1e-9)
        XCTAssertEqual(s[5], 7, accuracy: 1e-9)
    }

    /// Both stochastics must be counted. Before the fix, the NaN warm-up silently dropped them (26 votes instead of 28).
    func testStochasticsAreCountedInTheRating() {
        var closes: [Double] = []
        for day in 0..<300 {
            let wave: Double = sin(Double(day) / 9) * 8
            let drift: Double = Double(day) * 0.05
            closes.append(100 + wave + drift)
        }
        let rating = TechnicalAnalyzer.analyze(candles(from: closes))
        let names: [String] = rating.allResults.map { (result: IndicatorResult) -> String in result.name }
        XCTAssertTrue(names.contains("Stochastic %K (14,3,3)"))
        XCTAssertTrue(names.contains("Stochastic RSI Fast (3,3,14,14)"))
        XCTAssertEqual(rating.allResults.count, 28)
    }

    func testEMAApproxLast() {
        // EMA of a constant series equals the constant.
        let s = Indicators.ema(Array(repeating: 10.0, count: 50), 10)
        XCTAssertEqual(Indicators.lastFinite(s) ?? .nan, 10, accuracy: 1e-6)
    }

    func testRSIAllGainsIsHundred() {
        let rising = (1...60).map { Double($0) }
        let r = Indicators.rsi(rising, 14)
        XCTAssertEqual(Indicators.lastFinite(r) ?? 0, 100, accuracy: 1e-6)
    }

    func testRSIAllLossesIsZero() {
        let falling = (1...60).map { Double(61 - $0) }
        let r = Indicators.rsi(falling, 14)
        XCTAssertEqual(Indicators.lastFinite(r) ?? 100, 0, accuracy: 1e-6)
    }

    func testMACDHasSignal() {
        let series = (1...100).map { 100 + 10 * sin(Double($0) / 5) }
        let m = Indicators.macd(series)
        XCTAssertNotNil(Indicators.lastFinite(m.signal))
    }

    // MARK: aggregation

    func testRecommendationThresholds() {
        XCTAssertEqual(Recommendation.from(average: 0.8), .strongBuy)
        XCTAssertEqual(Recommendation.from(average: 0.2), .buy)
        XCTAssertEqual(Recommendation.from(average: 0.0), .neutral)
        XCTAssertEqual(Recommendation.from(average: -0.2), .sell)
        XCTAssertEqual(Recommendation.from(average: -0.8), .strongSell)
    }

    func testUptrendIsBullish() {
        let closes = (0..<300).map { 50 + Double($0) * 0.5 }  // steady uptrend
        let rating = TechnicalAnalyzer.analyze(candles(from: closes))
        // Price is above every moving average in a sustained uptrend.
        XCTAssertEqual(rating.movingAverages.recommendation, .strongBuy)
        XCTAssertGreaterThan(rating.summaryAverage, 0.1)
        XCTAssertTrue(rating.summary == .buy || rating.summary == .strongBuy)
    }

    func testDowntrendIsBearish() {
        let closes = (0..<300).map { 200 - Double($0) * 0.5 }  // steady downtrend
        let rating = TechnicalAnalyzer.analyze(candles(from: closes))
        XCTAssertEqual(rating.movingAverages.recommendation, .strongSell)
        XCTAssertLessThan(rating.summaryAverage, -0.1)
    }

    func testInsufficientDataSkipsLongMAs() {
        let closes = (0..<30).map { 100 + Double($0) }  // not enough for SMA200
        let rating = TechnicalAnalyzer.analyze(candles(from: closes))
        XCTAssertFalse(rating.movingAverages.results.contains { $0.name == "SMA (200)" })
    }

    func testFundamentalHealthScoreRange() {
        var f = Fundamentals()
        f.trailingPE = 15
        f.profitMargin = 0.2
        f.returnOnEquity = 0.25
        f.debtToEquity = 40
        f.revenueGrowth = 0.12
        let score = FundamentalAnalyzer.healthScore(f)
        XCTAssertNotNil(score)
        if let score { XCTAssertTrue((0...100).contains(score)) }
    }
}
