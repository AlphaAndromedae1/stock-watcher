import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Forward tracking: month arithmetic, return windows, cohort scoring with hand-worked numbers, the price parser,
/// and the snapshot store, including the one-cohort-per-month rule and survival through the cache purge.
final class TrackingTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: Months

    func testMonthArithmeticCarriesAcrossYears() {
        let december = RankingTracking.monthIndex("2026-12") ?? -1
        XCTAssertEqual(RankingTracking.month(fromIndex: december + 1), "2027-01")
        XCTAssertEqual(RankingTracking.month(fromIndex: december - 11), "2026-01")
    }

    /// Months follow Toronto. Midnight UTC on 1 February is still 31 January in Toronto.
    func testMonthOfDateUsesTorontoCalendar() {
        XCTAssertEqual(RankingTracking.month(of: date(2026, 2, 1)), "2026-01")
        XCTAssertEqual(RankingTracking.month(of: date(2026, 2, 2)), "2026-02")
        XCTAssertEqual(RankingTracking.month(of: date(2026, 2, 28)), "2026-02")
    }

    /// On 29 November 2026 the November bar is still open, so the newest final month-end is October.
    func testLastCompleteMonthExcludesTheOpenMonth() {
        XCTAssertEqual(RankingTracking.lastCompleteMonth(now: date(2026, 11, 29)), "2026-10")
        XCTAssertEqual(RankingTracking.lastCompleteMonth(now: date(2027, 1, 3)), "2026-12")
    }

    // MARK: Returns

    /// Start 2026-01 at 100, end 2026-04 at 110 over three months is +10%.
    func testTotalReturnOverAHorizon() {
        let prices = ["2026-01": 100.0, "2026-04": 110.0]
        XCTAssertEqual(RankingTracking.totalReturn(prices: prices, from: "2026-01", horizon: 3,
                                                   lastComplete: "2026-10") ?? .nan, 0.10, accuracy: 1e-9)
    }

    func testReturnNeedsAFinishedEndMonth() {
        let prices = ["2026-01": 100.0, "2026-04": 110.0]
        XCTAssertNil(RankingTracking.totalReturn(prices: prices, from: "2026-01", horizon: 3,
                                                 lastComplete: "2026-03"))
        XCTAssertNotNil(RankingTracking.totalReturn(prices: prices, from: "2026-01", horizon: 3,
                                                    lastComplete: "2026-04"))
    }

    func testReturnNeedsBothPrices() {
        XCTAssertNil(RankingTracking.totalReturn(prices: ["2026-04": 110.0], from: "2026-01", horizon: 3,
                                                 lastComplete: "2026-10"))
        XCTAssertNil(RankingTracking.totalReturn(prices: ["2026-01": 100.0], from: "2026-01", horizon: 3,
                                                 lastComplete: "2026-10"))
    }

    // MARK: Cohort scoring

    /// Six names with returns +10, +6, +2, 0, −2, −6 (in %). Strongest third is ranks 1–2: average +8%.
    /// Weakest third is ranks 5–6: average −4%. Every name averages (10+6+2+0−2−6)/6 = 1.667%.
    /// So top minus bottom is 12 points and top minus average is 6.333 points.
    func testCohortScoresWithHandWorkedNumbers() {
        let names = [
            TrackedName(symbol: "D", rank: 4), TrackedName(symbol: "A", rank: 1),
            TrackedName(symbol: "F", rank: 6), TrackedName(symbol: "B", rank: 2),
            TrackedName(symbol: "E", rank: 5), TrackedName(symbol: "C", rank: 3)
        ]
        let returns = ["A": 0.10, "B": 0.06, "C": 0.02, "D": 0.00, "E": -0.02, "F": -0.06]

        let result = CohortMath.evaluate(names: names, returns: returns, benchmark: 0.01, horizonMonths: 12)

        XCTAssertEqual(result?.topThirdReturn ?? .nan, 0.08, accuracy: 1e-9)
        XCTAssertEqual(result?.bottomThirdReturn ?? .nan, -0.04, accuracy: 1e-9)
        XCTAssertEqual(result?.universeAverageReturn ?? .nan, 0.10 / 6, accuracy: 1e-9)
        XCTAssertEqual(result?.topMinusBottom ?? .nan, 0.12, accuracy: 1e-9)
        XCTAssertEqual(result?.topMinusUniverse ?? .nan, 0.08 - 0.10 / 6, accuracy: 1e-9)
        XCTAssertEqual(result?.namesMeasured, 6)
        XCTAssertEqual(result?.namesDropped, 0)
        XCTAssertEqual(result?.benchmarkReturn, 0.01)
        XCTAssertEqual(result?.topMinusBenchmark ?? 0, (result?.topThirdReturn ?? 0) - 0.01, accuracy: 1e-12)
    }

    /// Name F has no end price, so it's dropped. Five names remain, so each third is one name: top +10%, bottom −2%.
    /// The average of the five is (10+6+2+0−2)/5 = 3.2%. One name is counted as dropped.
    func testDroppedNamesLeaveTheRestOfTheCohortScored() {
        let names = (1...6).map { TrackedName(symbol: "N\($0)", rank: $0) }
        let returns = ["N1": 0.10, "N2": 0.06, "N3": 0.02, "N4": 0.00, "N5": -0.02]

        let result = CohortMath.evaluate(names: names, returns: returns, benchmark: nil, horizonMonths: 3)

        XCTAssertEqual(result?.topThirdReturn ?? .nan, 0.10, accuracy: 1e-9)
        XCTAssertEqual(result?.bottomThirdReturn ?? .nan, -0.02, accuracy: 1e-9)
        XCTAssertEqual(result?.universeAverageReturn ?? .nan, 0.032, accuracy: 1e-9)
        XCTAssertEqual(result?.namesDropped, 1)
        XCTAssertNil(result?.benchmarkReturn)
        XCTAssertNil(result?.topMinusBenchmark)
    }

    func testFewerThanThreeMeasuredNamesGivesNoResult() {
        let names = [TrackedName(symbol: "A", rank: 1), TrackedName(symbol: "B", rank: 2),
                     TrackedName(symbol: "C", rank: 3)]
        XCTAssertNil(CohortMath.evaluate(names: names, returns: ["A": 0.1, "B": 0.2], benchmark: nil,
                                         horizonMonths: 3))
    }

    // MARK: Price parser

    /// Adjusted closes are used when present, and the Jan and Mar bars are read. The Feb bar has no adjusted close.
    /// Bars are stamped at midnight Toronto (05:00Z in winter). At 00:00Z they would land in the previous month.
    func testParserUsesAdjustedClosesAndSkipsEmptyBars() {
        let json = """
        {"chart":{"result":[{"timestamp":[1767243600,1769922000,1772341200],
        "indicators":{"quote":[{"close":[100.0,101.0,103.0]}],
        "adjclose":[{"adjclose":[99.0,null,102.0]}]}}],"error":null}}
        """
        let prices = MonthlyPrices.parse(Data(json.utf8))
        XCTAssertEqual(prices?["2026-01"] ?? .nan, 99.0, accuracy: 1e-9)
        XCTAssertEqual(prices?["2026-03"] ?? .nan, 102.0, accuracy: 1e-9)
        XCTAssertNil(prices?["2026-02"])
    }

    func testParserFallsBackToRawClosesWithoutAdjustedOnes() {
        let json = """
        {"chart":{"result":[{"timestamp":[1767243600],
        "indicators":{"quote":[{"close":[100.0]}]}}],"error":null}}
        """
        XCTAssertEqual(MonthlyPrices.parse(Data(json.utf8))?["2026-01"] ?? .nan, 100.0, accuracy: 1e-9)
    }

    // MARK: Store

    private func temporaryStore() -> RankingHistoryStore {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracking-tests-\(UUID().uuidString)", isDirectory: true)
        return RankingHistoryStore(directory: folder)
    }

    private let names = [TrackedName(symbol: "A.TO", rank: 1), TrackedName(symbol: "B.TO", rank: 2),
                         TrackedName(symbol: "C.TO", rank: 3)]

    /// One cohort per source per calendar month. Running again in the same month adds nothing.
    func testOneCohortPerSourcePerMonth() {
        let store = temporaryStore()
        let first = store.recordIfNeeded(source: "magic", names: names, takenAt: date(2026, 6, 3))
        let again = store.recordIfNeeded(source: "magic", names: names, takenAt: date(2026, 6, 28))
        XCTAssertNotNil(first)
        XCTAssertNil(again)
        XCTAssertEqual(store.snapshots(source: "magic").count, 1)

        XCTAssertNotNil(store.recordIfNeeded(source: "magic", names: names, takenAt: date(2026, 7, 2)))
        XCTAssertEqual(store.snapshots(source: "magic").map { $0.month }, ["2026-06", "2026-07"])
    }

    /// The monthly run starts only what this month still lacks.
    func testMissingSourcesStartOverEachMonth() {
        let store = temporaryStore()
        XCTAssertEqual(store.missingSources(now: date(2026, 6, 3)), ["magic", "factor", "overall"])
        store.recordIfNeeded(source: "magic", names: names, takenAt: date(2026, 6, 3))
        XCTAssertEqual(store.missingSources(now: date(2026, 6, 28)), ["factor", "overall"])
        XCTAssertEqual(store.missingSources(now: date(2026, 7, 2)), ["magic", "factor", "overall"])
    }

    /// A saved cohort can't be replaced, so a run with a quarter of it missing doesn't count.
    func testAThinRunIsNotComplete() {
        let three = [true, true, true, false], two = [true, true, false, false]
        XCTAssertTrue(RankingTracking.isComplete(loaded: three, usdToCad: 1.4))
        XCTAssertFalse(RankingTracking.isComplete(loaded: two, usdToCad: 1.4))
        XCTAssertFalse(RankingTracking.isComplete(loaded: three, usdToCad: nil), "US-dollar companies drop out")
        XCTAssertFalse(RankingTracking.isComplete(loaded: [], usdToCad: 1.4))
    }

    func testSourcesAreKeptApart() {
        let store = temporaryStore()
        store.recordIfNeeded(source: "magic", names: names, takenAt: date(2026, 6, 3))
        store.recordIfNeeded(source: "factor", names: names, takenAt: date(2026, 6, 3))
        XCTAssertEqual(store.snapshots(source: "magic").count, 1)
        XCTAssertEqual(store.snapshots(source: "factor").count, 1)
        XCTAssertEqual(store.snapshots(source: "magic").first?.source, "magic")
    }

    func testSnapshotRoundTripsWithItsMethodologyVersion() {
        let store = temporaryStore()
        let saved = store.recordIfNeeded(source: "factor", names: names, takenAt: date(2026, 6, 3))
        let loaded = store.snapshots(source: "factor").first
        XCTAssertEqual(loaded, saved)
        XCTAssertEqual(loaded?.methodologyVersion, RankingTracking.methodologyVersion)
        XCTAssertEqual(loaded?.names, names)
    }

    func testEmptyRankingIsNotRecorded() {
        XCTAssertNil(temporaryStore().recordIfNeeded(source: "magic", names: [], takenAt: date(2026, 6, 3)))
    }

    /// The cohorts live outside the cache folder, so the weekly cache purge can't delete them.
    func testSnapshotsSurviveTheCachePurge() {
        let store = RankingHistoryStore()
        let saved = store.recordIfNeeded(source: "purgecheck", names: names, takenAt: date(2026, 6, 3))
        defer { if let saved { store.remove(saved) } }

        _ = DataCache.shared.purge(olderThan: 0)

        XCTAssertEqual(store.snapshots(source: "purgecheck").count, saved == nil ? 0 : 1)
    }
}
