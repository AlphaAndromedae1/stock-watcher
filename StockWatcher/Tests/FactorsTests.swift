import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

final class FactorsTests: XCTestCase {

    /// Hand-worked: average assets = (100 + 90) / 2 = 95. Accruals = (10 − 15) / 95 ≈ −0.0526.
    /// Negative accruals mean operating cash flow exceeds net income, which is the good direction.
    func testAccrualsOnHandWorkedExample() {
        let value = Factors.accruals(netIncome: 10, operatingCashFlow: 15,
                                     totalAssets: 100, priorTotalAssets: 90)
        XCTAssertEqual(value ?? .nan, -5.0 / 95.0, accuracy: 1e-9)
    }

    func testAccrualsNeedThePriorYear() {
        XCTAssertNil(Factors.accruals(netIncome: 10, operatingCashFlow: 15,
                                      totalAssets: 100, priorTotalAssets: nil))
    }

    /// Hand-worked: gross profit 80 ÷ total assets 100 = 0.8.
    func testGrossProfitability() {
        let value = Factors.grossProfitability(grossProfit: 80, totalAssets: 100)
        XCTAssertEqual(value ?? .nan, 0.8, accuracy: 1e-9)
        XCTAssertNil(Factors.grossProfitability(grossProfit: 80, totalAssets: 0))
    }

    /// Hand-worked: equity 60 ÷ market value (20 × 10 = 200) = 0.3.
    func testBookToMarket() {
        let value = Factors.bookToMarket(equity: 60, marketCap: 200)
        XCTAssertEqual(value ?? .nan, 0.3, accuracy: 1e-9)
        XCTAssertNil(Factors.bookToMarket(equity: 60, marketCap: 0))
    }
}
