import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// A brief stall is retried once. Cancellations and server errors are not retried, and cancelled requests are not logged as errors.
final class NetworkRetryTests: XCTestCase {

    func testTimeoutsAndDroppedConnectionsAreRetried() {
        XCTAssertTrue(YahooService.isTransientStall(URLError(.timedOut)))
        XCTAssertTrue(YahooService.isTransientStall(URLError(.networkConnectionLost)))
    }

    func testCancellationsServerErrorsAndOfflineAreNotRetried() {
        XCTAssertFalse(YahooService.isTransientStall(URLError(.cancelled)))
        XCTAssertFalse(YahooService.isTransientStall(URLError(.badServerResponse)))
        XCTAssertFalse(YahooService.isTransientStall(URLError(.notConnectedToInternet)))
    }

    func testOnlyCancelledRequestsAreQuietInTheLog() {
        XCTAssertTrue(URLError(.cancelled).isCancelledRequest)
        XCTAssertTrue(CancellationError().isCancelledRequest)
        XCTAssertFalse(URLError(.timedOut).isCancelledRequest)
    }
}
