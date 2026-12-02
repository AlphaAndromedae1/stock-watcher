import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Intraday charts give each bar a slot, and the volume label on intraday ranges uses the last full day.
final class ChartTimeTests: XCTestCase {

    private let calendar = Calendar.current
    private let base: Date = {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 11
        parts.day = 1
        parts.hour = 12
        return Calendar.current.date(from: parts)!
    }()

    private func noon(_ dayOffset: Int) -> Date {
        calendar.date(byAdding: .day, value: dayOffset, to: base)!
    }

    private func bar(_ date: Date, volume: Double = 100) -> Candle {
        Candle(date: date, open: 1, high: 1, low: 1, close: 1, volume: volume)
    }

    func testOnlyTheIntradayRangesUseSlots() {
        XCTAssertTrue(ChartTime.isIntraday(.oneDay))
        XCTAssertTrue(ChartTime.isIntraday(.fiveDay))
        XCTAssertFalse(ChartTime.isIntraday(.oneMonth))
        XCTAssertFalse(ChartTime.isIntraday(.fiveYear))
    }

    func testASlotDecodesBackToItsBar() {
        let date = noon(0)
        let x = ChartTime.xPosition(index: 7, date: date, range: .fiveDay)
        XCTAssertEqual(ChartTime.index(of: x), 7)
    }

    func testDailyRangesKeepTheRealDate() {
        let date = noon(3)
        XCTAssertEqual(ChartTime.xPosition(index: 7, date: date, range: .oneMonth), date)
    }

    /// Five-day ticks fall on the first bar of each day, so a closed night or weekend has no label.
    func testFiveDayTicksAreOnePerDay() {
        var candles: [Candle] = []
        for day in 0..<3 {
            let start = noon(day)
            for hour in [10, 11] {
                let when = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start)!
                candles.append(bar(when))
            }
        }
        let ticks = ChartTime.ticks(candles, range: .fiveDay)
        XCTAssertEqual(ticks.map { ChartTime.index(of: $0) }, [0, 2, 4])
    }

    /// Thirty full days at volume 100, then today, which is still trading at volume 1. The intraday label uses the
    /// thirty full days, so today's bar is ignored.
    func testIntradayRelativeVolumeIgnoresTodaysPartialDay() {
        var history: [Candle] = []
        for day in 0..<30 {
            history.append(bar(noon(day), volume: 100))
        }
        let today = noon(30)
        history.append(bar(today, volume: 1))
        let value = ChartTime.relativeVolume(range: .oneDay, bars: [], history: history, now: today)
        XCTAssertEqual(value ?? -1, 1.0, accuracy: 1e-9)
    }

    /// Daily ranges use the bars on screen, as before.
    func testDailyRelativeVolumeUsesTheBarsOnScreen() {
        var bars: [Candle] = []
        for day in 0..<20 {
            bars.append(bar(noon(day), volume: 100))
        }
        bars.append(bar(noon(20), volume: 300))
        let value = ChartTime.relativeVolume(range: .oneMonth, bars: bars, history: [])
        XCTAssertEqual(value, Indicators.relativeVolume(bars.map(\.volume)))
    }
}
