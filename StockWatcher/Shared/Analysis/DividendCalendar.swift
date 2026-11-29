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

    public init(symbol: String, shares: Double, marketValueCAD: Double, dividendRate: Double?,
                dividendYield: Double?, exDividendDate: Date?, currency: String, fxToCAD: Double,
                account: TaxAccount? = nil) {
        self.symbol = symbol
        self.shares = shares
        self.marketValueCAD = marketValueCAD
        self.dividendRate = dividendRate
        self.dividendYield = dividendYield
        self.exDividendDate = exDividendDate
        self.currency = currency
        self.fxToCAD = fxToCAD
        self.account = account
    }
}

/// A holding's expected dividends for a year, in CAD, before and after withholding.
public struct DividendLine: Equatable, Sendable {
    public let symbol: String
    public let annualGrossCAD: Double
    public let withholdingCAD: Double
    public let nextExDividend: Date?
    public let withholdingNote: String

    public var annualNetCAD: Double { annualGrossCAD - withholdingCAD }
}

public struct DividendSummary: Equatable, Sendable {
    /// Holdings by next ex-dividend date, soonest first. Holdings without a date come last.
    public let lines: [DividendLine]

    public var totalGrossCAD: Double { lines.reduce(0) { $0 + $1.annualGrossCAD } }
    public var totalWithholdingCAD: Double { lines.reduce(0) { $0 + $1.withholdingCAD } }
    public var totalNetCAD: Double { totalGrossCAD - totalWithholdingCAD }
}

public enum DividendCalendar {
    /// Expected annual dividends. Gross comes from the annual rate per share, or from the yield when no rate
    /// is available. Withholding uses the same rules as the stock screen's tax notes, for the account the
    /// caller gives. Holdings have no account of their own yet, so the caller passes the Settings account.
    public static func summarize(_ positions: [DividendPosition], account: TaxAccount) -> DividendSummary {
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
                                                dividendYield: position.dividendYield, account: effectiveAccount)
            // A withholding rate only applies where the note says there's a drag. Unknown rules count as zero.
            let rate = (note?.drag ?? 0) > 0 ? QuantMetrics.usWithholdingRate : 0
            return DividendLine(symbol: position.symbol, annualGrossCAD: gross,
                                withholdingCAD: gross * rate,
                                nextExDividend: position.exDividendDate,
                                withholdingNote: note?.text ?? "No withholding note for this listing.")
        }
        .sorted { a, b in
            switch (a.nextExDividend, b.nextExDividend) {
            case let (x?, y?): return x != y ? x < y : a.symbol < b.symbol
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.symbol < b.symbol
            }
        }
        return DividendSummary(lines: lines)
    }
}
