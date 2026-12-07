import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Dividend history from Yahoo's chart response: decoding, and the trailing-year sum with hand-worked numbers.
final class DividendHistoryTests: XCTestCase {

    /// The eight dividends Yahoo recorded for a Canadian ETF, copied from its chart response. Each ex-date is 09:30
    /// in Toronto.
    private let recordedEvents = """
    {"dividends":{"1735707600":{"amount":0.275,"date":1735569000},"1740805200":{"amount":0.09,"date":1742995800},"1748750400":{"amount":0.267,"date":1750858200},"1756699200":{"amount":0.1,"date":1758720600},"1764565200":{"amount":0.205,"date":1767105000},"1772341200":{"amount":0.091,"date":1774531800},"1780286400":{"amount":0.322,"date":1782394200},"1788235200":{"amount":0.102,"date":1790256600}}}
    """

    private func decodedEvents() throws -> [DividendEvent] {
        let events = try JSONDecoder().decode(ChartResponse.Events.self, from: Data(recordedEvents.utf8))
        return YahooService.dividendEvents(from: events)
    }

    /// The recorded history decodes into eight events, oldest first, with the real ex-date.
    func testRecordedEventsDecodeOldestFirst() throws {
        let events = try decodedEvents()
        XCTAssertEqual(events.count, 8)
        XCTAssertEqual(events.first?.exDate, Date(timeIntervalSince1970: 1_735_569_000))
        XCTAssertEqual(events.last?.amount ?? .nan, 0.102, accuracy: 1e-9)
    }

    /// At 7 December 2026 the year back runs from 7 December 2025. Four ex-dates fall in it: 30 December 2025 (0.205),
    /// 26 March 2026 (0.091), 25 June 2026 (0.322) and 24 September 2026 (0.102). That sums to 0.72. The 2025 dates before
    /// 7 December are left out.
    func testTrailingYearSumsTheDividendsInTheLastYear() throws {
        let now = Date(timeIntervalSince1970: 1_796_601_600)
        XCTAssertEqual(DividendHistory.trailingYear(try decodedEvents(), now: now) ?? .nan, 0.72, accuracy: 1e-9)
    }

    /// With no dividend in the year, there's no trailing figure to use.
    func testNoDividendInTheYearGivesNil() throws {
        let now = Date(timeIntervalSince1970: 1_893_456_000)   // 1 January 2030.
        XCTAssertNil(DividendHistory.trailingYear(try decodedEvents(), now: now))
    }

    /// A chart response with no events gives an empty history.
    func testMissingEventsGiveNoHistory() {
        XCTAssertTrue(YahooService.dividendEvents(from: nil).isEmpty)
    }
}
