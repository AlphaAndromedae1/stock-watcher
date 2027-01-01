import Foundation

/// The trading pattern in one account over the last year, set against the CRA's business-income factors. This is
/// a pattern to review, not a verdict. Whether trading is a business depends on all the facts.
public struct AccountPattern: Equatable, Sendable, Identifiable {
    public let account: TaxAccount
    /// Buys and sells in the last 12 months.
    public let trades: Int
    /// Shares sold in the last 12 months, matched to purchases within the same account (first in, first out).
    public let soldShares: Double
    /// Share of those sold shares held under 30 days. Nil when nothing was sold.
    public let shareHeldUnder30Days: Double?
    /// Average days held, weighted by shares. Nil when nothing was sold.
    public let averageDaysHeld: Double?
    /// The points worth reviewing, each with the CRA reference it comes from.
    public let flags: [String]

    public var id: String { account.rawValue }

    public init(account: TaxAccount, trades: Int, soldShares: Double, shareHeldUnder30Days: Double?,
                averageDaysHeld: Double?, flags: [String]) {
        self.account = account
        self.trades = trades
        self.soldShares = soldShares
        self.shareHeldUnder30Days = shareHeldUnder30Days
        self.averageDaysHeld = averageDaysHeld
        self.flags = flags
    }
}

public enum TradingPattern {
    /// The window the pattern covers, in days.
    public static let windowDays = 365.0
    /// Judgment: about two trades a month or more is frequent.
    public static let frequentTradesPerYear = 24
    /// Judgment: a holding period under this many days counts as short.
    public static let shortHoldDays = 30.0
    /// Judgment: when at least this share of sold shares were held short, the flag is raised.
    public static let shortHoldShare = 0.5

    private struct Lot {
        let date: Date
        var shares: Double
    }

    /// One pattern per account that traded in the window. Accounts are matched separately, so a sale in a TFSA is
    /// never matched with a purchase in a non-registered account.
    public static func summarize(trades: [TradeRecord], now: Date) -> [AccountPattern] {
        let windowStart = now.addingTimeInterval(-windowDays * 86_400)
        var patterns: [AccountPattern] = []

        for account in TaxAccount.allCases {
            let mine = TradeLedger.ordered(trades.filter { $0.account == account || $0.action == .split })
            let inWindow = mine.filter { $0.date >= windowStart && $0.actionRaw == nil }
            guard !inWindow.isEmpty else { continue }

            var lots: [String: [Lot]] = [:]
            var soldShares = 0.0
            var shortShares = 0.0
            var weightedDays = 0.0

            for trade in mine {
                if trade.isBuy {
                    lots[trade.symbol, default: []].append(Lot(date: trade.date, shares: trade.shares))
                    continue
                }
                if trade.action == .split {
                    lots[trade.symbol] = lots[trade.symbol]?.map { Lot(date: $0.date, shares: $0.shares * trade.shares) }
                }
                guard trade.isSell else { continue }
                var remaining = trade.shares
                var queue = lots[trade.symbol] ?? []
                while remaining > 1e-9, !queue.isEmpty {
                    var lot = queue[0]
                    let matched = min(remaining, lot.shares)
                    if trade.date >= windowStart {
                        let days = trade.date.timeIntervalSince(lot.date) / 86_400
                        soldShares += matched
                        weightedDays += matched * days
                        if days < shortHoldDays { shortShares += matched }
                    }
                    remaining -= matched
                    lot.shares -= matched
                    if lot.shares > 1e-9 {
                        queue[0] = lot
                    } else {
                        queue.removeFirst()
                    }
                }
                lots[trade.symbol] = queue
            }

            let shortShare = soldShares > 0 ? shortShares / soldShares : nil
            let averageDays = soldShares > 0 ? weightedDays / soldShares : nil
            patterns.append(AccountPattern(
                account: account,
                trades: inWindow.count,
                soldShares: soldShares,
                shareHeldUnder30Days: shortShare,
                averageDaysHeld: averageDays,
                flags: flags(trades: inWindow.count, shortShare: shortShare, account: account)))
        }
        return patterns
    }

    /// The CRA factors this log can't measure, from IT-479R ¶11. They're shown as a checklist for the user to review.
    public static let unmeasuredFactors = [
        "Time spent studying markets and investigating purchases (¶11(e))",
        "Knowledge of securities markets (¶11(c))",
        "Buying on margin or with borrowed money (¶11(f))",
        "Speculative shares, such as penny stocks or non-dividend payers (¶11(h))",
        "Whether trading is part of your ordinary business (¶11(d))",
        "Advertising a willingness to buy securities (¶11(g))"
    ]

    /// The flags are the app's own choice. The CRA sets no number, and IT-479R ¶12 says no single factor decides.
    private static func flags(trades: Int, shortShare: Double?, account: TaxAccount) -> [String] {
        var out: [String] = []
        if trades >= frequentTradesPerYear {
            out.append("The app flags \(frequentTradesPerYear) or more trades in 12 months. The CRA sets no number. Frequency is one factor among several (IT-479R ¶11(a)). Reinvested dividends logged as buys count here too.")
        }
        if let share = shortShare, share >= shortHoldShare {
            out.append("The app flags when half or more of sold shares were held under 30 days. The CRA sets no number. Holding period is one factor among several (IT-479R ¶11(b)).")
        }
        if !out.isEmpty && account == .tfsa {
            out.append("Business income inside a TFSA is taxable, and the tax-free shelter doesn't cover it (folio S3-F10-C1 ¶1.86).")
        }
        if !out.isEmpty && account == .rrsp {
            out.append("Inside an RRSP or RRIF, the CRA says trading qualified investments isn't taxed as business income (folio S3-F10-C1 ¶1.89).")
        }
        return out
    }
}
