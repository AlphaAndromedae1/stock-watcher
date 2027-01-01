import Foundation
import UserNotifications

/// Requests notification permission, and checks alerts against fresh data to
/// fire local notifications. Runs from the app and from background refresh.
final class NotificationManager: @unchecked Sendable {
    static let shared = NotificationManager()

    private let debounce: TimeInterval = 6 * 3600   // don't repeat an alert within 6h

    @discardableResult
    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        return granted
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// The core check. Safe to call often; it self-debounces.
    func checkAndNotify() async {
        guard SettingsStore.shared.alertsEnabled else { return }
        let store = AlertStore.shared
        let active = store.all().filter { $0.enabled }

        let symbols = Set(active.map { $0.symbol })
        for symbol in symbols {
            guard let result = try? await YahooService.shared.fetchCandles(symbol: symbol, range: .oneYear),
                  !result.candles.isEmpty else { continue }
            let quote = YahooService.quote(from: result.meta, fallbackSymbol: symbol, candles: result.candles)
            // Ratings use finished sessions only, the same as the signal log and the Ideas tab.
            let finished = SessionGuard.finished(result.candles, now: Date())
            let ratingNow = finished.count >= TechnicalAnalyzer.minimumBars ? TechnicalAnalyzer.analyze(finished).summary : nil

            for var alert in active where alert.symbol == symbol {
                let yearHigh = result.candles.map(\.close).max() ?? 0
                if alert.kind == .ratingBuy || alert.kind == .ratingSell {
                    guard let ratingNow else { continue }
                    let seenBefore = alert.lastRecommendation
                    alert.lastRecommendation = ratingNow
                    store.update(alert)
                    // The first look only records the rating. After that, a rating alert fires when the rating moves into its tier.
                    guard let seenBefore, !Self.isInTier(seenBefore, alert.kind) else { continue }
                }
                guard let message = evaluate(alert, price: quote.price, rec: ratingNow ?? .neutral, yearHigh: yearHigh) else { continue }
                // Drawdown alerts repeat at most once a day; the others use the usual debounce.
                let wait = alert.kind == .drawdownBelow ? 24 * 3600 : debounce
                if let last = alert.lastTriggered, Date().timeIntervalSince(last) < wait { continue }
                await fire(title: "\(alert.symbolDisplay) alert", body: message)
                alert.lastTriggered = Date()
                store.update(alert)
            }
        }

        await checkVIX()
        await checkHeld()
    }

    /// Alerts for held names: a move into distress, a fall out of the top third, and earnings within a week.
    /// Runs at most once every 12 hours, inside the same alerts setting.
    private func checkHeld() async {
        for alert in await HeldWatchRunner.checkIfDue() {
            await fire(title: "Holding update", body: "\(alert.symbol) \(alert.text)")
        }
    }

    /// Whether a rating sits in the tier a rating alert watches for.
    static func isInTier(_ rec: Recommendation, _ kind: PriceAlert.Kind) -> Bool {
        switch kind {
        case .ratingBuy: return rec == .buy || rec == .strongBuy
        case .ratingSell: return rec == .sell || rec == .strongSell
        default: return false
        }
    }

    private func evaluate(_ alert: PriceAlert, price: Double, rec: Recommendation, yearHigh: Double) -> String? {
        switch alert.kind {
        case .drawdownBelow:
            guard alert.drawdownTriggered(price: price, yearHigh: yearHigh) else { return nil }
            return "\(alert.symbolDisplay) is \(Fmt.percentFromFraction(abs(price / yearHigh - 1), decimals: 0)) below its 1-year high of \(Fmt.price(yearHigh))."
        case .priceAbove:
            return price >= alert.threshold ? "\(alert.symbolDisplay) is \(Fmt.price(price)) — at or above your \(Fmt.price(alert.threshold)) alert." : nil
        case .priceBelow:
            return price <= alert.threshold ? "\(alert.symbolDisplay) is \(Fmt.price(price)) — at or below your \(Fmt.price(alert.threshold)) alert." : nil
        case .ratingBuy:
            return (rec == .buy || rec == .strongBuy) ? "\(alert.symbolDisplay) technical rating is now \(rec.trendLabel)." : nil
        case .ratingSell:
            return (rec == .sell || rec == .strongSell) ? "\(alert.symbolDisplay) technical rating is now \(rec.trendLabel)." : nil
        }
    }

    private func checkVIX() async {
        guard SettingsStore.shared.vixAlertEnabled else { return }
        guard let vix = await CboeVIX.latest() else { return }
        let band = MarketMood.band(for: vix.price)
        guard band == .fearful || band == .panic else { return }
        if let last = SettingsStore.shared.lastVixAlert,
           Date().timeIntervalSince(last) < 24 * 3600 { return }
        await fire(title: vix.changePercent > 0 ? "Market fear is rising" : "Market fear is still high",
                   body: "VIX is \(Fmt.number(vix.price, decimals: 1)) — market mood is \(band.label). \(Fmt.signedPercent(vix.changePercent)) from the close before.")
        SettingsStore.shared.lastVixAlert = Date()
    }

    private func fire(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
