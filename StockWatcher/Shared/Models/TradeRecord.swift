import Foundation

/// A change to a position that isn't a trade.
public enum PositionAction: String, Codable, Sendable {
    /// `shares` holds the number of new shares for each old one. It applies to the stock in every account.
    case split
    /// `price` holds the total amount in CAD. It lowers the cost of the non-registered shares.
    case returnOfCapital
}

/// Which market a ticker trades on, from its Yahoo suffix.
public enum Listing {
    public static func isCanadian(_ symbol: String) -> Bool {
        [".TO", ".V", ".NE", ".CN"].contains { symbol.uppercased().hasSuffix($0) }
    }
    /// A ticker with no suffix is a U.S. listing.
    public static func isUS(_ symbol: String) -> Bool { !symbol.contains(".") }
}

/// One buy or sell the user recorded by hand, or a split or return of capital. Prices are in the listing currency, and
/// the exchange rate to CAD the user entered is kept with it, so the adjusted cost base (ACB) can be kept in CAD.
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
    /// CAD per one unit of the listing currency, as entered. The form asks for the settlement date's rate. 1 for CAD.
    public let fxToCAD: Double
    /// Commission and fees, in CAD.
    public let feesCAD: Double
    /// The account the trade was made in: the `TaxAccount` raw value.
    public let accountRaw: String
    /// The setup the trade was made under, for the decision record. Nil when none was given.
    public let setup: String?
    /// The `PositionAction` raw value. Nil for a buy or sell, which is every record saved before actions were added.
    public let actionRaw: String?

    public init(id: UUID = UUID(), symbol: String, date: Date, isBuy: Bool, shares: Double, price: Double,
                currency: String, fxToCAD: Double, feesCAD: Double, account: TaxAccount, setup: String?, action: PositionAction? = nil) {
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
        self.actionRaw = action?.rawValue
    }

    public var account: TaxAccount { TaxAccount(rawValue: accountRaw) ?? .nonRegistered }
    /// TFSA and RRSP/RRIF trades don't create ACB, and their losses count toward the superficial-loss rule.
    public var isRegistered: Bool { account != .nonRegistered }
    public var action: PositionAction? { actionRaw.flatMap(PositionAction.init(rawValue:)) }
    /// True only for a real sale. `!isBuy` alone would also match a split or return of capital.
    public var isSell: Bool { !isBuy && actionRaw == nil }

    /// The same record under another ticker, for a stock the user holds under two.
    public func withSymbol(_ other: String) -> TradeRecord {
        other == symbol ? self : TradeRecord(
            id: id, symbol: other, date: date, isBuy: isBuy, shares: shares, price: price, currency: currency,
            fxToCAD: fxToCAD, feesCAD: feesCAD, account: account, setup: setup, action: action)
    }

    /// A listing outside CAD, which counts toward foreign property for Form T1135.
    public var isForeign: Bool { currency != "CAD" }
}
