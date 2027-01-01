import XCTest

final class BackupTests: XCTestCase {
    private var suites: [String] = []

    /// A phone of its own: empty settings and an empty rankings folder.
    private func phone() -> (UserDefaults, RankingHistoryStore) {
        let name = "backup-tests-\(UUID().uuidString)"
        suites.append(name)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        return (UserDefaults(suiteName: name)!, RankingHistoryStore(directory: folder))
    }

    override func tearDown() {
        for name in suites {
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(name))
        }
        suites = []
    }

    private let names = [TrackedName(symbol: "A.TO", rank: 1), TrackedName(symbol: "B.TO", rank: 2)]
    private let day = Date(timeIntervalSince1970: 1_798_000_000) // December 2026

    private func set<T: Encodable>(_ value: T, _ key: String, in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(value), forKey: key)
    }

    private func filledPhone() throws -> (UserDefaults, RankingHistoryStore) {
        let (defaults, rankings) = phone()
        try set([WatchItem(symbol: "XEQT.TO", name: "Core ETF")], WatchlistStore.key, in: defaults)
        try set([Holding(symbol: "RY.TO", shares: 3.3333333333333335, costBasis: 101.1, account: .tfsa)], HoldingsStore.key, in: defaults)
        try set([TradeRecord(symbol: "RY.TO", date: day, isBuy: true, shares: 3, price: 101.1, currency: "CAD", fxToCAD: 1,
                             feesCAD: 0, account: .tfsa, setup: "Value")], TradeLogStore.key, in: defaults)
        try set(["RY.TO": TradePlan(target: 150, stop: 90)], TradePlanStore.key, in: defaults)
        try set([PriceAlert(symbol: "RY.TO", name: "Royal", kind: .priceAbove, threshold: 150)], AlertStore.key, in: defaults)
        try set([ScoreSample(date: day, score: 61)], ScoreHistoryStore.keyPrefix + "RY.TO", in: defaults)
        let settings = SettingsStore(defaults: defaults)
        settings.accountSize = 12_345
        settings.taxAccount = .rrsp
        settings.tickerLinks = ["SHOP": "SHOP.TO"]
        settings.foreignMarks = ["AAPL.TO": true]
        settings.weights = .init(technical: 0.1, fundamental: 0.2, analyst: 0.3, target: 0.4)
        settings.alertsEnabled = true
        rankings.recordIfNeeded(source: "magic", names: names, takenAt: day)
        rankings.recordIfNeeded(source: "factor", names: names, takenAt: day)
        rankings.recordIfNeeded(source: "overall", names: names, takenAt: day)
        return (defaults, rankings)
    }

    func testEverythingComesBackOnAnotherPhone() throws {
        let (old, oldRankings) = try filledPhone()
        let (new, newRankings) = phone()
        let saved = try AppBackup.make(defaults: old, rankings: oldRankings, now: day)
        XCTAssertEqual(saved.contents, "1 holding, 1 trade, 1 alert, 3 saved rankings")
        XCTAssertEqual(saved.scores.count, 1)

        try AppBackup.read(saved.encoded()).restore(defaults: new, rankings: newRankings)

        XCTAssertEqual(try AppBackup.make(defaults: new, rankings: newRankings, now: day), saved)
        XCTAssertEqual(SettingsStore(defaults: new).foreignMarks, ["AAPL.TO": true])
    }

    /// Restoring replaces what was entered, including with nothing, and unchanged weights stay unset.
    func testAnEmptyBackupClearsWhatWasEntered() throws {
        let (empty, emptyRankings) = phone()
        let (used, usedRankings) = try filledPhone()
        let backup = try AppBackup.make(defaults: empty, rankings: emptyRankings, now: day)
        XCTAssertNil(backup.settings.weights)

        try backup.restore(defaults: used, rankings: usedRankings)

        XCTAssertEqual(HoldingsStore(defaults: used).all(), [])
        XCTAssertNil(used.data(forKey: WatchlistStore.key))
        XCTAssertEqual(SettingsStore(defaults: used).weights, .default)
        XCTAssertEqual(usedRankings.snapshots(source: "magic").count, 1, "Rankings can't be rebuilt, so they're never removed")
    }

    /// The first run of a month is the cohort, whichever phone it's on.
    func testTheEarlierRankingOfAMonthStays() throws {
        let later = day.addingTimeInterval(3 * 86_400)
        for (phoneDay, fileDay) in [(day, later), (later, day)] {
            let (defaults, rankings) = phone()
            let (other, otherRankings) = phone()
            rankings.recordIfNeeded(source: "magic", names: names, takenAt: phoneDay)
            otherRankings.recordIfNeeded(source: "magic", names: names, takenAt: fileDay)
            try AppBackup.make(defaults: other, rankings: otherRankings).restore(defaults: defaults, rankings: rankings)
            XCTAssertEqual(rankings.snapshots(source: "magic").map(\.takenAt), [day])
        }
    }

    func testUnreadableTradesStopTheBackup() throws {
        let (defaults, rankings) = try filledPhone()
        defaults.set(Data("oops".utf8), forKey: TradeLogStore.key)
        XCTAssertThrowsError(try AppBackup.make(defaults: defaults, rankings: rankings)) {
            XCTAssertEqual($0 as? AppBackup.Problem, .unreadableData("trade log"))
        }
    }

    func testBadFilesAreRefused() throws {
        let (defaults, rankings) = try filledPhone()
        var backup = try AppBackup.make(defaults: defaults, rankings: rankings, now: day)
        let good = try backup.encoded()
        backup.version = 1
        XCTAssertNoThrow(try AppBackup.read(backup.encoded()), "Backups made before version 2 still load")

        XCTAssertThrowsError(try AppBackup.read(Data("{}".utf8))) { XCTAssertEqual($0 as? AppBackup.Problem, .notABackup) }
        XCTAssertThrowsError(try AppBackup.read(good.dropLast(20))) { XCTAssertEqual($0 as? AppBackup.Problem, .notABackup) }
        XCTAssertThrowsError(try AppBackup.read(Data("{\"version\": 3}".utf8))) {
            XCTAssertEqual($0 as? AppBackup.Problem, .newerVersion)
        }
        for (source, month) in [("../magic", "2026-12"), ("magic", "../../x"), ("magic", "2026-12\n")] {
            backup.rankings = [RankingSnapshot(source: source, month: month, takenAt: day, methodologyVersion: 1, names: names)]
            XCTAssertThrowsError(try AppBackup.read(backup.encoded()), "\(source) \(month)")
        }
    }
}
