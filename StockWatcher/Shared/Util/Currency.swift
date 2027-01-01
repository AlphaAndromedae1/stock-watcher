import Foundation

/// Currency conversion shared by the Magic Formula and the cash yields. A company's statements
/// can report in a different currency from the one its shares trade in (for example, U.S.-dollar
/// reporters listed in Toronto), so amounts have to be converted before they're compared with a
/// price. Only the USD/CAD pair is converted; any other pair is reported as unsupported.
public enum Currency {
    /// The multiplier that turns an amount in `statement` currency into `quote` currency, and
    /// whether that conversion is supported. `usdToCad` is Canadian dollars per U.S. dollar.
    public static func conversion(from statement: String?, to quote: String?,
                                  usdToCad: Double?) -> (factor: Double, converted: Bool) {
        guard let statement, let quote, statement != quote else {
            return (1, false)
        }
        if statement == "USD", quote == "CAD", let rate = usdToCad, rate > 0 {
            return (rate, true)
        }
        if statement == "CAD", quote == "USD", let rate = usdToCad, rate > 0 {
            return (1 / rate, true)
        }
        return (1, false)
    }

    /// CAD per one unit of a listing currency, or nil when it's missing or can't be converted.
    public static func toCAD(_ currency: String?, usdToCad: Double?) -> Double? {
        let code = currency?.uppercased() ?? ""
        if code == "CAD" { return 1 }
        guard !code.isEmpty else { return nil }
        let result = conversion(from: code, to: "CAD", usdToCad: usdToCad)
        return result.converted ? result.factor : nil
    }
}
