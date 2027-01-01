import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

final class QuantTests: XCTestCase {

    private func candles(from closes: [Double], volume: Double = 1_000_000) -> [Candle] {
        var day = Date(timeIntervalSince1970: 1_600_000_000)
        return closes.map { c in
            defer { day = day.addingTimeInterval(86_400) }
            return Candle(date: day, open: c, high: c * 1.01, low: c * 0.99, close: c, volume: volume)
        }
    }

    // MARK: Graham

    func testGrahamNumberAndMargin() {
        // EPS = 20/10 = 2, book/share = 20/2 = 10 → √(22.5 × 2 × 10) = √450 ≈ 21.2132
        let g = QuantMetrics.graham(price: 20, trailingPE: 10, priceToBook: 2)
        XCTAssertNotNil(g)
        XCTAssertEqual(g?.value ?? .nan, 21.2132, accuracy: 1e-3)
        XCTAssertEqual(g?.marginOfSafety ?? .nan, 0.05719, accuracy: 1e-4)
    }

    func testGrahamNilForLossMakers() {
        XCTAssertNil(QuantMetrics.graham(price: 20, trailingPE: -5, priceToBook: 2))
    }

    // MARK: Sector P/E

    func testSectorMedianAndPremium() {
        let even = QuantMetrics.sectorValuation(ownPE: 20, peerPEs: [10, 15, 25, 30], sectorName: "Energy")
        XCTAssertEqual(even?.peerMedianPE ?? .nan, 20, accuracy: 1e-9)
        XCTAssertEqual(even?.premium ?? .nan, 0, accuracy: 1e-9)

        let flat = QuantMetrics.sectorValuation(ownPE: 20, peerPEs: [10, 10, 10], sectorName: "Energy")
        XCTAssertEqual(flat?.premium ?? .nan, 1.0, accuracy: 1e-9)

        XCTAssertNil(QuantMetrics.sectorValuation(ownPE: 20, peerPEs: [10, 12], sectorName: "Energy"))
    }

    func testPeersExcludeSelfAndStayInSector() {
        guard let p = QuantMetrics.peers(for: "RY.TO") else {
            XCTFail("expected peers for a catalog symbol")
            return
        }
        XCTAssertEqual(p.group, "Banks")
        XCTAssertEqual(Set(p.symbols), ["TD.TO", "BNS.TO", "BMO.TO", "CM.TO", "NA.TO"])
        // Insurers and the rest aren't compared with banks, and a sector isn't cut off at six names.
        let intact = QuantMetrics.peers(for: "IFC.TO")
        XCTAssertEqual(intact?.group, "Non-bank financials")
        XCTAssertEqual(intact?.symbols.count, 7)
        XCTAssertEqual(intact?.symbols.contains("RY.TO"), false)
        XCTAssertEqual(QuantMetrics.peers(for: "ENB.TO")?.symbols.count, 9)
    }

    // MARK: Momentum

    func testMomentumRendersOnOneYearWindow() {
        // Yahoo's 1-year window is ~252 bars. The strict 12-1 start would be out of
        // range, so the clamp must still produce a value.
        let closes = (0..<252).map { 100 * pow(1.001, Double($0)) }
        XCTAssertNotNil(QuantMetrics.momentum(closes))
        // Window runs from bar 0 to bar 230 (skipping the last 21 bars).
        XCTAssertEqual(QuantMetrics.momentum(closes) ?? .nan, pow(1.001, 230) - 1, accuracy: 1e-9)
    }

    /// 40 days of prices gave "1-year" figures, and a loss against an index that had the whole year.
    func testNewListingGetsNoOneYearFigures() {
        let young = candles(from: (0..<40).map { 100 + Double($0) })
        let index = candles(from: (0..<252).map { 100 + Double($0) })
        XCTAssertNil(QuantMetrics.momentum(young.map(\.close)))
        XCTAssertNil(QuantMetrics.returnPerRisk(closes: young.map(\.close), volatility: 0.2))
        XCTAssertNotNil(QuantMetrics.returnPerRisk(closes: index.map(\.close), volatility: 0.2))
        XCTAssertEqual(RelativeStrengthAnalyzer.compute(stock: young, index: index, benchmarkName: "X")?.windows.map(\.label), ["1M"])
        XCTAssertEqual(RelativeStrengthAnalyzer.compute(stock: index, index: index, benchmarkName: "X")?.windows.map(\.label),
                       ["1M", "3M", "6M", "1Y"])
        XCTAssertFalse(ChartSignalScanner.scan(young).contains { $0.title.contains("52-week") })
        XCTAssertTrue(ChartSignalScanner.scan(index).contains { $0.title.contains("52-week") })
        XCTAssertFalse(ChartRange.oneYear.isCovered(by: 40))
        XCTAssertTrue(ChartRange.oneYear.isCovered(by: 250))
    }

    // MARK: Risk

    func testDrawdowns() {
        let closes: [Double] = [100, 120, 60, 90]
        XCTAssertEqual(QuantMetrics.maxDrawdown(closes) ?? .nan, -0.5, accuracy: 1e-9)
        XCTAssertEqual(QuantMetrics.currentDrawdown(closes) ?? .nan, -0.25, accuracy: 1e-9)
    }

