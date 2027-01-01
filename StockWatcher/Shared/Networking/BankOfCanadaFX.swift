import Foundation

/// The Bank of Canada's daily USD/CAD rate, from its public Valet API, in Canadian dollars per U.S. dollar.
/// It's published on business days only. A weekend or holiday takes the last rate before it, which is the usual
/// convention for Canadian tax figures. It replaces a live market quote, so the app's conversions use the same
/// official rate the user would find on the Bank of Canada site.
public enum BankOfCanadaFX {

    public struct Rate: Equatable, Sendable, Codable {
        /// The day the rate was published for, as yyyy-MM-dd.
        public let date: String
        public let usdToCad: Double
    }

    /// The most recent published rate, or nil when the request fails or nothing usable comes back. It can be a business
    /// day old, so a live USD price converted with it combines today's price with yesterday's rate.
    /// The rate is published once a business day, so today's copy is kept and the API is asked only once a day.
    public static func latest() async -> Rate? {
        await DataCache.shared.dailyValue(Rate.self, key: "boc-latest") { await downloadLatest() }
    }

    /// The latest published rate and the one before it, for the day's change. Kept for the day, like `latest()`.
    public static func latestPair() async -> (latest: Rate, previous: Rate)? {
        guard let saved = await DataCache.shared.dailyValue(RatePair.self, key: "boc-pair", fetch: { await downloadPair() }) else {
            return nil
        }
        return (saved.latest, saved.previous)
    }

    private static func downloadPair() async -> RatePair? {
        guard let url = URL(string: "https://www.bankofcanada.ca/valet/observations/FXUSDCAD/json?recent=10"),
              let data = await fetch(url) else { return nil }
        let rates = recentRates(data)
        guard rates.count >= 2 else { return nil }
        return RatePair(latest: rates[0], previous: rates[1])
    }

    /// Every published rate in the reply, newest first.
    private static func recentRates(_ data: Data) -> [Rate] {
        guard let decoded = try? JSONDecoder().decode(Valet.self, from: data) else { return [] }
        return decoded.observations.compactMap { rate(from: $0) }.sorted { $0.date > $1.date }
    }

    private struct RatePair: Codable {
        let latest: Rate
        let previous: Rate
    }

    private static func downloadLatest() async -> Rate? {
        guard let url = URL(string: "https://www.bankofcanada.ca/valet/observations/FXUSDCAD/json?recent=10"),
              let data = await fetch(url) else { return nil }
        return parseLatest(data)
    }

    /// The rate for a calendar day in Toronto, or the last published rate before it. Nil when the
    /// request fails or no rate is published in the ten days up to that day.
    public static func rate(on day: Date) async -> Rate? {
        let end = dayText(day)
        let start = dayText(day.addingTimeInterval(-10 * 86_400))
        guard let url = URL(string: "https://www.bankofcanada.ca/valet/observations/FXUSDCAD/json?start_date=\(start)&end_date=\(end)"),
              let data = await fetch(url) else { return nil }
        return parseOnOrBefore(data, dateString: end)
    }

    /// The Toronto calendar day as yyyy-MM-dd, the form the API uses. It sorts in date order.
    static func dayText(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = SessionGuard.zone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: day)
    }

    // MARK: Parsing (kept apart from the network so it can be tested with fixed JSON)

    /// The newest observation that has a rate.
    static func parseLatest(_ data: Data) -> Rate? {
        guard let decoded = try? JSONDecoder().decode(Valet.self, from: data) else { return nil }
        return newestRate(decoded.observations, onOrBefore: nil)
    }

    /// The latest observation dated on or before `dateString` that has a rate.
    static func parseOnOrBefore(_ data: Data, dateString: String) -> Rate? {
        guard let decoded = try? JSONDecoder().decode(Valet.self, from: data) else { return nil }
        return newestRate(decoded.observations, onOrBefore: dateString)
    }

    /// The newest rate by date. The API returns its observations in either order (the recent-observations request
    /// lists the newest day first, a date range lists the oldest first), so the choice is made by date, not position.
    private static func newestRate(_ observations: [Valet.Observation], onOrBefore day: String?) -> Rate? {
        var newest: Rate?
        for observation in observations {
            if let day, observation.d > day { continue }
            guard let found = rate(from: observation) else { continue }
            if let current = newest, current.date >= found.date { continue }
            newest = found
        }
        return newest
    }

    private static func rate(from observation: Valet.Observation) -> Rate? {
        guard let text = observation.FXUSDCAD?.v, let value = Double(text), value > 0 else { return nil }
        return Rate(date: observation.d, usdToCad: value)
    }

    private static func fetch(_ url: URL) async -> Data? {
        do {
            let (data, response) = try await SampleDataProtocol.urlSession.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                DebugLog.shared.record(.warning, category: "bank of canada", "Rate request returned an unexpected status")
                return nil
            }
            return data
        } catch {
            // A request the app cancelled is normal and isn't logged as an error.
            if !error.isCancelledRequest {
                DebugLog.shared.record(.error, category: "bank of canada", "Rate request failed: \(error.localizedDescription)")
            }
            return nil
        }
    }

    /// The part of the Valet JSON the app reads. Days without a rate have no FXUSDCAD entry.
    private struct Valet: Decodable {
        struct Observation: Decodable {
            let d: String
            let FXUSDCAD: Value?
            struct Value: Decodable { let v: String }
        }
        let observations: [Observation]
    }
}
