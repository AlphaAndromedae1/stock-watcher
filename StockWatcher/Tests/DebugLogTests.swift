import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The error log: entries are written, read back newest first, and keep their text intact.
final class DebugLogTests: XCTestCase {

    func testRecordedEntriesReadBackNewestFirst() {
        let log = DebugLog()
        log.clear()
        log.record(.warning, category: "yahoo", "HTTP 404 for /v1/test")
        log.record(.error, category: "news", "Headlines failed for RY.TO")

        let entries = log.entries()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.first?.level, .error)
        XCTAssertEqual(entries.first?.category, "news")
        XCTAssertEqual(entries.first?.message, "Headlines failed for RY.TO")
        XCTAssertEqual(entries.last?.level, .warning)
        XCTAssertNotNil(entries.first?.date)
        log.clear()
    }

    /// A message can contain the separator, and it still reads back whole.
    func testMessageWithTheSeparatorIsKeptWhole() {
        let log = DebugLog()
        log.clear()
        log.record(.error, category: "vix", "Could not read a | b | c")

        XCTAssertEqual(log.entries().first?.message, "Could not read a | b | c")
        log.clear()
    }
}
