import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// The held-name top-third check compares with the saved ranking, not the cache. A name missing from that ranking is
/// unknown, not a drop, and the saved ranking survives the cache purge.
final class HeldRankingTests: XCTestCase {

    private func store() -> HeldWatchStore {
        let suite = UserDefaults(suiteName: "held-ranking-tests-\(UUID().uuidString)") ?? .standard
        return HeldWatchStore(defaults: suite)
    }

    private func ranking(version: Int = RankingTracking.methodologyVersion, top: [String] = ["A.TO"]) -> SavedRanking {
        SavedRanking(date: Date(timeIntervalSince1970: 1_780_272_000), methodologyVersion: version,
                     rankedSymbols: ["A.TO", "B.TO", "C.TO"], topThirdSymbols: top)
    }

    /// X was excluded from the run, for example for missing statements. That's unknown, so holding it isn't a drop.
    func testExcludedNameIsUnknownAndDoesNotAlert() {
        let saved = ranking()
        XCTAssertNil(HeldWatch.inTopThird(symbol: "X.TO", in: saved))

        let previous = HeldState(altmanZone: nil, inTopThird: true, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "X.TO", previous: previous, altmanZone: nil,
                                        inTopThird: HeldWatch.inTopThird(symbol: "X.TO", in: saved),
                                        nextEarnings: nil, now: Date())
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.state.inTopThird, true)
    }

    /// B was ranked but not in the top third, so it reads as false. Coming from true, that's a real drop and fires.
    func testRankedNameOutsideTheTopThirdReadsFalse() {
        let saved = ranking()
        XCTAssertEqual(HeldWatch.inTopThird(symbol: "B.TO", in: saved), false)
        XCTAssertEqual(HeldWatch.inTopThird(symbol: "A.TO", in: saved), true)

        let previous = HeldState(altmanZone: nil, inTopThird: true, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: previous, altmanZone: nil, inTopThird: false,
                                        nextEarnings: nil, now: Date(), rankingDate: saved.date)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts.first?.text.contains("top third") ?? false)
        XCTAssertTrue(result.alerts.first?.text.contains("ranking of") ?? false)
    }

    /// No saved ranking yet, so nothing can be read.
    func testNoSavedRankingGivesNoReading() {
        XCTAssertNil(HeldWatch.inTopThird(symbol: "A.TO", in: nil))
    }

    /// The saved ranking lives in App Group defaults, not the cache, so the weekly purge can't remove it.
    func testSavedRankingSurvivesTheCachePurge() {
        let store = store()
        store.saveRanking(ranking())

        _ = DataCache.shared.purge(olderThan: 0)

        XCTAssertEqual(store.lastRanking(), ranking())
    }

    /// Top-third readings made under an earlier methodology aren't comparable with a new ranking, so they're cleared.
    /// The next run then sets a fresh baseline instead of alerting on the rule change.
    func testChangingMethodologyClearsTheTopThirdReadings() {
        let store = store()
        store.saveRanking(ranking(version: 1))
        store.save(["A.TO": HeldState(altmanZone: "grey", inTopThird: true, announcedEarningsDay: nil)])

        store.saveRanking(ranking(version: 2))

        XCTAssertNil(store.all()["A.TO"]?.inTopThird)
        XCTAssertEqual(store.all()["A.TO"]?.altmanZone, "grey")
    }
}
