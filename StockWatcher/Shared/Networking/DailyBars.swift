import Foundation

/// One-year daily bars for a name, kept for the calendar day. Daily bars change only at the close, so the rating and
/// the setups built from them don't need a fresh download on every load. Live prices are never taken from here.
public enum DailyBars {

    /// Today's one-year daily bars: the saved copy when there is one, otherwise a fresh download, saved for the day.
    public static func oneYear(symbol: String) async -> [Candle]? {
        let key = "bars-\(symbol)-\(DataCache.dayStamp())"
        if let saved = DataCache.shared.load([Candle].self, key: key), !saved.isEmpty {
            return saved
        }
        guard let result = try? await YahooService.shared.fetchCandles(symbol: symbol, range: .oneYear),
              !result.candles.isEmpty else { return nil }
        DataCache.shared.save(result.candles, key: key)
        return result.candles
    }
}
