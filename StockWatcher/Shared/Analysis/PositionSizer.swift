import Foundation

public struct PositionSizeResult: Sendable, Equatable {
    public let shares: Int
    public let dollarRisk: Double
    public let positionValue: Double
    public let rewardRisk: Double?
    public let note: String?
}

/// Risk-based position sizing (long/buy only). Shares = floor of the smallest of:
/// max-loss ÷ risk-per-share, position cap, and available cash.
/// Adapted (re-implemented in Swift) from the MIT day-trader-skill sizer.
public enum PositionSizer {
    public static func size(account: Double,
                            maxRiskUSD: Double,
                            entry: Double,
                            stop: Double,
                            target: Double? = nil,
                            maxPositionPct: Double = 0.75) -> PositionSizeResult {
        guard account > 0, account.isFinite, entry > 0, entry.isFinite, maxRiskUSD > 0, maxRiskUSD.isFinite else {
            return PositionSizeResult(shares: 0, dollarRisk: 0, positionValue: 0,
                                      rewardRisk: nil, note: "Enter an account size, an entry price and a max risk above zero.")
        }
        let riskPerShare = entry - stop
        guard stop > 0, riskPerShare > 0 else {
            return PositionSizeResult(shares: 0, dollarRisk: 0, positionValue: 0,
                                      rewardRisk: nil, note: "Stop must be a price below the entry.")
        }
        let byRisk = maxRiskUSD / riskPerShare
        let byCap = account * maxPositionPct / entry
        let byCash = account / entry
        // shortcut: capped at a trillion shares so an absurd account size can't overflow Int, which would trap.
        let shares = Int(Swift.min(byRisk, byCap, byCash, 1e12).rounded(.down))
        let dollarRisk = Double(shares) * riskPerShare
        let positionValue = Double(shares) * entry
        let rr: Double? = target.map { ($0 - entry) / riskPerShare }
        // The same line the Portfolio screen flags, so the two can't disagree.
        let share = positionValue / account
        let note: String? = shares <= 0 ? "The stop is too far for your max risk — size would be 0."
            : share > PortfolioRisk.positionThreshold
            ? "This is \(Fmt.percentFromFraction(share, decimals: 0)) of your account. The Portfolio screen flags any stock above \(Fmt.percentFromFraction(PortfolioRisk.positionThreshold, decimals: 0))."
            : nil
        return PositionSizeResult(shares: shares, dollarRisk: dollarRisk,
                                  positionValue: positionValue, rewardRisk: rr, note: note)
    }
}
