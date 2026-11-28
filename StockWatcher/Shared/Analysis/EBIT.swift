import Foundation

/// EBIT for the screens that need it, used by both the Magic Formula and Altman's Z″.
public struct EBITEstimate: Equatable, Sendable {
    public let ebit: Double
    /// True when a reported interest figure was missing, so EBIT rests partly on the net interest figure.
    public let estimated: Bool

    public init(ebit: Double, estimated: Bool) {
        self.ebit = ebit
        self.estimated = estimated
    }
}

public enum EBIT {
    /// EBIT is pre-tax income plus interest expense, less interest income. Interest income is removed for
    /// every name, so a company's cash income doesn't lift its ranking. Where a reported figure is missing, the
    /// net non-operating interest figure (income less expense) fills the gap, and the result is flagged.
    ///
    /// - Parameters:
    ///   - interestExpense: reported interest expense. `interestExpenseNonOperating` stands in for the same year.
    ///   - interestIncome: reported interest income.
    ///   - netNonOperatingInterest: reported net interest, income less expense. Negative when expense is larger.
    /// - Returns: nil when pre-tax income is missing, or when the figures can't remove interest income.
    public static func estimate(pretax: Double?, interestExpense: Double?,
                                interestExpenseNonOperating: Double?, interestIncome: Double?,
                                netNonOperatingInterest: Double?) -> EBITEstimate? {
        guard let pretax else { return nil }

        if let expense = interestExpense ?? interestExpenseNonOperating {
            if let income = interestIncome {
                return EBITEstimate(ebit: pretax + expense - income, estimated: false)
            }
            // Income isn't reported. Net is income less expense, so income = net + expense, and
            // pre-tax + expense − income reduces to pre-tax − net.
            guard let net = netNonOperatingInterest else { return nil }
            return EBITEstimate(ebit: pretax - net, estimated: true)
        }

        // Expense isn't reported, so it's taken as nothing. Income is removed directly when it's reported.
        if let income = interestIncome {
            return EBITEstimate(ebit: pretax - income, estimated: true)
        }
        // Neither reported. Net income is at least zero, so removing it from pre-tax income is an estimate.
        guard let net = netNonOperatingInterest, net >= 0 else { return nil }
        return EBITEstimate(ebit: pretax - net, estimated: true)
    }
}
