import XCTest

/// The Watchlist card and Portfolio screen totals, and how amounts of money read.
final class PortfolioSummaryTests: XCTestCase {

    func testUSHoldingsAreConvertedAndUnpricedOnesLeftOut() throws {
        let summary = try XCTUnwrap(PortfolioSummary.inCAD([
            (Holding(symbol: "RY.TO", shares: 10, costBasis: 100), 120, 1),
            (Holding(symbol: "JNJ", shares: 10, costBasis: 100), 90, 1.4),
            (Holding(symbol: "ENB.TO", shares: 10, costBasis: 50), nil, 1),
            (Holding(symbol: "AAPL", shares: 10, costBasis: 50), 60, nil)
        ]))
        XCTAssertEqual(summary.marketValue, 1200 + 1260, accuracy: 1e-9)
        XCTAssertEqual(summary.cost, 1000 + 1400, accuracy: 1e-9)
        XCTAssertEqual(summary.gainPercent, 2.5, accuracy: 1e-9)
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary.total, 4)
    }

    func testNoUsableHoldingMeansNoSummary() {
        XCTAssertNil(PortfolioSummary.inCAD([]))
        XCTAssertNil(PortfolioSummary.inCAD([(Holding(symbol: "RY.TO", shares: 1, costBasis: 1), nil, 1)]))
    }

    func testCurrencyToCAD() {
        XCTAssertEqual(Currency.toCAD("CAD", usdToCad: nil), 1)
        XCTAssertEqual(Currency.toCAD("usd", usdToCad: 1.4), 1.4)
        XCTAssertNil(Currency.toCAD("USD", usdToCad: nil))
        XCTAssertNil(Currency.toCAD("GBP", usdToCad: 1.4))
        XCTAssertNil(Currency.toCAD(nil, usdToCad: 1.4))
    }

    func testMoney() {
        XCTAssertEqual(Fmt.money(1234.5), "$1,234.50")
        XCTAssertEqual(Fmt.money(-33.23), "-$33.23")
        XCTAssertEqual(Fmt.money(1234.5, currency: "USD"), "US$1,234.50")
        XCTAssertEqual(Fmt.money(10, currency: "GBP"), "10.00 GBP")
        XCTAssertEqual(Fmt.signedMoney(0), "+$0.00")
        XCTAssertEqual(Fmt.signedMoney(-5, currency: "USD"), "-US$5.00")
        XCTAssertEqual(Fmt.money(nil), "—")
    }
}
