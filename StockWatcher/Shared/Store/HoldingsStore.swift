import Foundation

/// A position the user owns: share count and average per-share cost, held in one account. The same stock can be
/// held in more than one account, so a holding is identified by its symbol and its account together.
public struct Holding: Codable, Equatable, Sendable, Identifiable {
    public var symbol: String
    public var shares: Double
    public var costBasis: Double     // average cost per share
    /// The account the position is held in (a `TaxAccount` raw value). Nil until the user sets it.
    /// Optional, so holdings saved before accounts existed still decode.
    public var accountRaw: String?

    /// The symbol and the account together, so the same stock in two accounts is two rows.
    public var id: String { "\(symbol)|\(accountRaw ?? "unset")" }

    public init(symbol: String, shares: Double, costBasis: Double, account: TaxAccount? = nil) {
        self.symbol = symbol.uppercased()
        self.shares = shares
        self.costBasis = costBasis
        self.accountRaw = account?.rawValue
    }

    public var account: TaxAccount? { accountRaw.flatMap { TaxAccount(rawValue: $0) } }

    public var cost: Double { shares * costBasis }
    public func marketValue(at price: Double) -> Double { shares * price }
    public func gain(at price: Double) -> Double { marketValue(at: price) - cost }
    public func gainPercent(at price: Double) -> Double {
        costBasis > 0 ? (price - costBasis) / costBasis * 100 : 0
    }
}

/// Persists holdings in the App Group (shared with the widget). Rows are keyed by symbol and account.
public final class HoldingsStore: @unchecked Sendable {
    public static let shared = HoldingsStore()
    private static let key = "holdings.v1"

    private let defaults: UserDefaults

    /// - Parameter defaults: where holdings are kept. The default is the App Group, so the widget can read them.
    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    public func all() -> [Holding] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        guard let items = try? JSONDecoder().decode([Holding].self, from: data) else {
            defaults.keepUnreadable(data, forKey: Self.key)
            return []
        }
        return items
    }

    /// Every account's row for one symbol.
    public func holdings(symbol: String) -> [Holding] {
        all().filter { $0.symbol == symbol.uppercased() }
    }

    /// Saves a row, replacing the one with the same symbol and account. A row with no shares is removed.
    public func save(_ holding: Holding) {
        var items = all().filter { !($0.symbol == holding.symbol && $0.accountRaw == holding.accountRaw) }
        if holding.shares > 0 { items.append(holding) }
        persist(items)
    }

    /// Removes the row for one symbol in one account. Nil means no account was set.
    public func remove(symbol: String, account: TaxAccount?) {
        let raw = account?.rawValue
        persist(all().filter { !($0.symbol == symbol.uppercased() && $0.accountRaw == raw) })
    }

    /// Removes every row for a symbol.
    public func removeAll(symbol: String) {
        persist(all().filter { $0.symbol != symbol.uppercased() })
    }

    /// One row per symbol, adding the accounts together. Shares add up, and the average cost is weighted by shares.
    /// Screens that show a single position per stock use this.
    public static func combined(_ holdings: [Holding]) -> [String: Holding] {
        var shares: [String: Double] = [:]
        var cost: [String: Double] = [:]
        for holding in holdings {
            shares[holding.symbol, default: 0] += holding.shares
            cost[holding.symbol, default: 0] += holding.cost
        }
        var out: [String: Holding] = [:]
        for (symbol, total) in shares where total > 0 {
            out[symbol] = Holding(symbol: symbol, shares: total, costBasis: (cost[symbol] ?? 0) / total)
        }
        return out
    }

    private func persist(_ items: [Holding]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
