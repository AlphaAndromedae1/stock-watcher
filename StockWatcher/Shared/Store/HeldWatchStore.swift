import Foundation

/// Keeps the last-seen state for each held name, and when the holdings were last checked. Kept in the App Group,
/// next to holdings, rather than in the cache, so the weekly purge doesn't reset it.
public final class HeldWatchStore: @unchecked Sendable {
    public static let shared = HeldWatchStore()
    private static let statesKey = "heldwatch.states.v1"
    private static let lastRunKey = "heldwatch.lastRun.v1"

    private let defaults: UserDefaults

    public init() {
        defaults = UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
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
