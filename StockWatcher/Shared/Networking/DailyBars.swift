import Foundation

/// One-year daily bars for a name, kept until the last finished session changes. Daily bars change only at the close, so
/// the rating and the setups built from them don't need a fresh download on every load. Live prices are never taken from here.
public enum DailyBars {

    /// One-year daily bars of finished sessions. The copy is keyed by the last finished session, so one saved before
    /// the close is replaced once that session has finished. The newest bar is dropped while its session is trading.
    public static func oneYear(symbol: String, now: Date = Date()) async -> [Candle]? {
        let session = SessionGuard.lastFinalSession(now: now)
        let key = "bars3-\(symbol)-\(Int(session.timeIntervalSince1970))"
        if let saved = DataCache.shared.load([Candle].self, key: key), !saved.isEmpty {
            return saved
        }
        guard let result = try? await YahooService.shared.fetchCandles(symbol: symbol, range: .oneYear) else {
            return nil
        }
        let candles = SessionGuard.finished(result.candles, now: now)
        guard let last = candles.last else { return nil }
        // Yahoo can post a session's close late. Bars that stop short are used once but not kept.
        if last.date >= session { DataCache.shared.save(candles, key: key) }
        return candles
    }
}
