import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The Bank of Canada rate parsing, checked with fixed JSON so no network call is made.
final class BankOfCanadaFXTests: XCTestCase {

    /// Three days: the 25th is a holiday with no rate, so it has no FXUSDCAD entry.
    private let sample = Data("""
    {"observations":[
      {"d":"2026-11-23","FXUSDCAD":{"v":"1.3712"}},
      {"d":"2026-11-24","FXUSDCAD":{"v":"1.3701"}},
      {"d":"2026-11-25"}
    ]}
    """.utf8)

    /// The newest day with a rate is used, so a day with no rate is skipped.
    func testLatestSkipsADayWithNoRate() {
        let rate = BankOfCanadaFX.parseLatest(sample)
        XCTAssertEqual(rate?.date, "2026-11-24")
        XCTAssertEqual(rate?.usdToCad ?? .nan, 1.3701, accuracy: 1e-9)
    }

    /// A day with a published rate uses that day's rate.
    func testRateOnAPublishedDayIsThatDaysRate() {
        let rate = BankOfCanadaFX.parseOnOrBefore(sample, dateString: "2026-11-23")
        XCTAssertEqual(rate?.usdToCad ?? .nan, 1.3712, accuracy: 1e-9)
    }

    /// A weekend or holiday takes the last rate published before it.
    func testDayWithNoRateTakesTheEarlierOne() {
        let rate = BankOfCanadaFX.parseOnOrBefore(sample, dateString: "2026-11-25")
        XCTAssertEqual(rate?.date, "2026-11-24")
    }

    /// A day before any published rate has nothing to fall back on.
    func testDayBeforeTheFirstRateGivesNothing() {
        XCTAssertNil(BankOfCanadaFX.parseOnOrBefore(sample, dateString: "2026-11-01"))
    }

    /// The recent-observations request lists the newest day first. The newest rate is still the one with the latest date.
    func testLatestIsTheNewestDayWhateverTheOrder() {
        let newestFirst = Data("""
        {"observations":[
          {"d":"2026-11-25"},
          {"d":"2026-11-24","FXUSDCAD":{"v":"1.3701"}},
          {"d":"2026-11-23","FXUSDCAD":{"v":"1.3712"}}
        ]}
        """.utf8)
        XCTAssertEqual(BankOfCanadaFX.parseLatest(newestFirst)?.date, "2026-11-24")
        XCTAssertEqual(BankOfCanadaFX.parseOnOrBefore(newestFirst, dateString: "2026-11-25")?.date, "2026-11-24")
    }

    /// A malformed reply gives nothing, so the app leaves the figures out rather than guessing a rate.
    func testMalformedReplyGivesNothing() {
        XCTAssertNil(BankOfCanadaFX.parseLatest(Data("not json".utf8)))
    }
}
