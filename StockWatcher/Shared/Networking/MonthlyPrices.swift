import Foundation

/// Five years of month-end prices for one symbol, from adjusted closes so that dividends count toward return.
/// The live quote and the one-year chart don't use this, so their figures stay unadjusted and current.
public enum MonthlyPrices {

    /// Month-end adjusted closes keyed by "yyyy-MM", or nil when the request fails.
    public static func fetch(symbol: String) async -> [String: Double]? {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        var components = URLComponents(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)")
        components?.queryItems = [
            URLQueryItem(name: "range", value: "5y"),
            URLQueryItem(name: "interval", value: "1mo"),
            URLQueryItem(name: "includeAdjustedClose", value: "true")
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await SampleDataProtocol.urlSession.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                DebugLog.shared.record(.warning, category: "history", "Monthly prices for \(symbol) returned an unexpected status")
                return nil
            }
            return parse(data)
        } catch {
            DebugLog.shared.record(.error, category: "history", "Monthly prices for \(symbol) failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Reads the chart JSON. Uses adjusted closes when Yahoo returns them, and raw closes otherwise. Bars with
    /// no price are skipped.
    public static func parse(_ data: Data) -> [String: Double]? {
        guard let envelope = try? JSONDecoder().decode(ChartEnvelope.self, from: data),
              let result = envelope.chart.result?.first,
              let timestamps = result.timestamp else { return nil }
        let prices = result.indicators.adjclose?.first?.adjclose
            ?? result.indicators.quote?.first?.close
            ?? []

        var out: [String: Double] = [:]
        for (index, timestamp) in timestamps.enumerated() where index < prices.count {
            guard let price = prices[index] else { continue }
            out[RankingTracking.month(of: Date(timeIntervalSince1970: timestamp))] = price
        }
        return out.isEmpty ? nil : out
    }

    private struct ChartEnvelope: Decodable {
        let chart: Chart
    }

    private struct Chart: Decodable {
        let result: [ChartResult]?
    }

    private struct ChartResult: Decodable {
        let timestamp: [Double]?
        let indicators: Indicators
    }

    private struct Indicators: Decodable {
        let quote: [QuoteSeries]?
        let adjclose: [AdjCloseSeries]?
    }

    private struct QuoteSeries: Decodable {
        let close: [Double?]?
    }

    private struct AdjCloseSeries: Decodable {
        let adjclose: [Double?]?
    }
}