    func testConstantSeriesHasZeroVolatilityAndNoReturnPerRisk() {
        let closes = Array(repeating: 50.0, count: 40)
        XCTAssertEqual(QuantMetrics.volatility(closes) ?? .nan, 0, accuracy: 1e-12)
        XCTAssertNil(QuantMetrics.returnPerRisk(closes: closes, volatility: 0))
    }

    func testAverageDollarVolume() {
        let c = candles(from: Array(repeating: 10.0, count: 30), volume: 1_000_000)
        XCTAssertEqual(QuantMetrics.averageDollarVolume(c) ?? .nan, 10_000_000, accuracy: 1)
    }

    // MARK: Withholding

    func testWithholdingDragOnlyForUSDividendsInTFSA() {
        let tfsa = QuantMetrics.withholding(symbol: "AAPL", dividendYield: 0.04, account: .tfsa)
        XCTAssertEqual(tfsa?.drag ?? .nan, 0.006, accuracy: 1e-9)

        let rrsp = QuantMetrics.withholding(symbol: "AAPL", dividendYield: 0.04, account: .rrsp)
        XCTAssertEqual(rrsp?.drag ?? .nan, 0, accuracy: 1e-9)

        let canadian = QuantMetrics.withholding(symbol: "RY.TO", dividendYield: 0.04, account: .tfsa)
        XCTAssertEqual(canadian?.drag ?? .nan, 0, accuracy: 1e-9)

        XCTAssertNil(QuantMetrics.withholding(symbol: "AAPL", dividendYield: 0, account: .tfsa))
    }

    func testPayerFollowsTheMarkThenTheCountry() {
        func payer(_ symbol: String, fund: Bool = false, mark: Bool? = nil, _ country: String? = nil) -> QuantMetrics.DividendPayer {
            QuantMetrics.payer(symbol: symbol, isFund: fund, markedForeign: mark, country: country)
        }
        // U.S. tickers. Apple is foreign property too, so that mark alone mustn't drop its 15%.
        XCTAssertEqual(payer("AAPL", "United States"), .us)
        XCTAssertEqual(payer("AAPL", mark: true, "United States"), .us)
        XCTAssertEqual(payer("AAPL"), .us)
        XCTAssertEqual(payer("TSM", "Taiwan"), .other("Taiwan"))
        XCTAssertEqual(payer("SHOP", "Canada"), .canadian)
        XCTAssertEqual(payer("SHOP", mark: false), .canadian)
        XCTAssertEqual(payer("VTI", fund: true), .us)
        // Canadian listings. An address abroad doesn't change one until it's marked.
        XCTAssertEqual(payer("WCN.TO", "United States"), .canadian)
        XCTAssertEqual(payer("AAPL.NE", mark: true, "United States"), .us)
        XCTAssertEqual(payer("AAPL.NE", mark: true), .us)
        XCTAssertEqual(payer("TSM.NE", mark: true, "Taiwan"), .other("Taiwan"))
        XCTAssertEqual(payer("XEQT.TO", fund: true), .canadian)
        XCTAssertEqual(payer("VOD.L"), .other(nil))
    }

    /// CIBC's CDR FAQ: U.S. tax applies as if the shares were held directly, so a TFSA loses it and an RRSP doesn't.
    func testMarkedCDRIsWithheldLikeTheUSStock() {
        func note(_ account: TaxAccount) -> WithholdingNote? {
            QuantMetrics.withholding(symbol: "JNJ.NE", dividendYield: 0.03, account: account, markedForeign: true)
        }
        XCTAssertEqual(note(.tfsa)?.drag ?? .nan, 0.0045, accuracy: 1e-12)
        XCTAssertEqual(note(.rrsp)?.withheld, false)
        XCTAssertEqual(note(.nonRegistered)?.withheld, true)
        XCTAssertEqual(note(.nonRegistered)?.text.contains("dividend tax credit"), false)
        let taiwan = QuantMetrics.withholding(symbol: "TSM", dividendYield: 0.01, account: .rrsp, country: "Taiwan")
        XCTAssertNil(taiwan?.drag)
        XCTAssertEqual(taiwan?.text.contains("exempt"), false)
    }

    // MARK: Snapshot gating

    func testSnapshotHidesGrahamAndSectorForFunds() {
        let c = candles(from: (0..<260).map { 50 * pow(1.0005, Double($0)) })
        let s = QuantMetrics.snapshot(symbol: "XEQT.TO", candles: c, benchmark: nil,
                                      price: 50, trailingPE: 12, priceToBook: 2,
                                      dividendYield: 0.03, isOperatingCompany: false, isFund: true,
                                      sectorName: "Financials", peerPEs: [10, 15, 20],
                                      account: .nonRegistered)
        XCTAssertNil(s.graham)
        XCTAssertNil(s.sector)
        XCTAssertNotNil(s.momentum)
        XCTAssertNotNil(s.volatility)
        XCTAssertNotNil(s.withholding)
    }
}
