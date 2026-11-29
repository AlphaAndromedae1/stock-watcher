import Foundation

/// How the trades made under one setup have done since they were made.
public struct DecisionRow: Equatable, Sendable, Identifiable {
    public let setup: String
    public let trades: Int
    /// Average return of the bought stocks, in each stock's own currency, over the months they were held.
    public let averageReturn: Double
    /// Average XIC.TO return over the same months.
    public let averageBenchmark: Double
    /// Share of these trades that beat XIC.TO over the same months.
    public let beatBenchmark: Double

    public var averageExcess: Double { averageReturn - averageBenchmark }
    public var id: String { setup }

    public init(setup: String, trades: Int, averageReturn: Double, averageBenchmark: Double, beatBenchmark: Double) {
        self.setup = setup
        self.trades = trades
        self.averageReturn = averageReturn
        self.averageBenchmark = averageBenchmark
        self.beatBenchmark = beatBenchmark
    }
}

public enum DecisionRecord {
    private struct Sample {
        let stock: Double
        let benchmark: Double
    }

    /// For each buy made under a setup, the return from its month-end price to the last complete month, compared
    /// with XIC.TO over the same months. Only buys with a setup and a finished window count. The result is grouped
    /// by setup, most trades first. Returns are in each stock's own currency, while XIC.TO is in CAD, so this is a
    /// comparison, not a precise measure.
    public static func summarize(buys: [TradeRecord], monthlyPrices: [String: [String: Double]],
                                 benchmark: [String: Double], lastComplete: String) -> [DecisionRow] {
        var samples: [String: [Sample]] = [:]
        for buy in buys where buy.isBuy {
            guard let setup = buy.setup, !setup.isEmpty else { continue }
            let start = RankingTracking.month(of: buy.date)
            guard let startIndex = RankingTracking.monthIndex(start),
                  let endIndex = RankingTracking.monthIndex(lastComplete),
                  startIndex < endIndex else { continue }
            let horizon = endIndex - startIndex
            guard let stock = RankingTracking.totalReturn(prices: monthlyPrices[buy.symbol] ?? [:], from: start,
                                                          horizon: horizon, lastComplete: lastComplete),
                  let bench = RankingTracking.totalReturn(prices: benchmark, from: start, horizon: horizon,
                                                          lastComplete: lastComplete) else { continue }
            samples[setup, default: []].append(Sample(stock: stock, benchmark: bench))
        }

        return samples.map { entry -> DecisionRow in
            let items = entry.value
            let count = Double(items.count)
            return DecisionRow(
                setup: entry.key,
                trades: items.count,
                averageReturn: items.reduce(0) { $0 + $1.stock } / count,
                averageBenchmark: items.reduce(0) { $0 + $1.benchmark } / count,
                beatBenchmark: Double(items.filter { $0.stock > $0.benchmark }.count) / count)
        }
        .sorted { a, b in a.trades != b.trades ? a.trades > b.trades : a.setup < b.setup }
    }
}
