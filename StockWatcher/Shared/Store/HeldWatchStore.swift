import Foundation

/// Keeps the last-seen state for each held name, and when the holdings were last checked. Kept in the App Group,
/// next to holdings, rather than in the cache, so the weekly purge doesn't reset it.
public final class HeldWatchStore: @unchecked Sendable {
    public static let shared = HeldWatchStore()
    private static let statesKey = "heldwatch.states.v1"
    private static let lastRunKey = "heldwatch.lastRun.v1"

    private static let rankingKey = "heldwatch.ranking.v1"

    private let defaults: UserDefaults

    /// - Parameter defaults: where the state is kept. The default is the App Group, where the purge can't reach it.
    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    /// The Magic Formula ranking from the last run, saved when it ran. Nil before the first run.
    public func lastRanking() -> SavedRanking? {
        guard let data = defaults.data(forKey: Self.rankingKey) else { return nil }
        return try? JSONDecoder().decode(SavedRanking.self, from: data)
    }

    /// Saves a ranking. A change of methodology makes the earlier top-third readings incomparable, so they're cleared.
    /// Then the next run sets a fresh baseline instead of alerting on a rule change.
    public func saveRanking(_ ranking: SavedRanking) {
        if let previous = lastRanking(), previous.methodologyVersion != ranking.methodologyVersion {
            save(all().mapValues { state in
                var cleared = state
                cleared.inTopThird = nil
                return cleared
            })
        }
        if let data = try? JSONEncoder().encode(ranking) {
            defaults.set(data, forKey: Self.rankingKey)
        }
    }

    public func all() -> [String: HeldState] {
        guard let data = defaults.data(forKey: Self.statesKey),
              let states = try? JSONDecoder().decode([String: HeldState].self, from: data) else { return [:] }
        return states
    }

    public func save(_ states: [String: HeldState]) {
        if let data = try? JSONEncoder().encode(states) {
            defaults.set(data, forKey: Self.statesKey)
        }
    }

    public var lastRun: Date? {
        get { defaults.object(forKey: Self.lastRunKey) as? Date }
        set { defaults.set(newValue, forKey: Self.lastRunKey) }
    }
}
