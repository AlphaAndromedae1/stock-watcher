import Foundation

/// Why a holding and the trade log don't agree for one stock in one account.
public enum ReconciliationKind: Equatable, Sendable {
    /// The holding shows shares, but the log has no trades for this stock in this account. An opening trade is missing.
    case noTrades
    /// The log holds shares in this account, but no holding row exists.
    case noHolding
    /// The holding and the log both show shares, and they differ.
    case sharesDiffer
    /// The log sells more than it bought in this account. A trade is probably mistyped or missing.
    case tradesOversold
    /// The holding has no account, so it can't be matched to the log.
    case accountNotSet
}

/// One mismatch between the holdings and the trade log.
public struct ReconciliationItem: Equatable, Sendable, Identifiable {
    public let symbol: String
    /// The account the mismatch is in. Nil for a holding with no account set.
    public let account: TaxAccount?
    public let holdingShares: Double
    /// Net shares from the log: bought less sold, in this account.
    public let logShares: Double
    public let kind: ReconciliationKind

    public var id: String { "\(symbol)|\(account?.rawValue ?? "unset")" }

    public init(symbol: String, account: TaxAccount?, holdingShares: Double, logShares: Double,
                kind: ReconciliationKind) {
        self.symbol = symbol
        self.account = account
        self.holdingShares = holdingShares
        self.logShares = logShares
        self.kind = kind
    }
}

/// A trade to add by hand that would close a gap in the log, prefilled for the user to check. Nothing is saved from
/// here. The date is a placeholder, so the user must replace it with the real purchase date.
public struct TradeDraft: Equatable, Sendable, Identifiable {
    public let symbol: String
    public let account: TaxAccount
    /// Shares to prefill. Nil when the user has to enter them.
    public let shares: Double?
    /// Price per share in the listing currency. Nil when the user has to enter it.
    public let price: Double?
    /// A placeholder: the day before the earliest logged trade for this stock, or 1 January this year with no trades.
    public let date: Date
    /// CAD for a Canadian listing (.TO or .V), otherwise USD. The exchange rate is left for the user when USD.
    public let currency: String

    public var id: String { "\(symbol)|\(account.rawValue)" }

    public init(symbol: String, account: TaxAccount, shares: Double?, price: Double?, date: Date, currency: String) {
        self.symbol = symbol
        self.account = account
        self.shares = shares
        self.price = price
        self.date = date
        self.currency = currency
    }
}

/// Compares the holdings with the trade log, one account at a time. Nothing here changes either record. The
/// caller decides what to do with each mismatch, and the user confirms every change.
public enum Reconciliation {
    private static let tolerance = 1e-6

    public static func compare(holdings: [Holding], trades: [TradeRecord]) -> [ReconciliationItem] {
        var items: [ReconciliationItem] = []

        // A holding with no account could belong to any account in the log, so its stock isn't compared account by
        // account until the account is set. Only the accountNotSet item, and an oversold log, are reported for it.
        let unsetSymbols = Set(holdings.filter { $0.account == nil }.map { $0.symbol })
        for row in holdings where row.account == nil {
            items.append(ReconciliationItem(symbol: row.symbol, account: nil, holdingShares: row.shares,
                                            logShares: 0, kind: .accountNotSet))
        }

        // Every (symbol, account) that appears in either record is compared.
        var keys = Set<String>()
        var pairs: [(symbol: String, account: TaxAccount)] = []
        for row in holdings {
            if let account = row.account, keys.insert("\(row.symbol)|\(account.rawValue)").inserted {
                pairs.append((row.symbol, account))
            }
        }
        // A split covers every account and a return of capital moves no shares, so neither opens a pair of its own.
        for trade in trades where trade.actionRaw == nil {
            if keys.insert("\(trade.symbol)|\(trade.account.rawValue)").inserted {
                pairs.append((trade.symbol, trade.account))
            }
        }

        for pair in pairs.sorted(by: { ($0.symbol, $0.account.rawValue) < ($1.symbol, $1.account.rawValue) }) {
            let holding = holdings.filter { $0.symbol == pair.symbol && $0.account == pair.account }
                .reduce(0) { $0 + $1.shares }
            let log = netShares(symbol: pair.symbol, account: pair.account, trades: trades)
            let logged = trades.contains { $0.actionRaw == nil && $0.symbol == pair.symbol && $0.account == pair.account }

            let kind: ReconciliationKind?
            if sellsBeforeBuying(symbol: pair.symbol, account: pair.account, trades: trades) {
                kind = .tradesOversold
            } else if unsetSymbols.contains(pair.symbol) {
                kind = nil
            } else if holding > tolerance, !logged {
                kind = .noTrades
            } else if holding <= tolerance, log > tolerance {
                kind = .noHolding
            } else if abs(holding - log) > tolerance {
                kind = .sharesDiffer
            } else {
                kind = nil
            }
            if let kind {
                items.append(ReconciliationItem(symbol: pair.symbol, account: pair.account,
                                                holdingShares: holding, logShares: log, kind: kind))
            }
        }
        return items
    }

