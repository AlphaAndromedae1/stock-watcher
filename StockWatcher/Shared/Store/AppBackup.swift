import Foundation

/// Everything the user entered or that can't be fetched again, in one file they can save and load back.
/// The GitHub token, the signal log (which has its own export) and the caches aren't in it.
public struct AppBackup: Codable, Equatable, Sendable {
    /// 2 added the overall ranking's cohorts, which an app that only knows version 1 refuses as damaged.
    public static let currentVersion = 2

    public struct Settings: Codable, Equatable, Sendable {
        var accountSize: Double
        var maxRiskPerTrade: Double
        var taxAccount: TaxAccount
        var tickerLinks: [String: String]
        var foreignMarks: [String: Bool]
        /// Nil when the user never changed them, so a later change of the defaults still reaches them.
        var weights: [Double]?
        var refreshMinutes: Int
        var defaultRange: ChartRange
        var featuredSymbol: String?
        var alertsEnabled: Bool
        var vixAlertEnabled: Bool
        /// Nil in files saved before the level could be changed.
        var vixAlertLevel: Int?
    }

    public enum Problem: LocalizedError, Equatable {
        case unreadableData(String), notABackup, newerVersion

        public var errorDescription: String? {
            switch self {
            case .unreadableData(let name):
                return "The saved \(name) on this phone can't be read, so no backup was made. Settings › Error log has the details."
            case .notABackup: return "This isn't a Stock Watcher backup, or it's damaged. Nothing was changed."
            case .newerVersion: return "This backup was made by a newer version of the app. Update the app first. Nothing was changed."
            }
        }
    }

    public var version = Self.currentVersion
    public var savedAt: Date
    /// Nil when the user never changed the starter list.
    public var watchlist: [WatchItem]?
    public var holdings: [Holding]
    public var trades: [TradeRecord]
    public var plans: [String: TradePlan]
    public var alerts: [PriceAlert]
    public var scores: [String: [ScoreSample]]
    public var rankings: [RankingSnapshot]
    public var settings: Settings

    private static func group(_ defaults: UserDefaults?) -> UserDefaults {
        defaults ?? UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    // MARK: Saving

    /// Reads what's on the phone. Data that can't be read stops the backup, so a file never looks complete when it isn't.
    public static func make(defaults: UserDefaults? = nil, rankings: RankingHistoryStore = .shared,
                            now: Date = Date()) throws -> AppBackup {
        let defaults = group(defaults)
        func read<T: Decodable>(_ type: T.Type, _ key: String, _ name: String) throws -> T? {
            guard let data = defaults.data(forKey: key) else { return nil }
            guard let value = try? JSONDecoder().decode(type, from: data) else {
                defaults.keepUnreadable(data, forKey: key)
                throw Problem.unreadableData(name)
            }
            return value
        }
        var scores: [String: [ScoreSample]] = [:]
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(ScoreHistoryStore.keyPrefix) {
            let symbol = String(key.dropFirst(ScoreHistoryStore.keyPrefix.count))
            // The app rebuilds this one as it goes, so an unreadable history doesn't stop the backup.
            scores[symbol] = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([ScoreSample].self, from: $0) }
        }
        let store = SettingsStore(defaults: defaults)
        let weights = store.weights
        return AppBackup(
            savedAt: now,
            watchlist: try read([WatchItem].self, WatchlistStore.key, "watchlist"),
            holdings: try read([Holding].self, HoldingsStore.key, "holdings") ?? [],
            trades: try read([TradeRecord].self, TradeLogStore.key, "trade log") ?? [],
            plans: try read([String: TradePlan].self, TradePlanStore.key, "trade plans") ?? [:],
            alerts: try read([PriceAlert].self, AlertStore.key, "alerts") ?? [],
            scores: scores,
            rankings: RankingTracking.sources.flatMap { rankings.snapshots(source: $0) },
            settings: Settings(
                accountSize: store.accountSize, maxRiskPerTrade: store.maxRiskPerTrade, taxAccount: store.taxAccount,
                tickerLinks: store.tickerLinks, foreignMarks: store.foreignMarks,
                weights: weights == .default ? nil : [weights.technical, weights.fundamental, weights.analyst, weights.target],
                refreshMinutes: store.refreshMinutes, defaultRange: store.defaultRange, featuredSymbol: store.featuredSymbol,
                alertsEnabled: store.alertsEnabled, vixAlertEnabled: store.vixAlertEnabled,
                vixAlertLevel: store.vixAlertLevel))
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    // MARK: Restoring

    /// Reads and checks a whole file, before anything on the phone is touched.
    public static func read(_ data: Data) throws -> AppBackup {
        struct Header: Decodable { let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw Problem.notABackup }
        guard header.version <= currentVersion else { throw Problem.newerVersion }
        guard let backup = try? JSONDecoder().decode(AppBackup.self, from: data),
              backup.settings.weights.map({ $0.count == 4 }) ?? true,
              // The source and month become a file name, so only the app's own forms are accepted.
              backup.rankings.allSatisfy({ RankingTracking.sources.contains($0.source)
                  && $0.month.range(of: "^[0-9]{4}-[0-9]{2}\\z", options: .regularExpression) != nil })
        else { throw Problem.notABackup }
        return backup
    }

    /// Replaces what's on the phone, except rankings and score history, which are only added to.
    public func restore(defaults: UserDefaults? = nil, rankings store: RankingHistoryStore = .shared) throws {
        let defaults = Self.group(defaults)
        let encoder = JSONEncoder()
        var values: [String: Data] = [
            HoldingsStore.key: try encoder.encode(holdings),
            TradeLogStore.key: try encoder.encode(trades),
            TradePlanStore.key: try encoder.encode(plans),
            AlertStore.key: try encoder.encode(alerts),
        ]
        for (symbol, samples) in scores {
            let key = ScoreHistoryStore.keyPrefix + symbol
            let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([ScoreSample].self, from: $0) }
            // The phone's own history stays when it's the more recent one.
            if let last = saved?.last, let new = samples.last, last.date > new.date { continue }
            values[key] = try encoder.encode(samples)
        }
        let list = try watchlist.map { try encoder.encode($0) }

        // The rankings are files and can fail, so they go first, while nothing has been replaced yet.
        for snapshot in rankings { try store.restore(snapshot) }

        for (key, data) in values { defaults.set(data, forKey: key) }
        if let list { defaults.set(list, forKey: WatchlistStore.key) } else { defaults.removeObject(forKey: WatchlistStore.key) }

        let target = SettingsStore(defaults: defaults)
        target.accountSize = settings.accountSize
        target.maxRiskPerTrade = settings.maxRiskPerTrade
        target.taxAccount = settings.taxAccount
        target.tickerLinks = settings.tickerLinks
        target.foreignMarks = settings.foreignMarks
        if let w = settings.weights {
            target.weights = CompositeEvaluator.Weights(technical: w[0], fundamental: w[1], analyst: w[2], target: w[3])
        } else {
            target.clearWeights()
        }
        target.refreshMinutes = settings.refreshMinutes
        target.defaultRange = settings.defaultRange
        target.featuredSymbol = settings.featuredSymbol
        target.alertsEnabled = settings.alertsEnabled
        target.vixAlertEnabled = settings.vixAlertEnabled
        target.vixAlertLevel = settings.vixAlertLevel ?? SettingsStore.defaultVIXAlertLevel
    }

    /// What the file holds, for the question before it replaces anything.
    public var contents: String {
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
        return [count(holdings.count, "holding"), count(trades.count, "trade"), count(alerts.count, "alert"),
                count(rankings.count, "saved ranking")].joined(separator: ", ")
    }
}
