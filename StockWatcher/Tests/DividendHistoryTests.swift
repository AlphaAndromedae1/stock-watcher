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

    /// The gaps between this fund's ex-dates are about 91 days, so a year holds four payments. At 7 December 2026 those
    /// are 30 December 2025 (0.205), 26 March 2026 (0.091), 25 June 2026 (0.322) and 24 September 2026 (0.102): 0.72.
    func testQuarterlyPayerSumsItsLastFourPayments() throws {
        let now = Date(timeIntervalSince1970: 1_796_601_600)
        XCTAssertEqual(DividendHistory.annualRate(try decodedEvents(), now: now) ?? .nan, 0.72, accuracy: 1e-9)
    }

    /// With the last payment over a year ago, the rate has stopped and there's no figure to use.
    func testStoppedPayerGivesNil() throws {
        let now = Date(timeIntervalSince1970: 1_893_456_000)   // 1 January 2030.
        XCTAssertNil(DividendHistory.annualRate(try decodedEvents(), now: now))
    }

    /// Ex-dates 90 to 92 days apart, the latest on 30 June 2026. The year back still holds 1 July 2025, so a calendar
    /// window would count five payments and give 1.25. The last four give 1.00.
    func testDriftingQuarterlyPayerCountsFourPayments() {
        let events = [(2025, 7, 1), (2025, 9, 30), (2025, 12, 31), (2026, 3, 31), (2026, 6, 30)].map {
            DividendEvent(exDate: day($0.0, $0.1, $0.2), amount: 0.25)
        }
        let now = day(2026, 6, 30).addingTimeInterval(8 * 3600)   // 20:00 UTC on the last ex-date.
        XCTAssertEqual(DividendHistory.annualRate(events, now: now) ?? .nan, 1.00, accuracy: 1e-9)
    }

    /// Without a yield, the annual cash over the price stands in: 1.00 on 50.00 is 2%. Yahoo's rate counts as that cash,
    /// and the recorded dividends only when there's no rate.
    func testCashOverPriceStandsInForAMissingYield() {
        let holding = Holding(symbol: "XYZ", shares: 10, costBasis: 40, account: .tfsa)
        let recorded = HoldingSnapshot(holding: holding, currency: "USD", price: 50, fxToCAD: 1.35, maxDrawdown: nil,
                                       fundamentals: Fundamentals(), sector: "Other", trailingDividend: 1.0)
        var rated = Fundamentals()
        rated.dividendRate = 1.0
        let fromRate = HoldingSnapshot(holding: holding, currency: "USD", price: 50, fxToCAD: 1.35, maxDrawdown: nil,
                                       fundamentals: rated, sector: "Other", trailingDividend: nil)
        XCTAssertEqual(recorded.dividendYield ?? .nan, 0.02, accuracy: 1e-9)
        XCTAssertEqual(fromRate.dividendYield ?? .nan, 0.02, accuracy: 1e-9)
    }

    /// A chart response with no events gives an empty history.
    func testMissingEventsGiveNoHistory() {
        XCTAssertTrue(YahooService.dividendEvents(from: nil).isEmpty)
    }

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 12)) ?? Date()
    }
}
