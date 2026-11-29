import Foundation

/// Checks the held names for the three alerts. Each name costs one fundamentals request, and the annual statements
/// come from their daily cache. The check runs at most once every 12 hours, so the background task stays light.
public enum HeldWatchRunner {
    public static let interval: TimeInterval = 12 * 3600

    /// The alerts to send now. Returns nothing when the last check was recent, or when there are no holdings.
    public static func checkIfDue(now: Date = Date()) async -> [HeldAlert] {
        let store = HeldWatchStore.shared
        if let last = store.lastRun, now.timeIntervalSince(last) < interval { return [] }
        store.lastRun = now

        // One check per stock, however many accounts hold it, so a stock never alerts twice.
        let symbols = Array(Set(HoldingsStore.shared.all().map { $0.symbol })).sorted()
        guard !symbols.isEmpty else { return [] }

        // The Magic Formula ranking comes from its 24-hour cache, with no request. Without a fresh ranking, the
        // top-third check keeps the earlier reading.
        let topThird = topThirdSymbols()
        var states = store.all()
        var alerts: [HeldAlert] = []
        for symbol in symbols {
            let fundamentals = await YahooService.shared.fetchFundamentals(symbol: symbol)
            let series = await YahooService.shared.fetchAnnualSeries(symbol: symbol)
            let zone = series.flatMap { Altman.zScore(AnnualYears.build($0, maxYears: 1)) }?.zone

            let result = HeldWatch.evaluate(symbol: symbol, previous: states[symbol], altmanZone: zone,
                                            inTopThird: topThird.map { $0.contains(symbol) },
                                            nextEarnings: fundamentals.nextEarningsDate, now: now)
            states[symbol] = result.state
            alerts += result.alerts
        }
        store.save(states)
        return alerts
    }

    /// Symbols in the top third of the cached Magic Formula ranking, or nil when there's no fresh ranking.
    static func topThirdSymbols() -> Set<String>? {
        guard let ranking = MagicFormulaRunner.cachedRanking(), ranking.rows.count >= 3 else { return nil }
        let cutoff = ranking.rows.count / 3
        return Set(ranking.rows.filter { $0.rank <= cutoff }.map { $0.symbol })
    }
}
