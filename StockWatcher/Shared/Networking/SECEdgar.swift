import Foundation

/// Annual figures from the SEC's XBRL company facts, for US companies that file 10-Ks. They replace Yahoo's values for
/// the fields mapped below, on the same fiscal year-end dates, and Yahoo keeps everything else. Funds, non-US listings
/// and any failed request keep Yahoo's figures unchanged.
public enum SECEdgar {
    /// The app's field names, the us-gaap concepts that feed each one in priority order, and the unit. For each
    /// year-end, the first concept that reports a value is used.
    static let mapping: [(key: String, concepts: [String], unit: String)] = [
        ("annualTotalRevenue", ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax", "SalesRevenueNet"], "USD"),
        ("annualGrossProfit", ["GrossProfit"], "USD"),
        ("annualOperatingIncome", ["OperatingIncomeLoss"], "USD"),
        ("annualPretaxIncome", ["IncomeLossFromContinuingOperationsBeforeIncomeTaxesExtraordinaryItemsNoncontrollingInterest",
                                "IncomeLossFromContinuingOperationsBeforeIncomeTaxesMinorityInterestAndIncomeLossFromEquityMethodInvestments"], "USD"),
        ("annualNetIncome", ["NetIncomeLoss", "ProfitLoss"], "USD"),
        ("annualOperatingCashFlow", ["NetCashProvidedByUsedInOperatingActivities"], "USD"),
        ("annualTotalAssets", ["Assets"], "USD"),
        ("annualTotalLiabilitiesNetMinorityInterest", ["Liabilities"], "USD"),
        ("annualCurrentAssets", ["AssetsCurrent"], "USD"),
        ("annualCurrentLiabilities", ["LiabilitiesCurrent"], "USD"),
        ("annualRetainedEarnings", ["RetainedEarningsAccumulatedDeficit"], "USD"),
        ("annualStockholdersEquity", ["StockholdersEquity"], "USD"),
        ("annualNetPPE", ["PropertyPlantAndEquipmentNet"], "USD"),
        ("annualCashCashEquivalentsAndShortTermInvestments", ["CashCashEquivalentsAndShortTermInvestments"], "USD"),
        ("annualDilutedAverageShares", ["WeightedAverageNumberOfDilutedSharesOutstanding"], "shares"),
        ("annualOrdinarySharesNumber", ["CommonStockSharesOutstanding"], "shares")
    ]

    /// SEC data changes only when a filing is made, so a ticker's figures are kept for a week.
    static let cacheTTL: TimeInterval = 7 * 24 * 60 * 60

    /// SEC asks clients to identify themselves in the User-Agent. This is a generic name, with no personal contact.
    static let userAgent = "StockWatcher iOS app"

    /// Annual points by the app's field names, from one company's facts. Nil when none of the mapped fields has a value.
    public static func annualSeries(companyFacts data: Data) -> [String: [AnnualPoint]]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let facts = root["facts"] as? [String: Any],
              let gaap = facts["us-gaap"] as? [String: Any] else { return nil }
        var out: [String: [AnnualPoint]] = [:]
        for field in mapping {
            var chosen: [String: Double] = [:]
            for concept in field.concepts {
                guard let entry = gaap[concept] as? [String: Any],
                      let units = entry["units"] as? [String: Any],
                      let rows = units[field.unit] as? [[String: Any]] else { continue }
                for (end, value) in fiscalYearValues(rows) where chosen[end] == nil {
                    chosen[end] = value
                }
            }
            guard !chosen.isEmpty else { continue }
            let currency = field.unit == "USD" ? "USD" : nil
            out[field.key] = chosen.map { AnnualPoint(asOfDate: $0.key, value: $0.value, currency: currency) }
                .sorted { $0.asOfDate > $1.asOfDate }
        }
        return out.isEmpty ? nil : out
    }

    /// The annual value for each period end in one concept's rows. Only 10-K fiscal-year rows count, and a flow must
    /// cover about a year, which drops the quarters a 10-K also lists. Where filings repeat a period, the latest wins.
    static func fiscalYearValues(_ rows: [[String: Any]]) -> [String: Double] {
        var latest: [String: (filed: String, value: Double)] = [:]
        for row in rows {
            guard let form = row["form"] as? String, form.hasPrefix("10-K"),
                  (row["fp"] as? String) == "FY",
                  let end = row["end"] as? String,
                  let value = row["val"] as? Double else { continue }
            if let start = row["start"] as? String {
                guard let days = dayCount(from: start, to: end), (350...380).contains(days) else { continue }
            }
            let filed = row["filed"] as? String ?? ""
            if latest[end].map({ filed > $0.filed }) ?? true {
                latest[end] = (filed, value)
            }
        }
        return latest.mapValues { $0.value }
    }

