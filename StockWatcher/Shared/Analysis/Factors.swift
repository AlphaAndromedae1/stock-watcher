import Foundation

/// Factor measures for the latest fiscal year. Each is a plain ratio computed from data the app
/// already fetches. Informational only, and never part of the Stock Watcher Score.
public struct FactorProfile: Equatable, Sendable {
    /// Book equity ÷ market value. Higher means cheaper (the value factor).
    public let bookToMarket: Double?
    /// Gross profit ÷ total assets (Novy-Marx). Higher means more profit per dollar of assets.
    public let grossProfitability: Double?
    /// (Net income − operating cash flow) ÷ average total assets (Sloan). Lower means earnings
    /// are better backed by cash.
    public let accruals: Double?
    public let latestYear: String

    public init(bookToMarket: Double?, grossProfitability: Double?, accruals: Double?, latestYear: String) {
        self.bookToMarket = bookToMarket
        self.grossProfitability = grossProfitability
        self.accruals = accruals
        self.latestYear = latestYear
    }
}

public enum Factors {
    /// Book equity over market value. Nil unless the market value is positive.
    public static func bookToMarket(equity: Double?, marketCap: Double?) -> Double? {
        guard let equity, let marketCap, marketCap > 0 else { return nil }
        return equity / marketCap
    }

    /// Gross profit over total assets. Nil unless total assets are positive.
    public static func grossProfitability(grossProfit: Double?, totalAssets: Double?) -> Double? {
        guard let grossProfit, let totalAssets, totalAssets > 0 else { return nil }
        return grossProfit / totalAssets
    }

    /// (Net income − operating cash flow) over average total assets. Needs two years of assets.
    public static func accruals(netIncome: Double?, operatingCashFlow: Double?,
                                totalAssets: Double?, priorTotalAssets: Double?) -> Double? {
        guard let netIncome, let operatingCashFlow, let totalAssets, let priorTotalAssets else { return nil }
        let average = (totalAssets + priorTotalAssets) / 2
        guard average > 0 else { return nil }
        return (netIncome - operatingCashFlow) / average
    }
}
