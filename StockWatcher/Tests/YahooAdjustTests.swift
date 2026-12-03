import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The phone's price rows are adjusted for dividends and splits: each factor is the adjusted close divided by the close.
final class YahooAdjustTests: XCTestCase {

    func testFactorsAreAdjustedCloseOverCloseAndBadBarsAreSkipped() throws {
        let json = """
        {
          "meta": {},
          "timestamp": [1000, 2000, 3000],
          "indicators": {
            "quote": [{
              "open": [100, 101, null],
              "high": [101, 102, null],
              "low": [99, 100, null],
              "close": [100, 101, null],
              "volume": [1, 2, 3]
            }],
            "adjclose": [{ "adjclose": [90, null, 1] }]
          }
        }
        """
        let result = try JSONDecoder().decode(ChartResponse.Result.self, from: Data(json.utf8))
        let pair = YahooService.candlesAndFactors(from: result)
        XCTAssertEqual(pair.candles.count, 2, "the bar with null prices is skipped")
        XCTAssertEqual(pair.factors.count, 2)
        XCTAssertEqual(pair.factors[0], 0.9, accuracy: 1e-9)
        XCTAssertEqual(pair.factors[1], 1.0, accuracy: 1e-9, "a bar with no adjusted close keeps its prices")
        XCTAssertEqual(pair.candles[0].open * pair.factors[0], 90.0, accuracy: 1e-9)
    }
}
