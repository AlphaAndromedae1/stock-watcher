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

        // The top-third check compares with the ranking saved by the last run. That doesn't expire, because a ranking
        // only changes when it's run again. A name that wasn't ranked keeps its earlier reading.
        let saved = store.lastRanking()
        var states = store.all()
        var alerts: [HeldAlert] = []
        for symbol in symbols {
            // Funds and ETFs have no company statements, so only equities (or an unknown type) get the two requests.
            let type = await UniverseChart.load(symbol: symbol, refresh: false)?.quote.instrumentType?.uppercased()
            var fundamentals = Fundamentals()
            var series: [String: [AnnualPoint]]? = nil
            if type == nil || type == "EQUITY" {
                fundamentals = await YahooService.shared.fetchFundamentals(symbol: symbol)
                series = await YahooService.shared.fetchAnnualSeries(symbol: symbol)
            }
            var zone = series.flatMap { Altman.zScore(AnnualYears.build($0, maxYears: 1)) }?.zone
            // The profile costs a request, so it's read only when an alert could follow.
            if zone == .distress {
                let profile = await YahooService.shared.fetchProfile(symbol: symbol)
                if Altman.exclusion(sector: profile.sector, industry: profile.industry) != nil { zone = nil }
            }

            let result = HeldWatch.evaluate(symbol: symbol, previous: states[symbol], altmanZone: zone,
                                            inTopThird: HeldWatch.inTopThird(symbol: symbol, in: saved),
                                            nextEarnings: fundamentals.nextEarningsDate, now: now,
                                            rankingDate: saved?.date)
            states[symbol] = result.state
            alerts += result.alerts
        }
        store.save(states)
        return alerts
    }

}
