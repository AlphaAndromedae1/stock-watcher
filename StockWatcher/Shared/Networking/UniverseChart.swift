import Foundation

/// One-year daily candles and the quote for a TSX name, shared by the Magic Formula and factor rankings.
/// Cached for `ttl`, so running both rankings back to back costs one request per name instead of two.
/// The live quote and the chart screens don't use this cache, so they always stay current.
public enum UniverseChart {
    /// How long a cached chart is reused. "Run again" bypasses the cache.
    public static let ttl: TimeInterval = 60 * 60

    public struct Snapshot: Codable, Equatable, Sendable {
        public let candles: [Candle]
        public let quote: Quote

        public init(candles: [Candle], quote: Quote) {
            self.candles = candles
            self.quote = quote
        }
    }

    static func cacheKey(_ symbol: String) -> String {
        "chart.1y.v1.\(symbol)"
    }

    /// The cached snapshot when it's fresh and `refresh` is false. Otherwise one chart request fills the
    /// cache. Failed requests aren't cached, so a transient error doesn't stick. A forced refresh that fails falls
    /// back to the last snapshot, so a throttled name stays in the totals.
    public static func load(symbol: String, refresh: Bool) async -> Snapshot? {
        let cache = DataCache.shared
        let key = cacheKey(symbol)
        if !refresh, let age = cache.age(key: key), age < ttl,
           let hit = cache.load(Snapshot.self, key: key) {
            return hit
        }
        guard let chart = try? await YahooService.shared.fetchCandles(symbol: symbol, range: .oneYear) else {
            return refresh ? cache.load(Snapshot.self, key: key) : nil
        }
        let snapshot = Snapshot(candles: chart.candles,
                                quote: YahooService.quote(from: chart.meta, fallbackSymbol: symbol, candles: chart.candles))
        cache.save(snapshot, key: key)
        return snapshot
    }
}
