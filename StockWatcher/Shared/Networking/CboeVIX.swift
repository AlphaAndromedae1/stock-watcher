import Foundation

/// The VIX, the S&P 500 volatility index, from CBOE's published daily history. CBOE publishes end-of-day values, so the
/// level is the latest close. That's one trading day behind a live quote, and the app's market data is already delayed.
public enum CboeVIX {

    public struct Level: Equatable, Sendable, Codable {
        /// The trading day of the close, as CBOE publishes it (MM/dd/yyyy).
        public let date: String
        /// The latest close.
        public let price: Double
        /// Change from the close before it, in percent, the same units as Quote.changePercent.
        public let changePercent: Double
    }

    private static let historyURL = URL(string: "https://cdn.cboe.com/api/global/us_indices/daily_prices/VIX_History.csv")

    /// The latest close and its change. CBOE publishes once a day, so today's copy is kept, and the file is downloaded
    /// only on the first request of the day. Nil when the file can't be fetched or parsed.
    public static func latest() async -> Level? {
        await DataCache.shared.dailyValue(Level.self, key: "cboe-vix") { await download() }
    }

    private static func download() async -> Level? {
        guard let url = historyURL else { return nil }
        do {
            let (data, response) = try await SampleDataProtocol.urlSession.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                DebugLog.shared.record(.warning, category: "vix", "CBOE returned an unexpected status for the VIX history")
                return nil
            }
            guard let text = String(data: data, encoding: .utf8), let level = parse(text) else {
                DebugLog.shared.record(.error, category: "vix", "The VIX history could not be read")
                return nil
            }
            return level
        } catch {
            DebugLog.shared.record(.error, category: "vix", "VIX history request failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// The last two closes in the history, from a file whose rows are DATE,OPEN,HIGH,LOW,CLOSE in date order.
    /// Rows that don't parse, such as the header, are skipped.
    static func parse(_ csv: String) -> Level? {
        var closes: [(date: String, close: Double)] = []
        for line in csv.split(whereSeparator: { $0.isNewline }) {
            let fields = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 5, let close = Double(fields[4]), close > 0 else { continue }
            closes.append((date: fields[0], close: close))
        }
        guard closes.count >= 2 else { return nil }
        let last = closes[closes.count - 1]
        let previous = closes[closes.count - 2]
        return Level(date: last.date, price: last.close,
                     changePercent: (last.close - previous.close) / previous.close * 100)
    }
}
