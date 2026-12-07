import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// TSX full-day closures and the last day to buy around them, with hand-worked dates in Toronto time.
final class MarketHoursTests: XCTestCase {

    private func torontoDay(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }

    /// Good Friday, 3 April 2026, is a closure even at noon, when the hours would otherwise be open. Easter Monday is open.
    func testTSXIsClosedOnGoodFriday() {
        XCTAssertFalse(MarketHours.isTSXOpen(at: torontoDay(2026, 4, 3, hour: 12)))
        XCTAssertTrue(MarketHours.isTSXOpen(at: torontoDay(2026, 4, 6, hour: 12)))
    }

    /// Victoria Day, 18 May 2026, is a closure, so the trading day before a Tuesday 19 May ex-date is Friday 15 May.
    func testLastDayToBuySkipsTheVictoriaDayClosure() {
        XCTAssertEqual(DividendCalendar.lastDayToBuy(exDate: torontoDay(2026, 5, 19), now: torontoDay(2026, 5, 1)),
                       torontoDay(2026, 5, 15))
    }
}
