import Foundation

/// The score a widget shows for one stock. A recent full score from the app wins. Without one, the widget shows the
/// technical rating and marks it as technical-only, rather than presenting it as the full Stock Watcher Score.
public struct ResolvedScore: Equatable, Sendable {
    public let score: Int
    public let band: CompositeEvaluator.Band
    /// True when the number comes from technicals alone, with no fundamentals behind it.
    public let isTechnicalOnly: Bool
}

public enum WidgetScore {
    public static func resolve(technicalOnly: CompositeEvaluator.Result?,
                               saved: FullScore?,
                               now: Date = Date()) -> ResolvedScore? {
        if let saved,
           now.timeIntervalSince(saved.savedAt) <= FullScoreStore.maxAge,
           let band = CompositeEvaluator.Band(rawValue: saved.bandRaw) {
            return ResolvedScore(score: saved.score, band: band, isTechnicalOnly: false)
        }
        guard let technicalOnly else { return nil }
        return ResolvedScore(score: technicalOnly.score, band: technicalOnly.band, isTechnicalOnly: true)
    }
}