    /// The trade that would close a gap in the log. Only two kinds have one: a holding with no trades (add the opening
    /// trade), and a holding with more shares than the log (add the missing shares). For the other kinds, updating the
    /// holding is the fix, or the log needs checking by hand.
    public static func draft(for item: ReconciliationItem, holdings: [Holding], trades: [TradeRecord],
                             now: Date) -> TradeDraft? {
        guard let account = item.account else { return nil }
        let currency = listingCurrency(symbol: item.symbol)
        let date = placeholderDate(symbol: item.symbol, account: account, trades: trades, now: now)

        switch item.kind {
        case .noTrades:
            let rows = holdings.filter { $0.symbol == item.symbol && $0.account == account }
            let cost: Double? = item.holdingShares > tolerance ? rows.reduce(0) { $0 + $1.cost } / item.holdingShares : nil
            return TradeDraft(symbol: item.symbol, account: account, shares: item.holdingShares, price: cost,
                              date: date, currency: currency)
        case .sharesDiffer where item.holdingShares - item.logShares > tolerance:
            // The holding's average cost isn't the price of the missing shares, so the price is left blank.
            return TradeDraft(symbol: item.symbol, account: account, shares: item.holdingShares - item.logShares,
                              price: nil, date: date, currency: currency)
        default:
            return nil
        }
    }

    /// The day before the earliest logged trade for this stock in this account, or in any account. With no trades at
    /// all, 1 January of this year. Whatever it is, the user replaces it with the real date.
    static func placeholderDate(symbol: String, account: TaxAccount, trades: [TradeRecord], now: Date) -> Date {
        let inAccount = trades.filter { $0.symbol == symbol && $0.account == account }.map(\.date)
        let anyAccount = trades.filter { $0.symbol == symbol }.map(\.date)
        if let first = inAccount.min() ?? anyAccount.min() {
            return first.addingTimeInterval(-86_400)
        }
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
    }

    /// CAD for a Canadian listing, otherwise USD, since the rest of the app's U.S. names are in USD.
    static func listingCurrency(symbol: String) -> String {
        Listing.isCanadian(symbol) ? "CAD" : "USD"
    }

    /// True when, in date order, the log sells shares that haven't been bought yet at that point. A sale that comes
    /// before its purchase gives the right net total but a wrong ledger, so it's flagged too. A same-day buy covers a sale.
    private static func sellsBeforeBuying(symbol: String, account: TaxAccount, trades: [TradeRecord]) -> Bool {
        var balance = 0.0
        for trade in history(symbol: symbol, account: account, trades: trades) {
            balance = sharesAfter(trade, balance)
            if balance < -tolerance { return true }
        }
        return false
    }

    /// One stock's records in one account, in order. Splits apply to every account.
    private static func history(symbol: String, account: TaxAccount, trades: [TradeRecord]) -> [TradeRecord] {
        TradeLedger.ordered(trades.filter { $0.symbol == symbol && ($0.account == account || $0.action == .split) })
    }

    private static func sharesAfter(_ trade: TradeRecord, _ shares: Double) -> Double {
        switch trade.action {
        case .split: return shares * trade.shares
        case .returnOfCapital: return shares
        case nil: return shares + (trade.isBuy ? trade.shares : -trade.shares)
        }
    }

    /// Shares bought less shares sold for one stock in one account, adjusted for splits.
    public static func netShares(symbol: String, account: TaxAccount, trades: [TradeRecord]) -> Double {
        history(symbol: symbol, account: account, trades: trades).reduce(0) { sharesAfter($1, $0) }
    }

    /// The average cost per share in the listing currency, for one stock in one account. Sales leave the average
    /// unchanged, as average-cost accounting does. Buy fees are added, converted from CAD, so the average matches the
    /// ACB per share. Nil when nothing is held.
    public static func averageCost(symbol: String, account: TaxAccount, trades: [TradeRecord]) -> Double? {
        var shares = 0.0
        var cost = 0.0
        for trade in history(symbol: symbol, account: account, trades: trades) {
            if trade.action != nil {
                // The holding keeps what was paid, so a return of capital changes only the tax cost.
                shares = sharesAfter(trade, shares)
            } else if trade.isBuy {
                shares += trade.shares
                let fee = trade.fxToCAD > 0 ? trade.feesCAD / trade.fxToCAD : 0
                cost += trade.shares * trade.price + fee
            } else {
                let sold = min(trade.shares, shares)
                if shares > 0 { cost -= cost * (sold / shares) }
                shares -= sold
            }
        }
        return shares > tolerance ? cost / shares : nil
    }
}
