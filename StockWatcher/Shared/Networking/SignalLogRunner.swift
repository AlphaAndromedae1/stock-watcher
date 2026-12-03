import Foundation

/// Rates every catalog name from its finished sessions and appends the results to the signal log.
///
/// It uses the app's rating code and calls the chart endpoint directly, so it doesn't read or fill the daily-bar cache.
/// It stops after four rate-limited names in a row and keeps what it has. Each rate-limited request still writes its usual
/// warning to the error log, but the run adds one summary line of its own.
public enum SignalLogRunner {
    public struct Summary: Equatable, Sendable {
        public var logged = 0
        public var skipped = 0
        public var stoppedOnRateLimit = false
        public var cancelled = false
    }

    private enum Outcome {
        case logged, skipped, rateLimited
    }

    /// Pause between names, so Yahoo doesn't rate-limit the run.
    static let pauseNanoseconds: UInt64 = 1_500_000_000
    static let stopAfterRateLimits = 4

    /// Runs the whole catalog. Honours cancellation: the rows already logged stay, and the run reports that it was cancelled.
    public static func run(store: SignalLogStore = .shared) async -> Summary {
        var summary = Summary()
        var rateLimitsInARow = 0
        for entry in TSXCatalog.all {
            if Task.isCancelled {
                summary.cancelled = true
                break
            }
            switch await rateOne(entry, store: store) {
            case .logged:
                summary.logged += 1
                rateLimitsInARow = 0
            case .skipped:
                summary.skipped += 1
                rateLimitsInARow = 0
            case .rateLimited:
                rateLimitsInARow += 1
            }
            if rateLimitsInARow >= stopAfterRateLimits {
                summary.stoppedOnRateLimit = true
                break
            }
            try? await Task.sleep(nanoseconds: pauseNanoseconds)
        }

        store.save(status: SignalLogStatus(finishedAt: Date(), logged: summary.logged, skipped: summary.skipped,
                                           stoppedOnRateLimit: summary.stoppedOnRateLimit, cancelled: summary.cancelled))
        var line = "Logged \(summary.logged), skipped \(summary.skipped)"
        if summary.stoppedOnRateLimit { line += ", stopped on rate limits" }
        if summary.cancelled { line += ", cancelled" }
        DebugLog.shared.record(.info, category: "signal log", line)
        return summary
    }

    private static func rateOne(_ entry: TSXCatalog.Entry, store: SignalLogStore) async -> Outcome {
        do {
            let (candles, _) = try await YahooService.shared.fetchCandles(symbol: entry.symbol, range: .oneYear)
            let fetched = Date()
            var bars = candles
            // The newest bar is today's session until the session closes, so its close isn't final yet.
            if let last = bars.last, !SessionGuard.isFinal(barDate: last.date, now: fetched) {
                bars.removeLast()
            }
            // Recent prices, so scoring can run without Yahoo. The last 25 sessions cover any day iOS skipped.
            store.appendPrices(bars.suffix(25).map {
                PriceRow(date: dayString($0.date), symbol: entry.symbol, open: $0.open, close: $0.close)
            })
            guard bars.count >= TechnicalAnalyzer.minimumBars, let last = bars.last else { return .skipped }
            let rating = TechnicalAnalyzer.analyze(bars)
            let setups = SetupScanner.detect(bars).map(\.rawValue).joined(separator: "|")
            let row = SignalRow(date: dayString(last.date), symbol: entry.symbol, votes: rating.allResults.count,
                                avg: rating.summaryAverage, rec: rating.summary.label, flow: rating.flow.label,
                                setups: setups, close: last.close,
                                fetchedAt: ISO8601DateFormatter().string(from: fetched))
            store.append([row])
            return .logged
        } catch YahooError.http(429) {
            return .rateLimited
        } catch {
            return .skipped
        }
    }

    /// yyyy-MM-dd in UTC, the same day the replay tables use for each bar.
    static func dayString(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let parts = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
