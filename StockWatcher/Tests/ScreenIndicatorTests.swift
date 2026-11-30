import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// An indicator on a short chart is worked out on one close per trading day, so it has enough bars to settle.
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

    private func bar(_ date: Date, close: Double) -> Candle {
        Candle(date: date, open: close, high: close, low: close, close: close, volume: 1)
    }

    /// Two bars on the last day of the history, with that day's close. Both take the RSI from the whole history.
    func testShortChartTakesTheDailyValueForItsDay() {
        let history = daily(40)
        let last = history.last!
        let shown = [last, bar(last.date.addingTimeInterval(3600), close: last.close)]
        let values = ScreenIndicator.values(shown: shown, history: history, useHistory: true) { Indicators.rsi($0, 14) }
        let expected = Indicators.rsi(history.map(\.close), 14).last!
        XCTAssertTrue(expected.isFinite)
        XCTAssertEqual(values[0], expected, accuracy: 1e-9)
        XCTAssertEqual(values[1], expected, accuracy: 1e-9)
    }

    /// A history that ends before the chart: the days after it come from the bars on screen, so they get a real value.
    func testDaysAfterAStaleHistoryUseTheBarsOnScreen() {
        let history = daily(40)
        let lastDay = history.last!.date
        let nextDay = calendar.date(byAdding: .day, value: 1, to: lastDay)!
        let nextClose = 104.0
        let values = ScreenIndicator.values(shown: [bar(nextDay, close: nextClose)], history: history, useHistory: true) {
            Indicators.rsi($0, 14)
        }
        let expected = Indicators.rsi(history.map(\.close) + [nextClose], 14).last!
        XCTAssertTrue(values[0].isFinite)
        XCTAssertEqual(values[0], expected, accuracy: 1e-9)
    }

    /// Several bars on one day take that day's latest close, so intraday bars give one value per day.
    func testSeveralBarsOnOneDayUseTheLatestClose() {
        let history = daily(40)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: history.last!.date)!
        let morning = nextDay.addingTimeInterval(3_600)
        let afternoon = nextDay.addingTimeInterval(7_200)
        let values = ScreenIndicator.values(shown: [bar(morning, close: 101), bar(afternoon, close: 105)],
                                            history: history, useHistory: true) { Indicators.rsi($0, 14) }
        XCTAssertEqual(values[0], values[1], accuracy: 1e-9)
        let expected = Indicators.rsi(history.map(\.close) + [105], 14).last!
        XCTAssertEqual(values[1], expected, accuracy: 1e-9)
    }

    /// On intraday bars, the chart keeps the last bar of each day, so each day is one point.
    func testLastBarPerDayKeepsOnePointPerDay() {
        let history = daily(3)
        let day = history[1].date
        let bars = [
            bar(day, close: 1),
            bar(day.addingTimeInterval(1_800), close: 2),
            bar(day.addingTimeInterval(3_600), close: 3),
            history[2]
        ]
        let kept = ScreenIndicator.lastBarPerDay(bars)
        XCTAssertEqual(kept.map(\.close), [3, history[2].close])
    }

    /// Without history, the indicator is worked out on the bars on screen.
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
