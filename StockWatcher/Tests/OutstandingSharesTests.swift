import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The share count fallback for names that report only shares outstanding.
final class OutstandingSharesTests: XCTestCase {

    /// The latest-year value wins over the series. The two values differ here, so the test shows which one is used.
    func testLatestYearIsPreferred() {
        let series = ["annualOrdinarySharesNumber": [
            AnnualPoint(asOfDate: "2025-12-31", value: 2_182_000_000),
            AnnualPoint(asOfDate: "2024-12-31", value: 2_177_956_195)
        ]]
        let latest = ["annualOrdinarySharesNumber": 2_190_000_000.0]
        XCTAssertEqual(MagicFormulaRunner.outstandingShares(latest: latest, series: series), 2_190_000_000)
    }

    /// Without the latest-year value, the newest point of the series is used. The series is newest first.
    func testNewestSeriesPointIsTheFallback() {
        let series = ["annualOrdinarySharesNumber": [
            AnnualPoint(asOfDate: "2025-12-31", value: 2_182_000_000),
            AnnualPoint(asOfDate: "2024-12-31", value: 2_177_956_195)
        ]]
        XCTAssertEqual(MagicFormulaRunner.outstandingShares(latest: nil, series: series), 2_182_000_000)
    }

    /// With no shares outstanding at all, there's nothing to use, so the caller falls back to market cap.
    func testNoSharesOutstandingGivesNil() {
        XCTAssertNil(MagicFormulaRunner.outstandingShares(latest: ["annualEBIT": 1], series: [:]))
    }
}
