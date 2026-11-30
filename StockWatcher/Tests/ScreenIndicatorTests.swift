import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// An indicator on a short chart takes its value from the daily history, so it has enough bars to settle.
final class ScreenIndicatorTests: XCTestCase {

    private let calendar = Calendar.current
    private let base: Date = {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 6
        parts.day = 1
        parts.hour = 12
        return Calendar.current.date(from: parts)!
    }()

    /// Daily bars with a wavy, rising close, so the RSI moves and stays finite.
    private func daily(_ count: Int) -> [Candle] {
        (0..<count).map { i in
            let close = 100 + 3 * sin(Double(i)) + 0.1 * Double(i)
            let date = calendar.date(byAdding: .day, value: i, to: base)!
            return Candle(date: date, open: close, high: close, low: close, close: close, volume: 1)
        }
    }

    private func bar(_ date: Date) -> Candle {
        Candle(date: date, open: 1, high: 1, low: 1, close: 1, volume: 1)
    }

    /// Two bars on the last day of the history. Each takes that day's RSI, which is computed on the whole history.
    func testShortChartTakesTheDailyValueForItsDay() {
        let history = daily(40)
        let lastDay = history.last!.date
        let shown = [bar(lastDay), bar(lastDay.addingTimeInterval(3600))]
        let values = ScreenIndicator.values(shown: shown, history: history, useHistory: true) { Indicators.rsi($0, 14) }
        let expected = Indicators.rsi(history.map(\.close), 14).last!
        XCTAssertTrue(expected.isFinite)
        XCTAssertEqual(values[0], expected, accuracy: 1e-9)
        XCTAssertEqual(values[1], expected, accuracy: 1e-9)
    }

    /// A bar on a day the history doesn't have keeps the last value before it.
    func testDayMissingFromHistoryCarriesTheLastValue() {
        let history = daily(40)
        let lastDay = history.last!.date
        let nextDay = calendar.date(byAdding: .day, value: 1, to: lastDay)!
        let values = ScreenIndicator.values(shown: [bar(lastDay), bar(nextDay)], history: history, useHistory: true) {
            Indicators.rsi($0, 14)
        }
        XCTAssertEqual(values[1], values[0], accuracy: 1e-9)
    }

    /// Without the history, the indicator is worked out on the bars on screen.
    func testWithoutHistoryTheBarsOnScreenAreUsed() {
        let shown = daily(30)
        let values = ScreenIndicator.values(shown: shown, history: [], useHistory: true) { Indicators.rsi($0, 14) }
        XCTAssertEqual(values.count, shown.count)
        XCTAssertEqual(values.last!, Indicators.rsi(shown.map(\.close), 14).last!, accuracy: 1e-9)
    }

    /// When `useHistory` is off, the history is ignored even if it's there.
    func testUseHistoryOffIgnoresTheHistory() {
        let shown = daily(30)
        let values = ScreenIndicator.values(shown: shown, history: daily(40), useHistory: false) { Indicators.rsi($0, 14) }
        XCTAssertEqual(values.last!, Indicators.rsi(shown.map(\.close), 14).last!, accuracy: 1e-9)
    }
}
