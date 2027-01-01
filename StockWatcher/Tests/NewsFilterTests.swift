import Foundation
import XCTest

/// Which headlines are shown, and the position-size note that shares the Portfolio screen's limit.
final class NewsFilterTests: XCTestCase {

    private func item(_ title: String, _ time: Double) -> NewsItem {
        NewsItem(title: title, link: nil, date: Date(timeIntervalSince1970: time))
    }

    func testNewestFirstAndOnlyTheCompany() {
        let items = [item("Royal Bank raises its dividend", 1), item("Rayonier (RYN) tops estimates", 3),
                     item("RBC names a new chief executive", 2)]
        XCTAssertEqual(NewsFilter.pick(items, symbol: "RY.TO", name: "Royal Bank of Canada").map(\.title),
                       ["RBC names a new chief executive", "Royal Bank raises its dividend"])
    }

    /// Short names match whole words in capitals only, and "(T)" is AT&T, not TELUS.
    func testShortNamesDoNotMatchInsideOtherText() {
        let items = [item("How cn can change", 1), item("AT&T (T) cuts jobs", 2)]
        XCTAssertTrue(NewsFilter.pick(items, symbol: "CNR.TO", name: "Canadian National Railway").isEmpty)
        XCTAssertTrue(NewsFilter.pick(items, symbol: "T.TO", name: "TELUS Corp.").isEmpty)
        XCTAssertEqual(NewsFilter.pick([item("Why TSX:T looks cheap", 1)], symbol: "T.TO", name: nil).count, 1)
    }

    /// With no name to look for, every headline stays.
    func testUnknownCompanyKeepsEveryHeadline() {
        XCTAssertEqual(NewsFilter.pick([item("Markets rise", 1)], symbol: "ZZZ", name: nil).count, 1)
    }

    /// Risking 100 at 1 a share buys 100 shares for 1,000: 10% of 10,000, but 50% of 2,000.
    func testLargePositionIsNoted() {
        XCTAssertNil(PositionSizer.size(account: 10_000, maxRiskUSD: 100, entry: 10, stop: 9).note)
        XCTAssertEqual(PositionSizer.size(account: 2_000, maxRiskUSD: 100, entry: 10, stop: 9).note?.contains("50%"), true)
    }
}
