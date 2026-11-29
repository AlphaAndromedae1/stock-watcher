import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The VIX download path, served by the sample responses: the request, the redirect-free read, and the parse all run.
final class CboeVIXDownloadTests: XCTestCase {

    func testDownloadedHistoryGivesTheLatestCloseAndItsChange() async {
        SampleDataProtocol.enable()
        _ = DataCache.shared.purge(olderThan: 0)

        let level = await CboeVIX.latest()

        XCTAssertEqual(level?.date, "11/27/2026")
        XCTAssertEqual(level?.price ?? .nan, 23.81, accuracy: 1e-9)
        XCTAssertEqual(level?.changePercent ?? .nan, (23.81 - 26.80) / 26.80 * 100, accuracy: 1e-9)
    }
}
