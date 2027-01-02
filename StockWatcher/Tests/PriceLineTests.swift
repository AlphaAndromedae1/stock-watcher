import XCTest

final class PriceLineTests: XCTestCase {
    private func bar(_ day: Int, _ hour: Int, _ close: Double) -> Candle {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        return Candle(date: date, open: close, high: close, low: close, close: close, volume: 1)
    }

    private func quote(_ price: Double, previous: Double) -> Quote {
        Quote(symbol: "XEQT.TO", shortName: nil, currency: "CAD", price: price, previousClose: previous, exchange: nil, asOf: Date())
    }

    /// XEQT on 31 December: it opened under the previous close and ended lower, after days of gains.
    func testTheLineRunsFromThePreviousCloseToThePrice() {
        let line = PriceLine(candles: [bar(30, 10, 43), bar(30, 16, 44.36), bar(31, 10, 44.1), bar(31, 12, 44.3), bar(31, 16, 44.17)],
                             quote: quote(44.17, previous: 44.36))
        XCTAssertEqual(line.values, [44.36, 44.1, 44.3, 44.17, 44.17])
        XCTAssertTrue(line.coversDay)
    }

    func testDailyBarsDoNotCountAsTheDay() {
        let line = PriceLine(candles: [bar(29, 16, 43), bar(30, 16, 44.36), bar(31, 16, 44.17)], quote: quote(44.17, previous: 44.36))
        XCTAssertEqual(line.values, [43, 44.36, 44.17])
        XCTAssertFalse(line.coversDay)
    }

    func testTheFirstBarOfTheDayAlreadyMakesALine() {
        let line = PriceLine(candles: [bar(31, 10, 44.1)], quote: quote(44.1, previous: 44.36))
        XCTAssertEqual(line.values, [44.36, 44.1, 44.1])
        XCTAssertTrue(line.coversDay)
    }

    func testALongDayIsThinnedButKeepsItsEnds() {
        let start = bar(31, 0, 1).date
        let bars = (0..<276).map { i in
            Candle(date: start.addingTimeInterval(Double(i) * 300), open: 1, high: 1, low: 1, close: Double(i), volume: 1)
        }
        let line = PriceLine(candles: bars, quote: quote(300, previous: -5))
        XCTAssertLessThan(line.values.count, 100)
        XCTAssertEqual(line.values.first, -5)
        XCTAssertEqual(line.values.last, 300)
    }

    func testNoBarsMakeNoLine() {
        XCTAssertEqual(PriceLine(candles: [], quote: quote(1, previous: 1)).values, [])
    }
}
