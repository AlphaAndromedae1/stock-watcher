import Foundation
import XCTest

final class TrendChangesTests: XCTestCase {

    func testCountsDirectionChangesAndHowLongAgo() {
        // Six sessions after the first: up, mixed, mixed, down, down, down.
        let result = TrendChanges.count([1, 1, 0, 0, -1, -1, -1])
        XCTAssertEqual(result, TrendChanges(sessions: 6, changes: 2, lastChange: 2))
        XCTAssertEqual(result.text, "The direction changed 2 times in the last 6 trading days, most recently 2 days ago.")
        XCTAssertEqual(TrendChanges.count([0, 0, 1]).text, "The direction changed once in the last 2 trading days, on the latest day.")
        XCTAssertEqual(TrendChanges.count([1, 1, 1]).text, "The direction hasn't changed in the last 2 trading days.")
    }

    func testStrengthAloneIsNotAChange() {
        XCTAssertEqual(TrendChanges.direction(.strongBuy), TrendChanges.direction(.buy))
        XCTAssertEqual(TrendChanges.direction(.strongSell), TrendChanges.direction(.sell))
    }

    func testScanNeedsEnoughHistoryAndCoversOnlyRatedDays() {
        let bars = (0..<251).map { i -> Candle in
            let close = 100 + 10 * sin(Double(i) / 6)
            return Candle(date: Date(timeIntervalSince1970: Double(i) * 86_400), open: close, high: close + 1, low: close - 1,
                          close: close, volume: 1_000)
        }
        XCTAssertEqual(TrendChanges.scan(bars)?.sessions, 50)
        XCTAssertEqual(TrendChanges.scan(Array(bars.suffix(235)))?.sessions, 35)
        XCTAssertNil(TrendChanges.scan(Array(bars.suffix(229))))
        XCTAssertGreaterThan(TrendChanges.scan(bars)?.changes ?? 0, 0)
    }

    private func day(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "T05:00:00Z")! }

    func testShortChangeIsHiddenAfterASplit() {
        var f = Fundamentals()
        XCTAssertNil(f.sharesShortChange(lastSplit: nil))
        f.sharesShort = 300
        f.sharesShortPrior = 200
        XCTAssertEqual(f.sharesShortChange(lastSplit: nil) ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertNil(f.sharesShortChange(lastSplit: day("2020-01-01")), "No report date, so the split can't be ruled out")
        f.sharesShortPriorDate = day("2026-11-16")
        XCTAssertEqual(f.sharesShortChange(lastSplit: day("2026-11-10")) ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertNil(f.sharesShortChange(lastSplit: day("2026-11-24")))
    }

    func testEarningsSurpriseWording() {
        func text(_ actual: Double?, _ estimate: Double?) -> String? {
            EarningsHistory.Quarter(label: "1Q2026", revenue: nil, earnings: nil, epsActual: actual, epsEstimate: estimate).surpriseText
        }
        XCTAssertEqual(text(1.1, 1.0), "Beat by 10.0%")
        XCTAssertEqual(text(0.9, 1.0), "Missed by 10.0%")
        XCTAssertEqual(text(1.0, 1.0), "Matched the estimate")
        XCTAssertEqual(text(0.03, -0.02), "Beat by 0.05 a share")
        XCTAssertEqual(text(-0.20, 0.01), "Missed by 0.21 a share")
        XCTAssertNil(text(1.0, nil))
    }

    /// Made-up figures in Yahoo's shape: percentages as text, and an empty object where a figure is missing.
    func testReadsShortInterestAndReportDates() throws {
        let json = """
        {"quoteSummary":{"result":[{"defaultKeyStatistics":{"shortPercentOfFloat":{},"sharesShort":{"raw":500},"sharesShortPriorMonth":{"raw":400},
        "sharesShortPreviousMonthDate":{"raw":1794787200}},"earnings":{"earningsChart":{"quarterly":[{"date":"3Q2026","actual":{"raw":0.5},
        "estimate":{"raw":0.4},"surprisePct":"25","reportedDate":{"raw":1793703600}},{"date":"4Q2026","actual":{},"estimate":{"raw":0.4},"reportedDate":{}}]}}}]}}
        """
        let reply = try JSONDecoder().decode(QuoteSummaryResponse.self, from: Data(json.utf8))
        let result = try XCTUnwrap(reply.quoteSummary?.result?.first)
        let f = YahooService.fundamentals(from: result)
        XCTAssertNil(f.shortPercentOfFloat)
        XCTAssertEqual(f.sharesShortChange(lastSplit: nil) ?? 0, 0.25, accuracy: 1e-9)
        XCTAssertEqual(f.sharesShortPriorDate, day("2026-11-16"))
        let quarters = YahooService.earnings(from: result).quarters
        XCTAssertEqual(quarters.map(\.surpriseText), ["Beat by 25.0%", nil])
        XCTAssertEqual(quarters.map(\.reportedDate), [Date(timeIntervalSince1970: 1_793_703_600), nil])
    }
}
