import Foundation

/// Runs the rankings that this month's track record is still missing, while the app is open. A missed month can't be
/// filled in later, and iOS doesn't promise background time.
@MainActor
enum MonthlyRankings {
    private static var isRunning = false
    private static var lastTry = Date.distantPast

    static func runIfNeeded() async {
        guard !isRunning, abs(lastTry.timeIntervalSinceNow) > 60 * 60, !missing().isEmpty else { return }
        isRunning = true
        defer { isRunning = false }
        // The screen the user opened loads its prices first.
        try? await Task.sleep(nanoseconds: 10_000_000_000)
        lastTry = Date()
        for source in missing() {
            switch source {
            case "overall": await OverallViewModel.shared.run()
            case "magic": await MagicFormulaViewModel.shared.run()
            default: await FactorUniverseViewModel.shared.run()
            }
            // Not saved means too little loaded, so the others would fare no better. The next try is an hour away.
            if missing().contains(source) { return }
        }
    }

    private static func missing() -> [String] { RankingHistoryStore.shared.missingSources() }
}
