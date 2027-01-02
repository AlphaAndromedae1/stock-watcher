import Foundation

/// User preferences, shared with the widget via the App Group.
public final class SettingsStore: @unchecked Sendable {
    public static let shared = SettingsStore()

    private let defaults: UserDefaults
    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: WatchlistStore.appGroupID) ?? .standard
    }

    private enum Key {
        static let refreshMinutes = "settings.refreshMinutes"
        static let defaultRange = "settings.defaultRange"
        static let wTechnical = "settings.weight.technical"
        static let wFundamental = "settings.weight.fundamental"
        static let wAnalyst = "settings.weight.analyst"
        static let wTarget = "settings.weight.target"
        static let alertsEnabled = "settings.alertsEnabled"
        static let vixAlertEnabled = "settings.vixAlertEnabled"
        static let vixAlertLevel = "settings.vixAlertLevel"
        static let vixAlertSent = "settings.vixAlertSent"
        static let lastVixAlert = "settings.lastVixAlert"
        static let featuredSymbol = "settings.featuredSymbol"
        static let accountSize = "settings.accountSize"
        static let maxRiskPerTrade = "settings.maxRiskPerTrade"
        static let taxAccount = "settings.taxAccount"
        static let tickerLinks = "settings.tickerLinks"
        static let foreignMarks = "settings.foreignMarks"
    }

    /// The account holdings sit in. Used only for the tax notes on the Quant Checks card.
    public var taxAccount: TaxAccount {
        get {
            if let raw = defaults.string(forKey: Key.taxAccount), let a = TaxAccount(rawValue: raw) {
                return a
            }
            return .nonRegistered
        }
        set { defaults.set(newValue.rawValue, forKey: Key.taxAccount) }
    }

    /// Tickers the user says are the same stock: each key counts as its value in the tax checks, such as SHOP as SHOP.TO.
    public var tickerLinks: [String: String] {
        get { defaults.dictionary(forKey: Key.tickerLinks) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.tickerLinks) }
    }

    /// Stocks the user marked as foreign property (true) or a Canadian company (false). Unmarked ones are guessed.
    public var foreignMarks: [String: Bool] {
        get { defaults.dictionary(forKey: Key.foreignMarks) as? [String: Bool] ?? [:] }
        set { defaults.set(newValue, forKey: Key.foreignMarks) }
    }

    public var accountSize: Double {
        get { doubleOr(Key.accountSize, 5000) }
        set { defaults.set(newValue, forKey: Key.accountSize) }
    }

    public var maxRiskPerTrade: Double {
        get { doubleOr(Key.maxRiskPerTrade, 50) }
        set { defaults.set(newValue, forKey: Key.maxRiskPerTrade) }
    }

    /// The stock the single-stock widget should feature. nil/empty = auto (Top Pick).
    public var featuredSymbol: String? {
        get {
            let s = defaults.string(forKey: Key.featuredSymbol) ?? ""
            return s.isEmpty ? nil : s
        }
        set { defaults.set(newValue ?? "", forKey: Key.featuredSymbol) }
    }

    public var refreshMinutes: Int {
        get {
            let v = defaults.object(forKey: Key.refreshMinutes) as? Int ?? 30
            return min(max(v, 5), 240)
        }
        set { defaults.set(min(max(newValue, 5), 240), forKey: Key.refreshMinutes) }
    }

    public var defaultRange: ChartRange {
        get {
            if let raw = defaults.string(forKey: Key.defaultRange), let r = ChartRange(rawValue: raw) {
                return r
            }
            return .oneYear
        }
        set { defaults.set(newValue.rawValue, forKey: Key.defaultRange) }
    }

    public var weights: CompositeEvaluator.Weights {
        get {
            let fallback = CompositeEvaluator.Weights.default
            let stored = CompositeEvaluator.Weights(
                technical: doubleOr(Key.wTechnical, fallback.technical),
                fundamental: doubleOr(Key.wFundamental, fallback.fundamental),
                analyst: doubleOr(Key.wAnalyst, fallback.analyst),
                target: doubleOr(Key.wTarget, fallback.target))
            // Saved before the rebalance and never changed by the user: use the current default.
            return stored == CompositeEvaluator.Weights.previousDefault ? fallback : stored
        }
        set {
            defaults.set(newValue.technical, forKey: Key.wTechnical)
            defaults.set(newValue.fundamental, forKey: Key.wFundamental)
            defaults.set(newValue.analyst, forKey: Key.wAnalyst)
            defaults.set(newValue.target, forKey: Key.wTarget)
        }
    }

    public var alertsEnabled: Bool {
        get { defaults.object(forKey: Key.alertsEnabled) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Key.alertsEnabled) }
    }

    public var vixAlertEnabled: Bool {
        get { defaults.object(forKey: Key.vixAlertEnabled) as? Bool ?? false }
        set {
            if newValue, !vixAlertEnabled { rearmVIXAlert() }
            defaults.set(newValue, forKey: Key.vixAlertEnabled)
        }
    }

    /// The levels the VIX alert can be set to, and where it starts: the bottom of Market Mood's Fearful band.
    public static let vixAlertLevels = 10...80
    public static let defaultVIXAlertLevel = 28

    /// The VIX alert is sent at this level or higher.
    public var vixAlertLevel: Int {
        get { defaults.object(forKey: Key.vixAlertLevel) as? Int ?? Self.defaultVIXAlertLevel }
        set {
            let level = min(max(newValue, Self.vixAlertLevels.lowerBound), Self.vixAlertLevels.upperBound)
            if level != vixAlertLevel { rearmVIXAlert() }
            defaults.set(level, forKey: Key.vixAlertLevel)
        }
    }

    /// Whether to send the VIX alert for this reading, and remembers it. It's sent once when the VIX reaches the level,
    /// and again only after the VIX has been back under it, at most once a day.
    public func takeVIXAlert(price: Double, now: Date = Date()) -> Bool {
        guard vixAlertEnabled else { return false }
        guard price >= Double(vixAlertLevel) else {
            defaults.set(false, forKey: Key.vixAlertSent)
            return false
        }
        if defaults.bool(forKey: Key.vixAlertSent) { return false }
        if let last = lastVixAlert, now.timeIntervalSince(last) < 24 * 3600 { return false }
        defaults.set(true, forKey: Key.vixAlertSent)
        lastVixAlert = now
        return true
    }

    /// A new level, or switching the alert on, starts fresh.
    private func rearmVIXAlert() {
        defaults.removeObject(forKey: Key.vixAlertSent)
        lastVixAlert = nil
    }

    public var lastVixAlert: Date? {
        get { defaults.object(forKey: Key.lastVixAlert) as? Date }
        set { defaults.set(newValue, forKey: Key.lastVixAlert) }
    }

    public func resetWeights() { weights = .default }

    /// Forgets the saved weights, so the current defaults apply, and later ones too.
    func clearWeights() {
        for key in [Key.wTechnical, Key.wFundamental, Key.wAnalyst, Key.wTarget] { defaults.removeObject(forKey: key) }
    }

    private func doubleOr(_ key: String, _ fallback: Double) -> Double {
        defaults.object(forKey: key) as? Double ?? fallback
    }
}
