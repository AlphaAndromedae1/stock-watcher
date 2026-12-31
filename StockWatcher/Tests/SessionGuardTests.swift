import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Today's bar is only final after 16:30 Toronto time, and the next background run starts at 17:00 on a weekday.
final class SessionGuardTests: XCTestCase {

    private var toronto: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        toronto.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTodaysBarIsNotFinalBefore1630InJuly() {
        let bar = at(2026, 7, 6, 9, 30)
        XCTAssertFalse(SessionGuard.isFinal(barDate: bar, now: at(2026, 7, 6, 15, 59)))
        XCTAssertFalse(SessionGuard.isFinal(barDate: bar, now: at(2026, 7, 6, 16, 29)))
        XCTAssertTrue(SessionGuard.isFinal(barDate: bar, now: at(2026, 7, 6, 16, 30)))
    }

    func testTodaysBarIsNotFinalBefore1630InDecember() {
        let bar = at(2026, 12, 2, 9, 30)
        XCTAssertFalse(SessionGuard.isFinal(barDate: bar, now: at(2026, 12, 2, 16, 0)))
        XCTAssertTrue(SessionGuard.isFinal(barDate: bar, now: at(2026, 12, 2, 16, 30)))
    }

    func testEarlierSessionsAreAlwaysFinal() {
        XCTAssertTrue(SessionGuard.isFinal(barDate: at(2026, 12, 1, 9, 30), now: at(2026, 12, 2, 10, 0)))
    }

    func testFutureDatedBarIsNotFinal() {
        XCTAssertFalse(SessionGuard.isFinal(barDate: at(2026, 12, 3, 9, 30), now: at(2026, 12, 2, 18, 0)))
    }

    func testTheLastSessionSkipsHolidaysAndWeekends() {
        // Christmas is a Friday and Boxing Day is observed on Monday the 28th.
        XCTAssertEqual(SessionGuard.lastFinalSession(now: at(2026, 12, 25, 18, 0)), at(2026, 12, 24, 0, 0))
        XCTAssertEqual(SessionGuard.lastFinalSession(now: at(2026, 12, 28, 18, 0)), at(2026, 12, 24, 0, 0))
        XCTAssertEqual(SessionGuard.lastFinalSession(now: at(2026, 12, 29, 16, 0)), at(2026, 12, 24, 0, 0))
        XCTAssertEqual(SessionGuard.lastFinalSession(now: at(2026, 12, 29, 18, 0)), at(2026, 12, 29, 0, 0))
    }

    func testNextRunIsAt1700OnTheNextWeekdayAfterAWeekend() {
        // Saturday 10:00 -> Monday 17:00
        let next = SessionGuard.nextRunStart(after: at(2026, 12, 5, 10, 0))
        XCTAssertEqual(toronto.component(.weekday, from: next), 2)
        XCTAssertEqual(toronto.component(.day, from: next), 7)
        XCTAssertEqual(toronto.component(.hour, from: next), 17)
        XCTAssertEqual(toronto.component(.minute, from: next), 0)
    }

    func testNextRunIsLaterTodayBeforeFivePM() {
        let next = SessionGuard.nextRunStart(after: at(2026, 12, 2, 9, 0))
        XCTAssertEqual(toronto.component(.day, from: next), 2)
        XCTAssertEqual(toronto.component(.hour, from: next), 17)
    }

    func testNextRunIsTomorrowAfterFivePM() {
        let next = SessionGuard.nextRunStart(after: at(2026, 12, 2, 18, 0))
        XCTAssertEqual(toronto.component(.day, from: next), 3)
        XCTAssertEqual(toronto.component(.hour, from: next), 17)
    }
}
