import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The drawdown alert: fires when the price is at least the set percentage below its one-year high.
final class DrawdownAlertTests: XCTestCase {

    private func alert(_ threshold: Double, kind: PriceAlert.Kind = .drawdownBelow) -> PriceAlert {
        PriceAlert(symbol: "RY.TO", name: "Royal Bank", kind: kind, threshold: threshold)
    }

    /// A 20% threshold is stored as -0.20. A price 20% below the high fires; one a point higher does not.
    func testFiresAtTheThresholdAndNotBeyondIt() {
        let a = alert(-0.20)
        XCTAssertTrue(a.drawdownTriggered(price: 80, yearHigh: 100))
        XCTAssertTrue(a.drawdownTriggered(price: 70, yearHigh: 100))
        XCTAssertFalse(a.drawdownTriggered(price: 81, yearHigh: 100))
        XCTAssertFalse(a.drawdownTriggered(price: 100, yearHigh: 100))
    }

    /// A missing or zero high never fires, rather than dividing by zero.
    func testNoHighNeverFires() {
        XCTAssertFalse(alert(-0.20).drawdownTriggered(price: 50, yearHigh: 0))
    }

    /// Price alerts and rating alerts never use the drawdown check.
    func testOtherKindsNeverFireOnADrawdown() {
        XCTAssertFalse(alert(-0.20, kind: .priceBelow).drawdownTriggered(price: 50, yearHigh: 100))
        XCTAssertFalse(alert(0, kind: .ratingSell).drawdownTriggered(price: 50, yearHigh: 100))
    }

    /// The description reads the threshold as a positive percentage.
    func testDescriptionShowsThePercentage() {
        XCTAssertEqual(alert(-0.20).describe, "Down 20% or more from its 1-year high")
    }
}
