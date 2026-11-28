import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

final class CashYieldsTests: XCTestCase {

    /// Hand-worked: market cap = 20 × 10 = 200. Free cash flow yield = 20 / 200 = 0.10.
    /// Dividends 6 and buybacks 4 (both reported as negatives) give (6 + 4) / 200 = 0.05.
    func testYieldsOnHandWorkedExample() {
        let c = CashYieldCalculator.compute(price: 20, dilutedShares: 10, freeCashFlow: 20,
                                            dividendsPaid: -6, buybacks: -4,
                                            latestYear: "2025-12-31", currency: "CAD")
        XCTAssertEqual(c?.marketCap ?? -1, 200, accuracy: 1e-9)
        XCTAssertEqual(c?.freeCashFlowYield ?? -1, 0.10, accuracy: 1e-9)
        XCTAssertEqual(c?.shareholderYield ?? -1, 0.05, accuracy: 1e-9)
        XCTAssertEqual(c?.currency, "CAD")
    }

    /// A missing buyback line is read as none, so only the dividend counts: 6 / 200 = 0.03.
    func testMissingBuybacksCountAsNone() {
        let c = CashYieldCalculator.compute(price: 20, dilutedShares: 10, freeCashFlow: 20,
                                            dividendsPaid: -6, buybacks: nil,
                                            latestYear: "2025-12-31", currency: "CAD")
        XCTAssertEqual(c?.shareholderYield ?? -1, 0.03, accuracy: 1e-9)
        XCTAssertEqual(c?.buybacks ?? -1, 0, accuracy: 1e-9)
    }

    /// Positive and negative sign conventions give the same result, because amounts are taken as absolute values.
    func testSignConventionDoesNotChangeTheYield() {
        let negative = CashYieldCalculator.compute(price: 20, dilutedShares: 10, freeCashFlow: 20,
                                                   dividendsPaid: -6, buybacks: -4,
                                                   latestYear: "2025-12-31", currency: "CAD")
        let positive = CashYieldCalculator.compute(price: 20, dilutedShares: 10, freeCashFlow: 20,
                                                   dividendsPaid: 6, buybacks: 4,
                                                   latestYear: "2025-12-31", currency: "CAD")
        XCTAssertEqual(negative?.shareholderYield ?? -1, positive?.shareholderYield ?? -2, accuracy: 1e-12)
    }

    func testNoYieldWithoutPriceOrShares() {
        XCTAssertNil(CashYieldCalculator.compute(price: 0, dilutedShares: 10, freeCashFlow: 20,
                                                 dividendsPaid: -6, buybacks: -4,
                                                 latestYear: "2025-12-31", currency: "CAD"))
        XCTAssertNil(CashYieldCalculator.compute(price: 20, dilutedShares: nil, freeCashFlow: 20,
                                                 dividendsPaid: -6, buybacks: -4,
                                                 latestYear: "2025-12-31", currency: "CAD"))
    }

    /// Converts U.S.-dollar statements into Canadian dollars, and leaves unsupported pairs alone.
    func testCurrencyConversion() {
        let usd = Currency.conversion(from: "USD", to: "CAD", usdToCad: 1.37)
        XCTAssertEqual(usd.factor, 1.37, accuracy: 1e-9)
        XCTAssertTrue(usd.converted)

        let same = Currency.conversion(from: "CAD", to: "CAD", usdToCad: 1.37)
        XCTAssertEqual(same.factor, 1, accuracy: 1e-9)
        XCTAssertFalse(same.converted)

        let unsupported = Currency.conversion(from: "EUR", to: "CAD", usdToCad: 1.37)
        XCTAssertFalse(unsupported.converted)
    }
}
