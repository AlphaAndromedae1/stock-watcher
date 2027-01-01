import Foundation

/// One holding for the dividend calendar.
public struct DividendPosition: Equatable, Sendable {
    public let symbol: String
    public let shares: Double
    public let marketValueCAD: Double
    /// Annual dividend per share, in the listing currency.
    public let dividendRate: Double?
    /// Dividend yield as a fraction of the price.
    public let dividendYield: Double?
    public let exDividendDate: Date?
    /// The listing currency, such as "CAD" or "USD".
    public let currency: String
    /// CAD per one unit of the listing currency today.
    public let fxToCAD: Double
    /// The holding's own account, when the user has set one. Nil uses the account the caller passes.
    public let account: TaxAccount?
    /// These three decide whose tax is withheld. See `QuantMetrics.payer`.
    public let isFund: Bool
    public let markedForeign: Bool?
    public let country: String?

    public init(symbol: String, shares: Double, marketValueCAD: Double, dividendRate: Double?,
                dividendYield: Double?, exDividendDate: Date?, currency: String, fxToCAD: Double,
                account: TaxAccount? = nil, isFund: Bool = false, markedForeign: Bool? = nil, country: String? = nil) {
        self.symbol = symbol
        self.shares = shares
        self.marketValueCAD = marketValueCAD
        self.dividendRate = dividendRate
        self.dividendYield = dividendYield
        self.exDividendDate = exDividendDate
        self.currency = currency
        self.fxToCAD = fxToCAD
        self.account = account
        self.isFund = isFund
        self.markedForeign = markedForeign
        self.country = country
    }
}

/// A holding's expected dividends for a year, in CAD, before and after withholding.
public struct DividendLine: Equatable, Sendable {
    public let symbol: String
    public let annualGrossCAD: Double
    /// Tax withheld before the dividend reaches the account.
    public let withholdingCAD: Double
    /// The withheld part that can usually be claimed back as a foreign tax credit.
    public let creditableCAD: Double
    public let nextExDividend: Date?
    public let withholdingNote: String
    /// True when tax may be withheld at a rate the app doesn't know, so none is counted.
    public let withholdingUnknown: Bool

    public var annualNetCAD: Double { annualGrossCAD - withholdingCAD }
}

public struct DividendSummary: Equatable, Sendable {
    /// Upcoming ex-dates soonest first, then past ones, then holdings without a date.
    public let lines: [DividendLine]

    public var totalGrossCAD: Double { lines.reduce(0) { $0 + $1.annualGrossCAD } }
    public var totalWithholdingCAD: Double { lines.reduce(0) { $0 + $1.withholdingCAD } }
    public var totalCreditableCAD: Double { lines.reduce(0) { $0 + $1.creditableCAD } }
    public var totalNetCAD: Double { totalGrossCAD - totalWithholdingCAD }

    /// Names the holdings whose foreign tax is missing from the totals. Nil when there are none.
    public var missingTaxNote: String? {
        let symbols = Set(lines.filter(\.withholdingUnknown).map(\.symbol)).sorted()
        return symbols.isEmpty ? nil : "Foreign tax isn't included for \(symbols.joined(separator: ", "))."
    }
}

public enum DividendCalendar {
    /// Expected annual dividends. Gross comes from the annual rate per share, or from the yield when no rate
    /// is available. Withholding uses the same rules as the stock screen's tax notes, for the holding's own
    /// account, or the caller's account when the holding has none. The app passes the Settings account.
    public static func summarize(_ positions: [DividendPosition], account: TaxAccount, now: Date = Date()) -> DividendSummary {
        let today = tsxCalendar.startOfDay(for: now)
        // Upcoming ex-dates sort first, then past ones, then holdings with no date.
        let rank: (Date?) -> Int = { date in
            guard let date else { return 2 }
            return date < today ? 1 : 0
        }
        let lines = positions.map { position -> DividendLine in
            let gross: Double
            if let rate = position.dividendRate, rate > 0 {
                gross = position.shares * rate * position.fxToCAD
            } else if let annualYield = position.dividendYield, annualYield > 0 {
                gross = position.marketValueCAD * annualYield
            } else {
                gross = 0
            }

            let effectiveAccount = position.account ?? account
            let note = QuantMetrics.withholding(symbol: position.symbol,
                                                dividendYield: position.dividendYield, account: effectiveAccount,
                                                isFund: position.isFund, markedForeign: position.markedForeign,
                                                country: position.country)
            // A rate only applies where the note says tax is withheld. Unknown rules count as zero.
            let rate = note?.withheld == true ? QuantMetrics.usWithholdingRate : 0
            return DividendLine(symbol: position.symbol, annualGrossCAD: gross,
                                withholdingCAD: gross * rate,
                                creditableCAD: (note?.drag ?? 0) > 0 ? 0 : gross * rate,
                                nextExDividend: position.exDividendDate,
                                withholdingNote: note?.text ?? "No withholding note for this listing.",
                                withholdingUnknown: note != nil && note?.drag == nil)
        }
        .sorted { a, b in
            let rankA = rank(a.nextExDividend)
            let rankB = rank(b.nextExDividend)
            if rankA != rankB { return rankA < rankB }
            if let x = a.nextExDividend, let y = b.nextExDividend, x != y { return x < y }
            return a.symbol < b.symbol
        }
        return DividendSummary(lines: lines)
    }

    /// Calendar in the TSX's time zone, so ex-dates land on the same day the user sees them.
    private static var tsxCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = SessionGuard.zone
        return calendar
    }

    /// "Next" while the ex-date is still ahead, "Last" once it has passed. Yahoo often lists the most recent past date.
    public static func exDividendText(_ exDate: Date, now: Date) -> String {
        let past = exDate < tsxCalendar.startOfDay(for: now)
        return "\(past ? "Last" : "Next") ex-dividend \(Fmt.date(exDate))"
    }

    /// The last trading day to buy and still receive this ex-date's dividend. Under T+1 settlement the ex-date is
    /// the record date, so the trading day before it counts. Nil once that day has passed.
    public static func lastDayToBuy(symbol: String, exDate: Date, now: Date) -> Date? {
        let calendar = tsxCalendar
        guard var day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: exDate)) else { return nil }
        while !MarketHours.isTradingDay(day, us: Listing.isUS(symbol)) {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
            day = previous
        }
        return day >= calendar.startOfDay(for: now) ? day : nil
    }
}
