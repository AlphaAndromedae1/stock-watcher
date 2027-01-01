import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The signal log: rows are appended, duplicates are skipped, months are kept in separate files, and the export has one header.
final class SignalLogStoreTests: XCTestCase {

    private var dir: URL!
    private var store: SignalLogStore!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        store = SignalLogStore(directory: dir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func row(_ date: String, _ symbol: String, rec: String = "Buy") -> SignalRow {
        SignalRow(date: date, symbol: symbol, votes: 28, avg: 0.2, rec: rec, flow: "Neutral flow",
                  setups: "20-day breakout", close: 181.68, fetchedAt: "2026-12-01T21:30:00Z")
    }

    private func lines(of url: URL) -> [String] {
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// The screens say "uptrend", but the log's words must stay as they are: the scoring scripts group by them.
    func testTheLogKeepsItsRatingWords() {
        XCTAssertEqual(Recommendation.allCases.map(\.label), ["Strong Sell", "Sell", "Neutral", "Buy", "Strong Buy"])
        XCTAssertEqual(Recommendation.allCases.map(\.trendLabel),
                       ["Strong downtrend", "Downtrend", "Mixed", "Uptrend", "Strong uptrend"])
    }

    func testLastLoggedDateIsTheNewestAcrossMonths() {
        store.append([row("2026-12-01", "RY.TO"), row("2026-11-30", "RY.TO"), row("2026-11-30", "TD.TO")])
        XCTAssertEqual(store.lastLoggedDates(), ["RY.TO": "2026-12-01", "TD.TO": "2026-11-30"])
    }

    func testARunStartsWithTheStalestNames() {
        let entries = Array(TSXCatalog.all.prefix(4))
        let last = [entries[0].symbol: "2026-12-02", entries[1].symbol: "2026-12-01", entries[3].symbol: "2026-12-02"]
        XCTAssertEqual(SignalLogRunner.pending(entries, lastLogged: last, lastPriced: last, target: "2026-12-03")
                        .map(\.symbol), [2, 1, 0, 3].map { entries[$0].symbol })
    }

    func testANameIsDoneOnlyWithBothItsRatingAndItsPrice() {
        let entries = Array(TSXCatalog.all.prefix(2))
        let logged = [entries[0].symbol: "2026-12-02", entries[1].symbol: "2026-12-02"]
        let priced = [entries[0].symbol: "2026-12-02", entries[1].symbol: "2026-12-01"]
        XCTAssertEqual(SignalLogRunner.pending(entries, lastLogged: logged, lastPriced: priced, target: "2026-12-02")
                        .map(\.symbol), [entries[1].symbol])
    }

    /// 205 daily bars that wander up and down, the last on 2026-12-31.
    private var sampleBars: [Candle] {
        let end = Date(timeIntervalSince1970: 1_798_727_400)   // 2026-12-31 14:30 UTC
        return (0..<205).map { i in
            let close = 100 + 8 * sin(Double(i) / 9) + Double(i) / 40
            return Candle(date: end.addingTimeInterval(Double(i - 204) * 86_400), open: close - 0.3, high: close + 1,
                          low: close - 1, close: close, volume: 1_000_000 + Double(i % 7) * 50_000)
        }
    }

    func testMissedSessionsAreFilledInFromTheBarsUpToThatDay() throws {
        let bars = sampleBars
        let rows = SignalLogRunner.missingRows(symbol: "RY.TO", bars: bars, logged: ["2026-12-28", "2026-12-30"],
                                               fetched: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(rows.map(\.date), ["2026-12-29", "2026-12-31"])
        // The filled-in row is what a run on that day would have logged.
        let onTheDay = SignalLogRunner.missingRows(symbol: "RY.TO", bars: Array(bars.dropLast(2)), logged: [],
                                                   fetched: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(rows.first, try XCTUnwrap(onTheDay.first))
    }

    func testANameNeverLoggedGetsOnlyTheNewestSession() {
        let rows = SignalLogRunner.missingRows(symbol: "RY.TO", bars: sampleBars, logged: [], fetched: Date())
        XCTAssertEqual(rows.map(\.date), ["2026-12-31"])
    }

    func testSessionsWithTooFewBarsBehindThemStayMissing() {
        let rows = SignalLogRunner.missingRows(symbol: "RY.TO", bars: sampleBars, logged: ["2026-12-01"], fetched: Date())
        XCTAssertEqual(rows.map(\.date), ["2026-12-26", "2026-12-27", "2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31"])
    }

    func testPriceDatesComeFromThePriceFiles() {
        store.upsertPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 1, close: 1)])
        XCTAssertEqual(store.lastPriceDates(), ["RY.TO": "2026-12-01"])
        XCTAssertEqual(store.lastLoggedDates(), [:])
    }

    func testAStatusFromAnEarlierBuildStillReads() throws {
        let old = Data(#"{"finishedAt":0,"logged":3,"skipped":1,"stoppedOnRateLimit":false,"cancelled":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(SignalLogStatus.self, from: old).failed)
    }

    func testWritesTheHeaderAndTheRow() {
        XCTAssertEqual(store.append([row("2026-12-01", "RY.TO")]), 1)
        let file = lines(of: dir.appendingPathComponent("signals-2026-12.csv"))
        XCTAssertEqual(file.count, 2)
        XCTAssertEqual(file[0], SignalLogStore.header)
        XCTAssertEqual(file[1], "2026-12-01,RY.TO,28,0.200000,Buy,Neutral flow,20-day breakout,181.6800,2026-12-01T21:30:00Z")
        XCTAssertTrue(SignalLogStore.header.split(separator: ",").contains("rec"))
    }

    func testSkipsRowsAlreadyLogged() {
        XCTAssertEqual(store.append([row("2026-12-01", "RY.TO")]), 1)
        XCTAssertEqual(store.append([row("2026-12-01", "RY.TO", rec: "Sell"), row("2026-12-01", "TD.TO")]), 1)
        XCTAssertEqual(store.summary().rows, 2)
        XCTAssertEqual(lines(of: dir.appendingPathComponent("signals-2026-12.csv")).count, 3)
    }

    func testKeepsEachMonthInItsOwnFile() {
        store.append([row("2026-11-30", "RY.TO"), row("2026-12-01", "RY.TO")])
        XCTAssertEqual(lines(of: dir.appendingPathComponent("signals-2026-11.csv")).count, 2)
        XCTAssertEqual(lines(of: dir.appendingPathComponent("signals-2026-12.csv")).count, 2)
    }

    func testExportHasOneHeaderAndEveryMonth() throws {
        store.append([row("2026-11-30", "RY.TO"), row("2026-12-01", "RY.TO"), row("2026-12-01", "TD.TO")])
        let export = try XCTUnwrap(store.exportFile())
        let file = lines(of: export)
        XCTAssertEqual(file.count, 4)
        XCTAssertEqual(file[0], SignalLogStore.header)
        XCTAssertEqual(file.filter { $0 == SignalLogStore.header }.count, 1)
    }

    func testNothingLoggedHasNoExport() {
        XCTAssertNil(store.exportFile())
        XCTAssertEqual(store.summary(), SignalLogStore.Summary(days: 0, rows: 0, bytes: 0))
    }

    func testSummaryCountsDaysRowsAndBytes() {
        store.append([row("2026-12-01", "RY.TO"), row("2026-12-01", "TD.TO"), row("2026-12-02", "RY.TO")])
        let summary = store.summary()
        XCTAssertEqual(summary.days, 2)
        XCTAssertEqual(summary.rows, 3)
        XCTAssertGreaterThan(summary.bytes, 0)
    }

    func testRowsSurviveReopeningTheStore() {
        store.append([row("2026-12-01", "RY.TO")])
        let reopened = SignalLogStore(directory: dir)
        XCTAssertEqual(reopened.summary().rows, 1)
        XCTAssertEqual(reopened.append([row("2026-12-01", "RY.TO")]), 0)
    }

    func testStatusRoundTrips() {
        let status = SignalLogStatus(finishedAt: Date(timeIntervalSince1970: 1_796_000_000), logged: 68, skipped: 2,
                                     stoppedOnRateLimit: false, cancelled: false)
        store.save(status: status)
        XCTAssertEqual(store.status(), status)
    }
}

/// The phone's price log: a row is set once per date and symbol, and a later run replaces it when its adjustment changes.
final class SignalPriceStoreTests: XCTestCase {

    private var dir: URL!
    private var store: SignalLogStore!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        store = SignalLogStore(directory: dir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func priceLines() -> [String] {
        let text = (try? String(contentsOf: dir.appendingPathComponent("prices-2026-12.csv"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    func testPricesAreWrittenWithAHeader() {
        XCTAssertEqual(store.upsertPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 181.2, close: 181.68)]), 1)
        XCTAssertEqual(priceLines(), [SignalLogStore.priceHeader, "2026-12-01,RY.TO,181.2000,181.6800"])
    }

    func testARepeatedRowWithTheSamePriceIsNotRewritten() {
        let row = PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 1, close: 2)
        XCTAssertEqual(store.upsertPrices([row]), 1)
        XCTAssertEqual(store.upsertPrices([row]), 0)
    }

    func testANewAdjustmentReplacesTheRowAndKeepsTheRowCount() {
        XCTAssertEqual(store.upsertPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 100, close: 101)]), 1)
        XCTAssertEqual(store.upsertPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 99, close: 100)]), 1)
        XCTAssertEqual(priceLines(), [SignalLogStore.priceHeader, "2026-12-01,RY.TO,99.0000,100.0000"])
    }

    func testRowsStaySortedByDateThenSymbol() {
        store.upsertPrices([PriceRow(date: "2026-12-02", symbol: "TD.TO", open: 1, close: 1),
                            PriceRow(date: "2026-12-01", symbol: "TD.TO", open: 1, close: 1),
                            PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 1, close: 1)])
        XCTAssertEqual(priceLines().dropFirst().map { $0.split(separator: ",").prefix(2).joined(separator: ",") },
                       ["2026-12-01,RY.TO", "2026-12-01,TD.TO", "2026-12-02,TD.TO"])
    }

    func testPricesDoNotCountAsSignalRows() {
        store.upsertPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 1, close: 1)])
        XCTAssertEqual(store.summary().rows, 0)
    }
}
