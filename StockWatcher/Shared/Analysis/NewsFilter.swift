import Foundation

/// Picks the headlines to show. Yahoo's feed isn't always in date order, and it mixes in other companies (Rayonier
/// under RY.TO), so headlines are sorted by date and kept only when they name the company.
public enum NewsFilter {
    /// Names the press uses that can't be worked out from the catalog name.
    private static let nicknames: [String: [String]] = [
        "RY.TO": ["RBC", "Royal Bank", "RY"], "TD.TO": ["TD", "Toronto-Dominion"], "BNS.TO": ["Scotiabank", "Scotia"],
        "BMO.TO": ["BMO"], "CM.TO": ["CIBC"], "NA.TO": ["National Bank"], "SLF.TO": ["Sun Life"],
        "GWO.TO": ["Great-West", "Canada Life"], "TRP.TO": ["TC Energy"], "CNQ.TO": ["Canadian Natural"],
        "OTEX.TO": ["OpenText"], "GIB-A.TO": ["CGI"], "CNR.TO": ["CN", "CNI", "Canadian National"],
        "CP.TO": ["CPKC", "Canadian Pacific"], "TFII.TO": ["TFI"], "WSP.TO": ["WSP"], "BCE.TO": ["BCE", "Bell Canada"],
        "T.TO": ["TELUS"], "ATD.TO": ["Couche-Tard"], "MRU.TO": ["Metro Inc"], "QSR.TO": ["Restaurant Brands"],
        "X.TO": ["TMX"], "CAR-UN.TO": ["CAPREIT", "Canadian Apartment"]
    ]

    /// First words too common to stand for a company on their own, so the whole name is matched instead.
    private static let commonWords: Set<String> = [
        "AIR", "AMERICAN", "BANK", "CANADIAN", "CONSTELLATION", "FIRST", "GENERAL", "GEORGE", "GLOBAL", "GRANITE",
        "GREAT", "HYDRO", "IMPERIAL", "INTACT", "INTERNATIONAL", "KNIGHT", "LUNDIN", "NATIONAL", "NORTH", "OPEN",
        "RESTAURANT", "ROYAL", "SUN", "THE", "TORONTO", "UNITED", "WASTE", "WESTERN"
    ]
    private static let suffixes: Set<String> = [
        "INC", "LTD", "LIMITED", "CORP", "CORPORATION", "COMPANY", "CO", "PLC", "CLASS", "A", "B", "GROUP", "HOLDINGS", "REIT"
    ]

    /// The newest headlines that name the company, newest first. With no usable company name, nothing is filtered out.
    /// shortcut: a bank's own analysts get through ("Scotiabank sees X as mispriced"). Filter those if they crowd the list.
    public static func pick(_ items: [NewsItem], symbol: String, name: String?, limit: Int = 8) -> [NewsItem] {
        let newestFirst = items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        let names = companyNames(symbol: symbol, name: name)
        guard !names.isEmpty else { return Array(newestFirst.prefix(limit)) }
        return Array(newestFirst.filter { mentions($0.title, symbol: symbol, names: names) }.prefix(limit))
    }

    static func companyNames(symbol: String, name: String?) -> [String] {
        var out = nicknames[symbol.uppercased()] ?? []
        guard let name, name.caseInsensitiveCompare(symbol) != .orderedSame else { return out }
        var words = name.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) }
        while words.count > 1, let last = words.last, suffixes.contains(last.uppercased()) { words.removeLast() }
        guard let first = words.first, !first.isEmpty else { return out }
        let standsAlone = first.count >= 4 && !commonWords.contains(first.uppercased())
        out.append(standsAlone ? first : words.joined(separator: " "))
        return out
    }

    private static func mentions(_ title: String, symbol: String, names: [String]) -> Bool {
        // Names of up to four letters keep their capitals, so "CN" can't match inside ordinary words.
        for name in names where matches(title, NSRegularExpression.escapedPattern(for: name), anyCase: name.count > 4) {
            return true
        }
        // "TSX:T" or "(FTS)". One letter in brackets is left out, since "(T)" is AT&T.
        let base = String(symbol.uppercased().split(separator: ".").first ?? "")
        let ticker = NSRegularExpression.escapedPattern(for: base).replacingOccurrences(of: "-", with: "[-.]")
        let canadian = symbol.contains(".")
        if matches(title, (canadian ? "TSXV?" : "(NYSE|NASDAQ|Nasdaq)") + ":\\s?" + ticker, anyCase: false) { return true }
        return base.count > 1 && title.range(of: "\\(\(ticker)\\)", options: .regularExpression) != nil
    }

    private static func matches(_ title: String, _ pattern: String, anyCase: Bool) -> Bool {
        title.range(of: "(?<![A-Za-z0-9])\(pattern)(?![A-Za-z0-9])",
                    options: anyCase ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil
    }
}
