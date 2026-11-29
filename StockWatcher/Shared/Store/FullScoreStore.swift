import Foundation

/// The Stock Watcher Score as the app last computed it with fundamentals included. It's kept in the App Group so the
/// widgets can show the same number. A score without fundamentals is never saved here.
public struct FullScore: Codable, Equatable, Sendable {
    public let score: Int
    public let bandRaw: Int
    public let savedAt: Date
}

public final class FullScoreStore: @unchecked Sendable {
    public static let shared = FullScoreStore()

    /// A saved score older than this isn't used by the widgets, so an old full score never looks current.
    public static let maxAge: TimeInterval = 3 * 24 * 60 * 60

    private let defaults: UserDefaults

    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    private func key(_ symbol: String) -> String { "fullScore.\(symbol.uppercased())" }

    public func save(symbol: String, score: Int, band: CompositeEvaluator.Band, now: Date = Date()) {
        let value = FullScore(score: score, bandRaw: band.rawValue, savedAt: now)
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key(symbol))
        }
    }

    public func remove(symbol: String) {
        defaults.removeObject(forKey: key(symbol))
    }

    public func latest(symbol: String) -> FullScore? {
        guard let data = defaults.data(forKey: key(symbol)) else { return nil }
        return try? JSONDecoder().decode(FullScore.self, from: data)
    }
}
