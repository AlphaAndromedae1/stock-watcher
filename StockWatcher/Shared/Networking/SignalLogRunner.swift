import Foundation

/// Rates every catalog name from its finished sessions and appends the results to the signal log.
///
/// It uses the app's rating code and calls the chart endpoint directly, so it doesn't read or fill the daily-bar cache.
/// It stops after four rate-limited names, or three network failures, in a row and keeps what it has. Each rate-limited request still writes its usual
/// warning to the error log, but the run adds one summary line of its own.
public enum SignalLogRunner {
    public struct Summary: Equatable, Sendable {
        public var logged = 0
        public var skipped = 0
        public var stoppedOnRateLimit = false
        public var cancelled = false
        public var failed = 0
        public var upToDate = 0
        public var stoppedOffline = false
    }

    private enum Outcome {
        case logged, unchanged, skipped, rateLimited, offline, failed
    }

    /// Pause between names, so Yahoo doesn't rate-limit the run.
    static let pauseNanoseconds: UInt64 = 1_500_000_000
    static let stopAfterRateLimits = 4
    static let stopAfterNetworkFailures = 3

    /// Runs the names that don't have the last finished session yet. Honours cancellation: the rows already logged stay,
    /// and the run reports that it was cancelled. `onProgress` gets the names done so far and the catalog's size.
    public static func run(store: SignalLogStore = .shared,
                           onProgress: (@Sendable (Int, Int) async -> Void)? = nil) async -> Summary {
        var summary = Summary()
        let todo = pending(TSXCatalog.all, lastLogged: store.lastLoggedDates(), lastPriced: store.lastPriceDates(),
                           target: dayString(SessionGuard.lastFinalSession(now: Date())))
        let total = TSXCatalog.all.count
        summary.upToDate = total - todo.count
        var handled = summary.upToDate
        var rateLimitsInARow = 0
        var networkFailuresInARow = 0
        await onProgress?(handled, total)
        for entry in todo {
            if Task.isCancelled {
                summary.cancelled = true
                break
            }
            let (outcome, prices) = await rateOne(entry, store: store)
            // Saved name by name, so a run iOS cuts off keeps what it fetched. One name's year comes from one fetch,
            // so its rows share one adjustment.
            store.upsertPrices(prices)
            // A fetch cut off by cancellation isn't a failure.
            if Task.isCancelled && prices.isEmpty {
                summary.cancelled = true
                break
            }
            handled += 1
            await onProgress?(handled, total)
            switch outcome {
            case .logged: summary.logged += 1
            case .unchanged: summary.upToDate += 1
            case .skipped: summary.skipped += 1
            case .offline, .failed: summary.failed += 1
            case .rateLimited: break
            }
            rateLimitsInARow = outcome == .rateLimited ? rateLimitsInARow + 1 : 0
            networkFailuresInARow = outcome == .offline ? networkFailuresInARow + 1 : 0
            if rateLimitsInARow >= stopAfterRateLimits {
                summary.stoppedOnRateLimit = true
                break
            }
            if networkFailuresInARow >= stopAfterNetworkFailures {
                summary.stoppedOffline = true
                break
            }
            try? await Task.sleep(nanoseconds: pauseNanoseconds)
        }

        store.save(status: SignalLogStatus(finishedAt: Date(), logged: summary.logged, skipped: summary.skipped,
                                           stoppedOnRateLimit: summary.stoppedOnRateLimit, cancelled: summary.cancelled,
                                           failed: summary.failed, upToDate: summary.upToDate,
                                           stoppedOffline: summary.stoppedOffline))
        var line = "Logged \(summary.logged), up to date \(summary.upToDate), skipped \(summary.skipped), failed \(summary.failed)"
        if summary.stoppedOnRateLimit { line += ", stopped on rate limits" }
        if summary.stoppedOffline { line += ", stopped on network failures" }
        if summary.cancelled { line += ", cancelled" }
        DebugLog.shared.record(.info, category: "signal log", line)
        return summary
    }

    /// The names whose rating or price is older than `target`. A name is only as current as the older of the two.
    /// Never logged comes first, then the longest ago; catalog order breaks ties.
    static func pending(_ entries: [TSXCatalog.Entry], lastLogged: [String: String], lastPriced: [String: String],
                        target: String) -> [TSXCatalog.Entry] {
        entries.enumerated()
            .map { (date: min(lastLogged[$1.symbol] ?? "", lastPriced[$1.symbol] ?? ""), offset: $0, entry: $1) }
            .filter { $0.date < target }
            .sorted { ($0.date, $0.offset) < ($1.date, $1.offset) }
            .map(\.entry)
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
            return (store.append([row]) > 0 ? .logged : .unchanged, prices)
        } catch YahooError.http(429) {
            return (.rateLimited, [])
        } catch is URLError {
            return (.offline, [])
        } catch {
            // Yahoo answered, but not with usable data for this name.
            return (.failed, [])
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
