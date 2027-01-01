import Foundation

/// Rates every catalog name from its finished sessions and appends the results to the signal log.
///
/// Sessions an earlier run missed are filled in from the same download, each rated only on the bars up to that day.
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
        /// Earlier sessions added for names an earlier run missed.
        public var filledIn = 0
    }

    private enum Outcome: Equatable {
        /// How many of the rows are for earlier sessions.
        case logged(filledIn: Int)
        case unchanged, skipped, rateLimited, offline, failed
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
        let logged = store.loggedDates()
        let todo = pending(TSXCatalog.all, lastLogged: logged.compactMapValues { $0.max() }, lastPriced: store.lastPriceDates(),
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
            let (outcome, prices) = await rateOne(entry, logged: logged[entry.symbol] ?? [], store: store)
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
            case .logged(let filledIn):
                summary.logged += 1
                summary.filledIn += filledIn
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
                                           stoppedOffline: summary.stoppedOffline, filledIn: summary.filledIn))
        var line = "Logged \(summary.logged), up to date \(summary.upToDate), skipped \(summary.skipped), failed \(summary.failed)"
        if summary.filledIn > 0 { line += ", missed days filled in \(summary.filledIn)" }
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
    private static func rateOne(_ entry: TSXCatalog.Entry, logged: Set<String>, store: SignalLogStore) async -> (Outcome, [PriceRow]) {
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
            let rows = missingRows(symbol: entry.symbol, bars: bars, logged: logged, fetched: fetched)
            guard store.append(rows) > 0 else { return (.unchanged, prices) }
            let newest = dayString(last.date)
            return (.logged(filledIn: rows.filter { $0.date < newest }.count), prices)
        } catch YahooError.http(429) {
            return (.rateLimited, [])
        } catch is URLError {
            return (.offline, [])
        } catch {
            // Yahoo answered, but not with usable data for this name.
            return (.failed, [])
        }
    }

    /// A row for every session that isn't logged: the newest, and any missed since the name was first logged. Each is rated
    /// on the bars up to that day, so later prices can't leak into it. `fetched_at` shows which rows were filled in late.
    /// A session with fewer than `minimumBars` behind it can't be rated, so a gap of more than about 50 sessions stays.
    static func missingRows(symbol: String, bars: [Candle], logged: Set<String>, fetched: Date) -> [SignalRow] {
        let firstLogged = logged.min()
        let fetchedAt = ISO8601DateFormatter().string(from: fetched)
        return bars.indices.compactMap { index -> SignalRow? in
            guard index + 1 >= TechnicalAnalyzer.minimumBars else { return nil }
            let date = dayString(bars[index].date)
            guard !logged.contains(date), index == bars.count - 1 || firstLogged.map({ date > $0 }) == true else { return nil }
            let known = Array(bars[...index])
            let rating = TechnicalAnalyzer.analyze(known)
            return SignalRow(date: date, symbol: symbol, votes: rating.allResults.count, avg: rating.summaryAverage,
                             rec: rating.summary.label, flow: rating.flow.label,
                             setups: SetupScanner.detect(known).map(\.rawValue).joined(separator: "|"),
                             close: bars[index].close, fetchedAt: fetchedAt)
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
