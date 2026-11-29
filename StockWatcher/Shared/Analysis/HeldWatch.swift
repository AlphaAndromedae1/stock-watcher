import Foundation

/// What the app remembers about one held name, so an alert fires on a change rather than on every check.
public struct HeldState: Codable, Equatable, Sendable {
    /// The Altman zone last seen, as an `AltmanZone` raw value.
    public var altmanZone: String?
    /// Whether the name was in the top third of the Magic Formula ranking last time.
    public var inTopThird: Bool?
    /// The earnings date already announced, as a day number, so it's announced once.
    public var announcedEarningsDay: Int?

    public init(altmanZone: String? = nil, inTopThird: Bool? = nil, announcedEarningsDay: Int? = nil) {
        self.altmanZone = altmanZone
        self.inTopThird = inTopThird
        self.announcedEarningsDay = announcedEarningsDay
    }
}

public struct HeldAlert: Equatable, Sendable {
    public let symbol: String
    public let text: String

    public init(symbol: String, text: String) {
        self.symbol = symbol
        self.text = text
    }
}

/// Alerts for held names. Three things are watched: a move into Altman's distress zone, a fall out of the top third
/// of the Magic Formula ranking, and earnings due within a week. Pure, so the rules can be tested.
public enum HeldWatch {
    /// Earnings are announced this many days ahead.
    public static let earningsLeadDays = 7.0

    /// The alerts for one name, and the state to remember. Changes need an earlier state to compare against, so the
    /// first look only sets the baseline. Earnings are time-based, so they're announced on the first look too.
    /// A missing reading (nil) keeps the earlier one, so a gap in the data doesn't look like a change.
    public static func evaluate(symbol: String, previous: HeldState?, altmanZone: AltmanZone?, inTopThird: Bool?,
                                nextEarnings: Date?, now: Date) -> (alerts: [HeldAlert], state: HeldState) {
        var alerts: [HeldAlert] = []
        let zone = altmanZone?.rawValue ?? previous?.altmanZone
        let top = inTopThird ?? previous?.inTopThird
        var announced = previous?.announcedEarningsDay

        if let previous {
            if altmanZone == .distress, previous.altmanZone != AltmanZone.distress.rawValue {
                alerts.append(HeldAlert(symbol: symbol,
                                        text: "moved into Altman's distress zone. That's a prompt to look at the balance sheet, not a forecast."))
            }
            if previous.inTopThird == true, inTopThird == false {
                alerts.append(HeldAlert(symbol: symbol,
                                        text: "dropped out of the top third of the Magic Formula ranking."))
            }
        }

        if let earnings = nextEarnings {
            let secondsAhead = earnings.timeIntervalSince(now)
            let day = Int(earnings.timeIntervalSince1970 / 86_400)
            let isSoon = secondsAhead > 0 && secondsAhead <= earningsLeadDays * 86_400
            if isSoon, announced != day {
                alerts.append(HeldAlert(symbol: symbol,
                                        text: "reports earnings on \(Fmt.date(earnings)), within the next \(Int(earningsLeadDays)) days."))
                announced = day
            }
        }

        return (alerts, HeldState(altmanZone: zone, inTopThird: top, announcedEarningsDay: announced))
    }
}
