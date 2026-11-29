import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The daily change is measured from the prior trading day's close. These check the candles that give that close.
final class QuotePreviousCloseTests: XCTestCase {

    /// A bar on a given day of late November 2026, at the given hour in the local calendar.
    private func bar(_ day: Int, hour: Int = 16, close: Double) -> Candle {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour)) ?? Date()
        return Candle(date: date, open: close, high: close, low: close, close: close, volume: 1)
    }

    /// Daily bars: the prior day's close is the bar before the latest one.
    func testDailyBarsGiveThePreviousDaysClose() {
        let bars = [bar(23, close: 226.0), bar(24, close: 233.10), bar(25, close: 235.19)]
        XCTAssertEqual(YahooService.priorDayClose(bars) ?? .nan, 233.10, accuracy: 1e-9)
    }

    /// Intraday bars on the latest day: the prior close is the last bar of the day before, not the bar before the latest.
    func testIntradayBarsUseTheLastBarOfThePreviousDay() {
        let bars = [
            bar(24, close: 233.10),
            bar(25, hour: 10, close: 233.00),
            bar(25, hour: 15, close: 234.50),
            bar(25, hour: 16, close: 235.19)
        ]
        XCTAssertEqual(YahooService.priorDayClose(bars) ?? .nan, 233.10, accuracy: 1e-9)
    }

    /// A chart that's all one day has no earlier bar, so there's no prior close from the candles. The caller then uses
    /// the chart's own previous close, which is the right one for a one-day chart.
    func testOneDayOfBarsGivesNothing() {
        let bars = [bar(25, hour: 10, close: 233.0), bar(25, hour: 16, close: 235.19)]
        XCTAssertNil(YahooService.priorDayClose(bars))
    }

    func testNoBarsGivesNothing() {
        XCTAssertNil(YahooService.priorDayClose([]))
    }
}
