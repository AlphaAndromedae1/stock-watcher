import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The per-day cache: one fetch a day, reused for the rest of that day, and nothing saved from a failed fetch.
final class DailyCacheTests: XCTestCase {

    func testFetchesOnceAndReusesTheSavedCopyForTheDay() async {
        let cache = DataCache()
        let key = "daily-test-\(UUID().uuidString)"
        var calls = 0

        let first: Int? = await cache.dailyValue(Int.self, key: key) {
            calls += 1
            return 42
        }
        let second: Int? = await cache.dailyValue(Int.self, key: key) {
            calls += 1
            return 7
        }

        XCTAssertEqual(first, 42)
        XCTAssertEqual(second, 42, "The second call should reuse today's saved copy")
        XCTAssertEqual(calls, 1)
    }

    /// A failed fetch saves nothing, so the next request tries again instead of reusing a gap.
    func testFailedFetchSavesNothing() async {
        let cache = DataCache()
        let key = "daily-test-\(UUID().uuidString)"

        let failed: Int? = await cache.dailyValue(Int.self, key: key) { nil }
        XCTAssertNil(failed)

        let retried: Int? = await cache.dailyValue(Int.self, key: key) { 5 }
        XCTAssertEqual(retried, 5)
    }

    /// The day stamp is the calendar day, so a copy saved yesterday has a different key from today's.
    func testDayStampIsTheCalendarDay() {
        var components = DateComponents()
        components.year = 2026
        components.month = 11
        components.day = 27
        components.hour = 23
        components.minute = 30
        let date = Calendar(identifier: .gregorian).date(from: components) ?? Date()
        XCTAssertEqual(DataCache.dayStamp(date), "2026-11-27")
    }
}
