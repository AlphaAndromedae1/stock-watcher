import Foundation

/// Cash-based yields for the latest fiscal year. They use cash flow and share data, so they
/// don't depend on how EBIT is defined. Informational only, and never part of the Stock Watcher Score.
public struct CashYields: Equatable, Sendable {
    /// Price × diluted shares, in the price currency.
    public let marketCap: Double
    public let freeCashFlow: Double?
    /// Free cash flow ÷ market cap.
    public let freeCashFlowYield: Double?
    /// Dividends paid, as a positive amount.
    public let dividends: Double
    /// Gross share repurchases, as a positive amount.
    public let buybacks: Double
    /// (Dividends + repurchases) ÷ market cap. Gross buybacks, not net of issuance.
    public let shareholderYield: Double
    public let latestYear: String
    /// The price currency that the amounts are expressed in.
    public let currency: String?

    public init(marketCap: Double, freeCashFlow: Double?, freeCashFlowYield: Double?,
                dividends: Double, buybacks: Double, shareholderYield: Double,
                latestYear: String, currency: String?) {
        self.marketCap = marketCap
        self.freeCashFlow = freeCashFlow
        self.freeCashFlowYield = freeCashFlowYield
        self.dividends = dividends
        self.buybacks = buybacks
        self.shareholderYield = shareholderYield
        self.latestYear = latestYear
        self.currency = currency
    }
}

public enum CashYieldCalculator {
    /// Yahoo reports cash paid out as negative numbers, so amounts are taken as absolute values.
    /// A missing dividend or buyback line is read as none (Shopify reports no dividends, for
    /// example). Returns nil when there's no price or share count to size the company with.
    public static func compute(price: Double?, dilutedShares: Double?, freeCashFlow: Double?,
                               dividendsPaid: Double?, buybacks: Double?, latestYear: String,
                               currency: String?) -> CashYields? {
        guard let price, price > 0 else { return nil }
        guard let shares = dilutedShares, shares > 0 else { return nil }

        let marketCap = price * shares
        let dividends = abs(dividendsPaid ?? 0)
        let repurchased = abs(buybacks ?? 0)
        let fcfYield = freeCashFlow.map { $0 / marketCap }
        let shareholderYield = (dividends + repurchased) / marketCap

        return CashYields(marketCap: marketCap, freeCashFlow: freeCashFlow, freeCashFlowYield: fcfYield,
                          dividends: dividends, buybacks: repurchased, shareholderYield: shareholderYield,
                          latestYear: latestYear, currency: currency)
    }
}
