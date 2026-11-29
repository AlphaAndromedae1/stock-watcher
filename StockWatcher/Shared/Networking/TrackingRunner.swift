import Foundation

/// The results for one cohort, over every horizon whose end month is complete.
public struct CohortReport: Equatable, Sendable {
    public let snapshot: RankingSnapshot
    /// The newest month whose price is final. Returns can't reach past it.
    public let lastComplete: String
    public let results: [CohortResult]
}

/// Measures a saved cohort forward. It makes one request per name, so it runs on demand from the track-record
/// card and never at launch. Names are fetched four at a time, with a short pause between batches.
public enum TrackingRunner {

    public static func evaluate(_ snapshot: RankingSnapshot, now: Date = Date()) async -> CohortReport {
        let lastComplete = RankingTracking.lastCompleteMonth(now: now)
        let symbols = snapshot.names.map { $0.symbol }

        var prices: [String: [String: Double]] = [:]
        var start = 0
        while start < symbols.count {
            let end = min(start + 4, symbols.count)
            let batch = Array(symbols[start..<end])
            let fetched = await withTaskGroup(of: (String, [String: Double]?).self) { group -> [(String, [String: Double]?)] in
                for symbol in batch {
                    group.addTask { (symbol, await MonthlyPrices.fetch(symbol: symbol)) }
                }
                var out: [(String, [String: Double]?)] = []
                for await item in group {
                    out.append(item)
                }
                return out
            }
            for (symbol, series) in fetched {
                if let series { prices[symbol] = series }
            }
            start = end
            if start < symbols.count {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        let benchmark = await MonthlyPrices.fetch(symbol: RankingTracking.benchmarkSymbol)

        var results: [CohortResult] = []
        for horizon in RankingTracking.horizons {
            var returns: [String: Double] = [:]
            for name in snapshot.names {
                if let value = RankingTracking.totalReturn(prices: prices[name.symbol] ?? [:],
                                                           from: snapshot.month, horizon: horizon,
                                                           lastComplete: lastComplete) {
                    returns[name.symbol] = value
                }
            }
            let benchmarkReturn = benchmark.flatMap {
                RankingTracking.totalReturn(prices: $0, from: snapshot.month, horizon: horizon,
                                            lastComplete: lastComplete)
            }
            if let result = CohortMath.evaluate(names: snapshot.names, returns: returns,
                                                benchmark: benchmarkReturn, horizonMonths: horizon) {
                results.append(result)
            }
        }
        return CohortReport(snapshot: snapshot, lastComplete: lastComplete, results: results)
    }
}
