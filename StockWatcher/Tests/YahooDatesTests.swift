import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Yahoo's date-only values keep their calendar day, while instants pass through unchanged.
final class YahooDatesTests: XCTestCase {

    private func torontoDay(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    /// 1777939200 is UTC midnight on 5 May 2026. Read in Toronto it would be 4 May, so it's moved to 5 May.
    func testUTCMidnightDateKeepsItsCalendarDay() {
        XCTAssertEqual(YahooService.dayAnchored(1_777_939_200), torontoDay(2026, 5, 5))
    }

    /// The ex-date then gives the 4 May last day to buy, not the Friday before it.
    func testExDateFromYahooGivesTheRightLastDayToBuy() {
        let exDate = YahooService.dayAnchored(1_777_939_200)
        XCTAssertEqual(DividendCalendar.lastDayToBuy(symbol: "AAA.TO", exDate: exDate, now: torontoDay(2026, 5, 1)), torontoDay(2026, 5, 4))
    }

    /// 15 January 2026 is in winter time (UTC−5), so UTC midnight would read as the day before in Toronto. It keeps its day.
    func testWinterDateKeepsItsCalendarDay() {
        XCTAssertEqual(YahooService.dayAnchored(1_768_435_200), torontoDay(2026, 1, 15))
    }

    /// 1777953600 is Toronto midnight on 5 May (04:00 UTC), an instant that isn't on a UTC day boundary. It's unchanged.
    func testInstantPassesThroughUnchanged() {
        XCTAssertEqual(YahooService.dayAnchored(1_777_953_600), Date(timeIntervalSince1970: 1_777_953_600))
    }
}
