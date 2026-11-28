import Foundation

/// EBIT for the screens that need it, used by both the Magic Formula and Altman's Z″.
public struct EBITEstimate: Equatable, Sendable {
    public let ebit: Double
    /// True when interest expense wasn't reported, so EBIT rests on net interest income instead.
    public let estimated: Bool

    public init(ebit: Double, estimated: Bool) {
        self.ebit = ebit
        self.estimated = estimated
    }
}

public enum EBIT {
    /// Pre-tax income plus interest expense. The expense is the reported figure, or the non-operating
    /// interest field for the same year when that's all there is. Only when neither is reported does
    /// the net interest figure stand in. A non-negative net means the company earns more interest than
    /// it pays, so it's income, and removing it from pre-tax income gives EBIT, flagged as an estimate.
    /// Any other case returns nil.
    public static func estimate(pretax: Double?, interestExpense: Double?,
                                interestExpenseNonOperating: Double?,
                                netNonOperatingInterest: Double?) -> EBITEstimate? {
        guard let pretax else { return nil }
        if let interest = interestExpense ?? interestExpenseNonOperating {
            return EBITEstimate(ebit: pretax + interest, estimated: false)
        }
        guard let net = netNonOperatingInterest, net >= 0 else { return nil }
        return EBITEstimate(ebit: pretax - net, estimated: true)
    }
}
