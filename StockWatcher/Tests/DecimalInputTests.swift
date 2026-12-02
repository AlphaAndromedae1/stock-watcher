import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Typed numbers are read in the device's own number format, so a comma can be a decimal point or a thousands separator.
final class DecimalInputTests: XCTestCase {

    private let english = Locale(identifier: "en_CA")
    private let french = Locale(identifier: "fr_CA")

    func testEnglishReadsCommasAsThousandsSeparators() {
        XCTAssertEqual(DecimalInput.parse("1,500.25", locale: english), 1500.25)
        XCTAssertEqual(DecimalInput.parse(" 12.5 ", locale: english), 12.5)
    }

    func testCommaDecimalLocaleReadsACommaAsThePoint() {
        XCTAssertEqual(DecimalInput.parse("1,5", locale: french), 1.5)
        XCTAssertEqual(DecimalInput.parse("12,75", locale: french), 12.75)
    }

    func testBadInputIsNil() {
        XCTAssertNil(DecimalInput.parse("abc", locale: english))
        XCTAssertNil(DecimalInput.parse("", locale: english))
    }
}