    /// Days between two "yyyy-MM-dd" dates, in UTC, so no daylight-saving shift can move a count.
    static func dayCount(from start: String, to end: String) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        func date(_ text: String) -> Date? {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let a = date(start), let b = date(end) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// The ticker-to-CIK map from SEC's company list, with each CIK padded to ten digits.
    static func cikMap(_ data: Data) -> [String: String]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var out: [String: String] = [:]
        for entry in root.values {
            guard let company = entry as? [String: Any], let ticker = company["ticker"] as? String,
                  let cik = company["cik_str"] as? Int else { continue }
            let digits = String(cik)
            out[ticker.uppercased()] = String(repeating: "0", count: max(0, 10 - digits.count)) + digits
        }
        return out.isEmpty ? nil : out
    }

    /// Lays SEC's figures over Yahoo's series for a US filer. Symbols with a suffix (.TO and the like) are not US
    /// filers, so they go straight back to Yahoo's series.
    public static func overlay(_ yahoo: [String: [AnnualPoint]]?, symbol: String) async -> [String: [AnnualPoint]]? {
        guard !symbol.contains("."), let sec = await annualSeries(symbol: symbol) else { return yahoo }
        guard let yahoo else { return sec }
        return merge(yahoo: yahoo, sec: sec)
    }

    /// SEC's figures win for the year-ends they report. Yahoo dates some years a few days after SEC does (Apple's
    /// 2025-09-27 is 2025-09-30 at Yahoo), so each SEC date first moves to Yahoo's date for the same year. Without that
    /// the year would appear twice. Yahoo's other year-ends stay, so a gap in SEC data doesn't shorten the history.
    static func merge(yahoo: [String: [AnnualPoint]], sec: [String: [AnnualPoint]]) -> [String: [AnnualPoint]] {
        let yahooDates = Set(yahoo.values.flatMap { $0.map(\.asOfDate) })
        var aligned: [String: String] = [:]
        for date in Set(sec.values.flatMap { $0.map(\.asOfDate) }) {
            let nearest = yahooDates.min { gap(date, $0) < gap(date, $1) }
            aligned[date] = nearest.flatMap { gap(date, $0) <= 15 ? $0 : nil } ?? date
        }
        var out = yahoo
        for (key, points) in sec {
            var seen = Set<String>()
            let moved = points.compactMap { point -> AnnualPoint? in
                let date = aligned[point.asOfDate] ?? point.asOfDate
                guard seen.insert(date).inserted else { return nil }
                return AnnualPoint(asOfDate: date, value: point.value, currency: point.currency)
            }
            let movedDates = Set(moved.map(\.asOfDate))
            let kept = (yahoo[key] ?? []).filter { !movedDates.contains($0.asOfDate) }
            out[key] = (moved + kept).sorted { $0.asOfDate > $1.asOfDate }
        }
        return out
    }

    /// Days between two dates. A date that doesn't parse gets a huge gap, so it never aligns.
    private static func gap(_ a: String, _ b: String) -> Int {
        abs(dayCount(from: a, to: b) ?? Int.max)
    }

    // MARK: Network

    private struct Cached: Codable {
        let series: [String: [AnnualPoint]]
    }

    private static func annualSeries(symbol: String) async -> [String: [AnnualPoint]]? {
        let ticker = symbol.uppercased()
        let key = "sec-annual.v1.\(ticker)"
        if let age = DataCache.shared.age(key: key), age < cacheTTL,
           let hit = DataCache.shared.load(Cached.self, key: key) {
            return hit.series
        }
        guard let cik = await cik(for: ticker),
              let data = await fetch("https://data.sec.gov/api/xbrl/companyfacts/CIK\(cik).json"),
              let series = annualSeries(companyFacts: data) else { return nil }
        DataCache.shared.save(Cached(series: series), key: key)
        return series
    }

    /// The CIK for a ticker. A ticker that isn't in SEC's list (funds, foreign listings) returns nil, which costs no
    /// further requests while the list is fresh.
    private static func cik(for ticker: String) async -> String? {
        let key = "sec-company-tickers.v1"
        let cached = DataCache.shared.load([String: String].self, key: key)
        if let age = DataCache.shared.age(key: key), age < cacheTTL, let cached {
            return cached[ticker]
        }
        if let data = await fetch("https://www.sec.gov/files/company_tickers.json"), let map = cikMap(data) {
            DataCache.shared.save(map, key: key)
            return map[ticker]
        }
        return cached?[ticker]
    }

    private static func fetch(_ urlString: String) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        do {
            let (data, response) = try await SampleDataProtocol.urlSession.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                DebugLog.shared.record(.warning, category: "sec", "EDGAR request returned an unexpected status")
                return nil
            }
            return data
        } catch {
            DebugLog.shared.record(.warning, category: "sec", "EDGAR request failed: \(error.localizedDescription)")
            return nil
        }
    }
}
