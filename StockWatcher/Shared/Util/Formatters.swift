import Foundation

/// Reads a number someone typed, in the device's own number format. In English "1,500.25" and "1.5". In a
/// comma-decimal locale, "1 500,25" and "1,5". Spaces are ignored, since a grouping space is never meaningful.
public enum DecimalInput {
    public static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        let grouping = locale.groupingSeparator ?? ","
        var s = String(text.filter { !$0.isWhitespace })
        // Thousands groups are three digits, so "1,5" is refused in an English locale rather than read as 15.
        if grouping != decimal, !grouping.isEmpty {
            let parts = s.components(separatedBy: decimal)
            // A thousands separator can't follow the decimal point, so "1.500,25" in English is refused too.
            if parts.dropFirst().contains(where: { $0.contains(grouping) }) { return nil }
            let whole = parts.first ?? s
            let groups = whole.trimmingCharacters(in: CharacterSet(charactersIn: "+-")).components(separatedBy: grouping)
            if groups.count > 1, groups[0].isEmpty || groups[0].count > 3 || groups.dropFirst().contains(where: { $0.count != 3 }) {
                return nil
            }
        }
        s = s.replacingOccurrences(of: grouping, with: "")
        if decimal != "." { s = s.replacingOccurrences(of: decimal, with: ".") }
        return Double(s)
    }
}

public enum Fmt {
    public static func price(_ v: Double?, currency: String? = nil) -> String {
        guard let v, v.isFinite else { return "—" }
        let s = String(format: "%.2f", v)
        if let c = currency, !c.isEmpty { return "\(s) \(c)" }
        return s
    }

    public static func signedPercent(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        return String(format: "%+.2f%%", v)
    }

    public static func signed(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        return String(format: "%+.2f", v)
    }

    public static func number(_ v: Double?, decimals: Int = 2) -> String {
        guard let v, v.isFinite else { return "—" }
        return String(format: "%.\(decimals)f", v)
    }

    /// Fraction (0.042) -> "4.2%".
    public static func percentFromFraction(_ v: Double?, decimals: Int = 1) -> String {
        guard let v, v.isFinite else { return "—" }
        return String(format: "%.\(decimals)f%%", v * 100)
    }

    /// Large currency figures: 1_250_000_000 -> "1.25B".
    public static func bigNumber(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        let a = abs(v)
        let sign = v < 0 ? "-" : ""
        switch a {
        case 1e12...: return String(format: "%@%.2fT", sign, a / 1e12)
        case 1e9...:  return String(format: "%@%.2fB", sign, a / 1e9)
        case 1e6...:  return String(format: "%@%.2fM", sign, a / 1e6)
        case 1e3...:  return String(format: "%@%.2fK", sign, a / 1e3)
        default:      return String(format: "%@%.0f", sign, a)
        }
    }

    public static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    public static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: date)
    }

    /// An amount of money, e.g. "$1,250.40" or "-$33.23". U.S. dollars read "US$", and any other currency is named after
    /// the amount. Prices per share stay plain, with `price`.
    public static func money(_ v: Double?, currency: String? = "CAD") -> String {
        guard let v, v.isFinite else { return "—" }
        return (v < 0 ? "-" : "") + amount(v, currency: currency)
    }

    /// The same with a plus or minus, e.g. "+$1,250.40".
    public static func signedMoney(_ v: Double?, currency: String? = "CAD") -> String {
        guard let v, v.isFinite else { return "—" }
        return (v < 0 ? "-" : "+") + amount(v, currency: currency)
    }

    private static func amount(_ v: Double, currency: String?) -> String {
        let text = abs(v).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_CA")))
        switch currency?.uppercased() {
        case "CAD": return "$" + text
        case "USD": return "US$" + text
        case let code?: return "\(text) \(code)"
        case nil: return text
        }
    }
}
