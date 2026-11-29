import Foundation

/// One buy or sell the user recorded by hand. Prices are in the listing currency, and the exchange rate to
/// CAD on the trade date is kept with it, so the adjusted cost base (ACB) can be kept in CAD.
public struct TradeRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let symbol: String
    public let date: Date
    public let isBuy: Bool
    public let shares: Double
    /// Price per share in the listing currency.
    public let price: Double
    /// The listing currency, such as "CAD" or "USD".
    public let currency: String
    /// CAD per one unit of the listing currency on the trade date. 1 for CAD.
    public let fxToCAD: Double
    /// Commission and fees, in CAD.
    public let feesCAD: Double
    /// The account the trade was made in: the `TaxAccount` raw value.
    public let accountRaw: String
    /// The setup the trade was made under, for the decision record. Nil when none was given.
    public let setup: String?

    public init(id: UUID = UUID(), symbol: String, date: Date, isBuy: Bool, shares: Double, price: Double,
                currency: String, fxToCAD: Double, feesCAD: Double, account: TaxAccount, setup: String?) {
        self.id = id
        self.symbol = symbol.uppercased()
        self.date = date
        self.isBuy = isBuy
        self.shares = shares
        self.price = price
        self.currency = currency.uppercased()
        self.fxToCAD = fxToCAD
        self.feesCAD = feesCAD
        self.accountRaw = account.rawValue
        self.setup = setup
    }

    public var account: TaxAccount { TaxAccount(rawValue: accountRaw) ?? .nonRegistered }
    /// TFSA and RRSP/RRIF trades don't create ACB, and their losses count toward the superficial-loss rule.
    public var isRegistered: Bool { account != .nonRegistered }
    /// A listing outside CAD, which counts toward foreign property for Form T1135.
    public var isForeign: Bool { currency != "CAD" }
}
