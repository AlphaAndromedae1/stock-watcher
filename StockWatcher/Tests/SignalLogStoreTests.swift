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

/// The phone's price log: rows are added once per date and symbol, and kept in monthly files.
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

    func testPricesAreWrittenWithAHeaderAndNotDuplicated() {
        let price = PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 181.2, close: 181.68)
        XCTAssertEqual(store.appendPrices([price]), 1)
        XCTAssertEqual(store.appendPrices([price, PriceRow(date: "2026-12-01", symbol: "TD.TO", open: 1, close: 2)]), 1)
        let text = (try? String(contentsOf: dir.appendingPathComponent("prices-2026-12.csv"), encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, [SignalLogStore.priceHeader,
                               "2026-12-01,RY.TO,181.2000,181.6800",
                               "2026-12-01,TD.TO,1.0000,2.0000"])
    }

    func testPricesDoNotCountAsSignalRows() {
        store.appendPrices([PriceRow(date: "2026-12-01", symbol: "RY.TO", open: 1, close: 1)])
        XCTAssertEqual(store.summary().rows, 0)
    }
}
