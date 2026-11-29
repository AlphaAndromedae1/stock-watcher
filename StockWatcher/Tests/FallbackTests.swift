import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The fallbacks the widget relies on: a primary result is used when it has data, a fallback otherwise, and a quote can
/// be built from bars alone when the market is closed.
final class FallbackTests: XCTestCase {

    private func bar(_ day: Int, hour: Int = 16, close: Double) -> Candle {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour)) ?? Date()
        return Candle(date: date, open: close, high: close, low: close, close: close, volume: 1)
    }

    func testPrimaryWithDataIsUsedWithoutTheFallback() async {
        var fallbackCalls = 0
        let picked = await FirstWithData.pick([1, 2, 3], hasData: { !$0.isEmpty }, fallback: {
            fallbackCalls += 1
            return [9]
        })
        XCTAssertEqual(picked, [1, 2, 3])
        XCTAssertEqual(fallbackCalls, 0)
    }

    func testEmptyPrimaryFallsBack() async {
        let picked = await FirstWithData.pick([Int](), hasData: { !$0.isEmpty }, fallback: { [9] })
        XCTAssertEqual(picked, [9])
    }

    func testMissingPrimaryFallsBack() async {
        let picked = await FirstWithData.pick(nil, hasData: { (_: [Int]) in true }, fallback: { [7] })
        XCTAssertEqual(picked, [7])
    }

    func testNothingFromEitherGivesNothing() async {
        let picked = await FirstWithData.pick([Int](), hasData: { !$0.isEmpty }, fallback: { nil })
        XCTAssertNil(picked)
    }

    /// With the market closed, the last bar's close is the price and the prior day's close is the reference.
    func testLastSessionQuoteUsesTheLastCloseAndThePriorDay() {
        let bars = [bar(23, close: 226.0), bar(24, close: 233.10), bar(25, close: 235.19)]
        let quote = YahooService.lastSessionQuote(symbol: "KXS.TO", candles: bars)
        XCTAssertEqual(quote.price, 235.19, accuracy: 1e-9)
        XCTAssertEqual(quote.previousClose, 233.10, accuracy: 1e-9)
    }

    /// With no bars at all, the quote is zero rather than a crash, and the widget drops the row.
    func testLastSessionQuoteWithNoBarsIsZero() {
        let quote = YahooService.lastSessionQuote(symbol: "GC=F", candles: [])
        XCTAssertEqual(quote.price, 0, accuracy: 1e-9)
    }
}
