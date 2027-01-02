import XCTest
// Shared sources are compiled directly into this test target.

final class VIXAlertTests: XCTestCase {
    private let suite = "VIXAlertTests"
    private var store = SettingsStore()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func hours(_ n: Double) -> Date { start.addingTimeInterval(n * 3600) }

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        store = SettingsStore(defaults: UserDefaults(suiteName: suite))
        store.vixAlertEnabled = true
        store.vixAlertLevel = 25
    }

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testItIsSentOnceAndAgainOnlyAfterFallingBack() {
        XCTAssertFalse(store.takeVIXAlert(price: 24.9, now: start))
        XCTAssertTrue(store.takeVIXAlert(price: 25, now: hours(1)))
        XCTAssertFalse(store.takeVIXAlert(price: 30, now: hours(2)))
        XCTAssertFalse(store.takeVIXAlert(price: 30, now: hours(72)), "It stayed over the level, so there's nothing new")
        XCTAssertFalse(store.takeVIXAlert(price: 20, now: hours(73)))
        XCTAssertTrue(store.takeVIXAlert(price: 26, now: hours(74)))
    }

    /// Moving back and forth over the level in one day sends one alert, not several.
    func testItWaitsADayBetweenAlerts() {
        XCTAssertTrue(store.takeVIXAlert(price: 26, now: start))
        XCTAssertFalse(store.takeVIXAlert(price: 24, now: hours(1)))
        XCTAssertFalse(store.takeVIXAlert(price: 26, now: hours(2)))
        XCTAssertTrue(store.takeVIXAlert(price: 26, now: hours(25)))
    }

    func testANewLevelOrSwitchingOnStartsFresh() {
        XCTAssertTrue(store.takeVIXAlert(price: 40, now: start))
        store.vixAlertLevel = 35
        XCTAssertTrue(store.takeVIXAlert(price: 40, now: hours(1)))
        store.vixAlertEnabled = false
        XCTAssertFalse(store.takeVIXAlert(price: 40, now: hours(2)))
        store.vixAlertEnabled = true
        XCTAssertTrue(store.takeVIXAlert(price: 40, now: hours(3)))
    }

    func testTheLevelStartsAtFearfulAndStaysInRange() {
        UserDefaults().removePersistentDomain(forName: suite)
        XCTAssertEqual(store.vixAlertLevel, 28)
        XCTAssertEqual(MarketMood.band(for: 28), .fearful)
        store.vixAlertLevel = 500
        XCTAssertEqual(store.vixAlertLevel, 80)
    }

    /// The level is in the backup, and a file from before it existed still loads, with the usual level.
    func testTheLevelIsBackedUp() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let data = try AppBackup.make(defaults: defaults).encoded()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        store.vixAlertLevel = 40
        try AppBackup.read(data).restore(defaults: defaults)
        XCTAssertEqual(store.vixAlertLevel, 25)

        var settings = try XCTUnwrap(json["settings"] as? [String: Any])
        settings["vixAlertLevel"] = nil
        json["settings"] = settings
        try AppBackup.read(JSONSerialization.data(withJSONObject: json)).restore(defaults: defaults)
        XCTAssertEqual(store.vixAlertLevel, 28)
    }
}
