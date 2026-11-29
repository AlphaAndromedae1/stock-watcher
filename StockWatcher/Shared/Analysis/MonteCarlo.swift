import Foundation

/// Reproducible seeded PRNG (SplitMix64) so a given seed gives the same paths.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func index(_ count: Int) -> Int {
        Int(next() % UInt64(max(count, 1)))
    }
}

public struct MonteCarloResult: Sendable, Equatable {
    public let horizonDays: Int
    public let startPrice: Double
    /// Percentiles of the end price with no trend. The median stays at today's price, and volatility sets the spread.
    public let p5: Double
    public let p25: Double
    public let p50: Double
    public let p75: Double
    public let p95: Double
    /// Chance the price ends 10% or more below today, and 10% or more above, with no trend. The two can't both happen.
    public let probDownTenPct: Double
    public let probUpTenPct: Double
    /// Per-step [p5, p25, p50, p75, p95] with no trend, across all replays.
    public let bands: [[Double]]
    /// Per-step median if the past year's trend is carried forward. A comparison, not a forecast.
    public let trendMedian: [Double]
    /// Chance of reaching the target before the stop, and the stop before the target, with no trend.
    public let probTarget: Double?
    public let probStop: Double?
}

/// Bootstrap Monte Carlo: resamples the stock's own daily return factors to simulate many possible future paths.
/// A reality check on the range of outcomes, NOT a prediction (it can't foresee earnings, gaps or news).
/// Adapted (re-implemented in Swift) from the MIT day-trader-skill Time Machine.
public enum MonteCarlo {
    /// Which level a path reaches first within the horizon, if either.
    private enum Hit { case neither, target, stop }

    /// The replays from one set of daily factors. Every path is kept, so the percentiles come from all of them.
    private struct Replays {
        var paths: [[Double]] = []
        var targetFirst = 0
        var stopFirst = 0
    }

    /// Runs the replays from the same seed, so two factor sets differ only in their factors, not their draws.
    private static func replay(factors: [Double], start: Double, horizonDays: Int, replays: Int, seed: UInt64,
                               target: Double?, stop: Double?) -> Replays {
        var rng = SplitMix64(seed: seed)
        var out = Replays()
        out.paths.reserveCapacity(replays)
        for _ in 0..<replays {
            var price = start
            var path: [Double] = [price]
            path.reserveCapacity(horizonDays + 1)
            // Whichever level the path reaches first decides it, so a path counts for one outcome at most.
            var firstHit = Hit.neither
            for _ in 0..<horizonDays {
                price *= factors[rng.index(factors.count)]
                if firstHit == .neither {
                    if let t = target, price >= t {
                        firstHit = .target
                    } else if let s = stop, price <= s {
                        firstHit = .stop
                    }
                }
                path.append(price)
            }
            out.paths.append(path)
            if firstHit == .target { out.targetFirst += 1 }
            if firstHit == .stop { out.stopFirst += 1 }
        }
        return out
    }

    public static func simulate(candles: [Candle],
                                horizonDays: Int,
                                replays: Int = 2500,
                                seed: UInt64 = 19,
                                target: Double? = nil,
                                stop: Double? = nil) -> MonteCarloResult? {
        let closes = candles.closes
        guard closes.count > 30, horizonDays > 0, replays > 0, let start = closes.last, start > 0 else { return nil }

        // Daily multiplicative return factors (close / previous close).
        var factors: [Double] = []
        factors.reserveCapacity(closes.count)
        for i in 1..<closes.count where closes[i - 1] > 0 {
            factors.append(closes[i] / closes[i - 1])
        }
        guard factors.count > 20 else { return nil }

        // The no-trend view removes the average daily log return from every factor, so the median stays at today's
        // price and volatility alone sets the spread. The trend view keeps the past year's factors as they are.
        let meanLog = factors.reduce(0) { $0 + log($1) } / Double(factors.count)
        let centred = factors.map { $0 / exp(meanLog) }

        let flat = replay(factors: centred, start: start, horizonDays: horizonDays, replays: replays,
                          seed: seed, target: target, stop: stop)
        let trend = replay(factors: factors, start: start, horizonDays: horizonDays, replays: replays,
                           seed: seed, target: nil, stop: nil)

        func pctl(_ a: [Double], _ q: Double) -> Double {
            guard !a.isEmpty else { return 0 }
            let idx = min(a.count - 1, max(0, Int(q * Double(a.count))))
            return a[idx]
        }

        let ends = flat.paths.map { $0[horizonDays] }.sorted()
        let total = Double(replays)

        var bands: [[Double]] = []
        var trendMedian: [Double] = []
        bands.reserveCapacity(horizonDays + 1)
        trendMedian.reserveCapacity(horizonDays + 1)
        for step in 0...horizonDays {
            let column = flat.paths.map { $0[step] }.sorted()
            bands.append([pctl(column, 0.05), pctl(column, 0.25), pctl(column, 0.50),
                          pctl(column, 0.75), pctl(column, 0.95)])
            trendMedian.append(pctl(trend.paths.map { $0[step] }.sorted(), 0.50))
        }

        let down = start * 0.9
        let up = start * 1.1
        return MonteCarloResult(
            horizonDays: horizonDays,
            startPrice: start,
            p5: pctl(ends, 0.05),
            p25: pctl(ends, 0.25),
            p50: pctl(ends, 0.50),
            p75: pctl(ends, 0.75),
            p95: pctl(ends, 0.95),
            probDownTenPct: Double(ends.filter { $0 <= down }.count) / total,
            probUpTenPct: Double(ends.filter { $0 >= up }.count) / total,
            bands: bands,
            trendMedian: trendMedian,
            probTarget: target != nil ? Double(flat.targetFirst) / total : nil,
            probStop: stop != nil ? Double(flat.stopFirst) / total : nil)
    }
}
