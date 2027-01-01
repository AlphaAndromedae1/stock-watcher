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
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: torontoDay(2026, 5, 19), now: torontoDay(2026, 5, 1)),
                       torontoDay(2026, 5, 15))
    }

    /// The rules reproduce the TSX closures for 2026 (the list this replaced) and the 2027 schedule, where Christmas
    /// and Boxing Day fall on a weekend and move to Monday 27 and Tuesday 28 December.
    func testRulesMatchThePublishedSchedules() {
        XCTAssertEqual(MarketHours.closures(year: 2026), [
            "2026-01-01", "2026-02-16", "2026-04-03", "2026-05-18", "2026-07-01", "2026-08-03",
            "2026-09-07", "2026-10-12", "2026-12-25", "2026-12-28"
        ])
        XCTAssertEqual(MarketHours.closures(year: 2027), [
            "2027-01-01", "2027-02-15", "2027-03-26", "2027-05-24", "2027-07-01", "2027-08-02",
            "2027-09-06", "2027-10-11", "2027-12-27", "2027-12-28"
        ])
    }

    /// New Year's Day on a Saturday closes the Monday after, so a year that starts on a weekend isn't read as open.
    func testNewYearOnASaturdayClosesTheMonday() {
        XCTAssertTrue(MarketHours.closures(year: 2028).contains("2028-01-03"))
        XCTAssertFalse(MarketHours.isTSXOpen(at: torontoDay(2028, 1, 3, hour: 12)))
        XCTAssertTrue(MarketHours.isTSXOpen(at: torontoDay(2028, 1, 4, hour: 12)))
    }
}
