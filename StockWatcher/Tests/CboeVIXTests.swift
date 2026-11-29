import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The CBOE VIX parsing, checked with fixed rows in the layout CBOE publishes.
final class CboeVIXTests: XCTestCase {

    private let sample = """
    DATE,OPEN,HIGH,LOW,CLOSE
    11/25/2026,28.16,34.95,27.49,28.29
    11/26/2026,27.18,27.54,26.57,26.80
    11/27/2026,24.89,27.52,23.81,23.81
    """

    /// The latest close is the last row, and the change is measured from the close before it.
    func testLatestCloseAndChangeFromThePreviousClose() {
        let level = CboeVIX.parse(sample)
        XCTAssertEqual(level?.date, "11/27/2026")
        XCTAssertEqual(level?.price ?? .nan, 23.81, accuracy: 1e-9)
        XCTAssertEqual(level?.changePercent ?? .nan, (23.81 - 26.80) / 26.80 * 100, accuracy: 1e-9)
    }

    /// Blank lines and the header are skipped, and a trailing newline doesn't change the result.
    func testHeaderAndBlankLinesAreSkipped() {
        let level = CboeVIX.parse("DATE,OPEN,HIGH,LOW,CLOSE\n\n11/26/2026,27.18,27.54,26.57,26.80\n11/27/2026,24.89,27.52,23.81,23.81\n")
        XCTAssertEqual(level?.price ?? .nan, 23.81, accuracy: 1e-9)
    }

    /// A change needs two closes, so a single row gives nothing rather than a change of zero.
    func testOneRowGivesNothing() {
        XCTAssertNil(CboeVIX.parse("DATE,OPEN,HIGH,LOW,CLOSE\n11/27/2026,24.89,27.52,23.81,23.81"))
    }

    /// The card shows the VIX close date as "27 Nov", and shows nothing when there's no VIX.
    func testMarketMoodShowsTheVIXCloseDate() {
        let mood = MarketMood(vix: 23.81, vixChangePercent: -11.16, vixc: nil, asOf: Date(), vixDate: "11/27/2026")
        XCTAssertEqual(mood.vixCloseLabel, "27 Nov")
        let noVIX = MarketMood(vix: nil, vixChangePercent: nil, vixc: 15.9, asOf: Date(), vixDate: "11/27/2026")
        XCTAssertNil(noVIX.vixCloseLabel)
    }
}
