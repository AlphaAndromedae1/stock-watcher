import Foundation

/// Saves the trade log in the App Group, alongside holdings. Trades are entered by hand, and nothing is
/// imported or sent anywhere. Like the holdings, they're lost if the app is deleted, except in a backup file.
public final class TradeLogStore: @unchecked Sendable {
    public static let shared = TradeLogStore()
    static let key = "trades.v1"

    private let defaults: UserDefaults

    public init() {
        defaults = UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    /// Every trade, oldest first.
    public func all() -> [TradeRecord] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        guard let items = try? JSONDecoder().decode([TradeRecord].self, from: data) else {
            defaults.keepUnreadable(data, forKey: Self.key)
            return []
        }
        return items.sorted { $0.date < $1.date }
    }

    public func add(_ trade: TradeRecord) {
        persist(all() + [trade])
    }

    public func remove(id: UUID) {
        persist(all().filter { $0.id != id })
    }

    private func persist(_ items: [TradeRecord]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
