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
    /// `onProgress` gets the number of names handled so far.
    public static func run(store: SignalLogStore = .shared,
                           onProgress: (@Sendable (Int) -> Void)? = nil) async -> Summary {
        var summary = Summary()
        var handled = 0
        var rateLimitsInARow = 0
        for entry in stalestFirst(TSXCatalog.all, lastLogged: store.lastLoggedDates()) {
            if Task.isCancelled {
                summary.cancelled = true
                break
            }
            let (outcome, prices) = await rateOne(entry, store: store)
            // Saved name by name, so a run iOS cuts off keeps what it fetched. One name's year comes from one fetch,
            // so its rows share one adjustment.
            store.upsertPrices(prices)
            handled += 1
            onProgress?(handled)
            switch outcome {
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

    /// Names never logged come first, then the longest ago, so a run picks up where a cut-off run stopped. Catalog order
    /// breaks ties.
    static func stalestFirst(_ entries: [TSXCatalog.Entry], lastLogged: [String: String]) -> [TSXCatalog.Entry] {
        entries.enumerated().sorted {
            (lastLogged[$0.element.symbol] ?? "", $0.offset) < (lastLogged[$1.element.symbol] ?? "", $1.offset)
        }.map(\.element)
    }

    /// Rates one name and returns its outcome, plus the year of prices it fetched, adjusted for dividends and splits.
    private static func rateOne(_ entry: TSXCatalog.Entry, store: SignalLogStore) async -> (Outcome, [PriceRow]) {
        do {
            let (candles, factors) = try await YahooService.shared.fetchCandlesAndFactors(symbol: entry.symbol, range: .oneYear)
            let fetched = Date()
            var bars = candles
            var adjustments = factors
            // The newest bar is today's session until the session closes, so its close isn't final yet.
            if let last = bars.last, !SessionGuard.isFinal(barDate: last.date, now: fetched) {
                bars.removeLast()
                adjustments.removeLast()
            }
            let prices = zip(bars, adjustments).map { pair -> PriceRow in
                PriceRow(date: dayString(pair.0.date), symbol: entry.symbol,
                         open: pair.0.open * pair.1, close: pair.0.close * pair.1)
            }
            guard bars.count >= TechnicalAnalyzer.minimumBars, let last = bars.last else { return (.skipped, prices) }
            let rating = TechnicalAnalyzer.analyze(bars)
            let setups = SetupScanner.detect(bars).map(\.rawValue).joined(separator: "|")
            let row = SignalRow(date: dayString(last.date), symbol: entry.symbol, votes: rating.allResults.count,
                                avg: rating.summaryAverage, rec: rating.summary.label, flow: rating.flow.label,
                                setups: setups, close: last.close,
                                fetchedAt: ISO8601DateFormatter().string(from: fetched))
            store.append([row])
            return (.logged, prices)
        } catch YahooError.http(429) {
            return (.rateLimited, [])
        } catch {
            return (.skipped, [])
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
