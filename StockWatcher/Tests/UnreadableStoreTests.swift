import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// A saved file that won't decode is kept aside, so the next save can't erase it.
final class UnreadableStoreTests: XCTestCase {

    func testUnreadableHoldingsAreKeptBeforeTheNextSave() {
        let suiteName = "test.unreadable.holdings"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        let bytes = Data("not json".utf8)
        defaults.set(bytes, forKey: "holdings.v1")

        let store = HoldingsStore(defaults: defaults)
        XCTAssertTrue(store.all().isEmpty)
        // The next save writes the new holding over the main key, but the unreadable bytes are still there.
        store.save(Holding(symbol: "XYZ", shares: 1, costBasis: 1, account: .tfsa))
        XCTAssertEqual(store.all().count, 1)
        XCTAssertEqual(defaults.data(forKey: "holdings.v1.unreadable"), bytes)
    }
}
