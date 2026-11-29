import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Which score a widget shows: a recent full score from the app, or the technical rating marked as technical-only.
final class WidgetScoreTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func technical(_ score: Int) -> CompositeEvaluator.Result {
        CompositeEvaluator.Result(score: score, band: CompositeEvaluator.band(for: Double(score)), components: [])
    }

    private func saved(_ score: Int, ageDays: Double) -> FullScore {
        FullScore(score: score, bandRaw: CompositeEvaluator.Band.mixed.rawValue,
                  savedAt: now.addingTimeInterval(-ageDays * 24 * 60 * 60))
    }

    func testARecentFullScoreWins() {
        let r = WidgetScore.resolve(technicalOnly: technical(80), saved: saved(62, ageDays: 0.5), now: now)
        XCTAssertEqual(r?.score, 62)
        XCTAssertEqual(r?.isTechnicalOnly, false)
    }

    func testAStaleFullScoreFallsBackToTheTechnicalRating() {
        let r = WidgetScore.resolve(technicalOnly: technical(80), saved: saved(62, ageDays: 4), now: now)
        XCTAssertEqual(r?.score, 80)
        XCTAssertEqual(r?.isTechnicalOnly, true)
    }

    func testWithoutASavedScoreTheTechnicalRatingIsMarkedAsSuch() {
        let r = WidgetScore.resolve(technicalOnly: technical(55), saved: nil, now: now)
        XCTAssertEqual(r?.score, 55)
        XCTAssertEqual(r?.isTechnicalOnly, true)
    }

    func testNothingToShowGivesNoScore() {
        XCTAssertNil(WidgetScore.resolve(technicalOnly: nil, saved: nil, now: now))
    }

    func testTheFullScoreKeepsItsBand() {
        let r = WidgetScore.resolve(technicalOnly: technical(80), saved: saved(62, ageDays: 0.1), now: now)
        XCTAssertEqual(r?.band, .mixed)
    }

    func testTheStoreReadsBackWhatWasSaved() {
        let suite = "test.fullscore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = FullScoreStore(defaults: defaults)
        store.save(symbol: "ry.to", score: 70, band: .bullish, now: now)
        let read = store.latest(symbol: "RY.TO")
        XCTAssertEqual(read?.score, 70)
        XCTAssertEqual(read?.bandRaw, CompositeEvaluator.Band.bullish.rawValue)
        XCTAssertEqual(read?.savedAt, now)
    }
}
