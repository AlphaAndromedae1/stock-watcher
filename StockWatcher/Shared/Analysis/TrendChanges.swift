import Foundation

/// How often a stock's rating changed direction lately. Informational only: it never feeds a rating, the Score or an alert.
public struct TrendChanges: Equatable, Sendable {
    /// Finished sessions looked back over.
    public let sessions: Int
    public let changes: Int
    /// Sessions since the last change, where 0 is the newest session. Nil when there was none.
    public let lastChange: Int?

    /// Fewer sessions than this say too little, so nothing is shown.
    static let minimumSessions = 30

    /// Rates each recent session again from the bars up to that day. Uptrend and Strong uptrend are the same direction,
    /// and so are the two downtrends. It runs about 50 full ratings, so call it off the main thread.
    public static func scan(_ finished: [Candle], sessions limit: Int = 50) -> TrendChanges? {
        let sessions = min(limit, finished.count - TechnicalAnalyzer.minimumBars)
        guard sessions >= minimumSessions else { return nil }
        return count((0...sessions).reversed().map { ago in
            direction(TechnicalAnalyzer.analyze(Array(finished.dropLast(ago))).summary)
        })
    }

    static func direction(_ rating: Recommendation) -> Int {
        switch rating {
        case .buy, .strongBuy: return 1
        case .neutral: return 0
        case .sell, .strongSell: return -1
        }
    }

    /// `directions` runs oldest to newest and starts with the session before the first one counted.
    static func count(_ directions: [Int]) -> TrendChanges {
        let changed = zip(directions, directions.dropFirst()).map { $0 != $1 }
        return TrendChanges(sessions: changed.count, changes: changed.filter { $0 }.count,
                            lastChange: changed.lastIndex(of: true).map { changed.count - 1 - $0 })
    }

    public var text: String {
        guard let lastChange else { return "The direction hasn't changed in the last \(sessions) trading days." }
        let times = changes == 1 ? "once" : "\(changes) times"
        let when = lastChange == 0 ? "on the latest day" : lastChange == 1 ? "1 day ago" : "\(lastChange) days ago"
        return "The direction changed \(times) in the last \(sessions) trading days, \(changes == 1 ? "" : "most recently ")\(when)."
    }
}
