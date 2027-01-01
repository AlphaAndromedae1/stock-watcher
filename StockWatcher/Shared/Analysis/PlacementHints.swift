import Foundation

/// A placement note for one holding: where it's held, and what that means for its dividends.
public struct PlacementHint: Equatable, Sendable, Identifiable {
    public let symbol: String
    /// True when the placement costs money that can't be recovered, so it's worth a look.
    public let review: Bool
    public let text: String

    public var id: String { symbol }

    public init(symbol: String, review: Bool, text: String) {
        self.symbol = symbol
        self.review = review
        self.text = text
    }
}

public enum PlacementHints {
    /// A note for one holding, or nil when it has no dividend yield to withhold on. A Canadian payer gets a note
    /// saying nothing is withheld. The withholding rules are the same as the stock screen's tax notes.
    public static func hint(symbol: String, account: TaxAccount?, dividendYield: Double?,
                            marketValueCAD: Double, canadianCompany: Bool = false) -> PlacementHint? {
        // A plain ticker is a U.S. listing, as in QuantMetrics.withholding.
        let isUSListing = Listing.isUS(symbol) && !canadianCompany

        guard let account else {
            guard isUSListing, (dividendYield ?? 0) > 0 else { return nil }
            return PlacementHint(symbol: symbol, review: false,
                                 text: "Set this holding's account to see the withholding note for its U.S. dividends.")
        }

        guard let note = QuantMetrics.withholding(symbol: symbol, dividendYield: dividendYield, account: account,
                                                  canadianCompany: canadianCompany) else {
            return nil
        }
        let drag = note.drag ?? 0
        // Only a TFSA loses withholding for good. In an RRSP it's generally exempt, and in a non-registered
        // account it's recoverable through the foreign tax credit.
        let review = account == .tfsa && drag > 0
        var text = note.text
        if review {
            let yearly = marketValueCAD * drag
            text += " About \(Fmt.number(yearly, decimals: 0)) CAD a year on this holding (estimate)."
        }
        return PlacementHint(symbol: symbol, review: review, text: text)
    }
}
