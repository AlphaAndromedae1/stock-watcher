import Foundation

/// One-year daily bars for a name, kept for the calendar day. Daily bars change only at the close, so the rating and
/// the setups built from them don't need a fresh download on every load. Live prices are never taken from here.
public enum DailyBars {

    /// Today's one-year daily bars: the saved copy when there is one, otherwise a fresh download, saved for the day.
    /// The newest bar is dropped while its session is still trading, so a saved copy never holds a partial day.
    public static func oneYear(symbol: String) async -> [Candle]? {
        let key = "bars2-\(symbol)-\(DataCache.dayStamp())"
        if let saved = DataCache.shared.load([Candle].self, key: key), !saved.isEmpty {
            return saved
        }
        guard let result = try? await YahooService.shared.fetchCandles(symbol: symbol, range: .oneYear) else {
            return nil
        }
        var candles = result.candles
        if let last = candles.last, !SessionGuard.isFinal(barDate: last.date, now: Date()) {
            candles.removeLast()
        }
        guard !candles.isEmpty else { return nil }
        DataCache.shared.save(candles, key: key)
        return candles
    }
}
