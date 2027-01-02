import Foundation

/// Serves fixed sample responses for the market-data hosts, so UI tests and screenshots don't depend on the network or
/// on market hours. It's switched on only when the app is launched with `-UITestSampleData`. Every other host, and any
/// path it doesn't recognise, gets a 404, which the app already handles as "not available".
final class SampleDataProtocol: URLProtocol {

    static let launchArgument = "-UITestSampleData"

    /// With this argument too, every sample request fails, to show the screens with no data.
    private static let noData = ProcessInfo.processInfo.arguments.contains("-UITestNoData")

    private static let hosts: Set<String> = [
        "query1.finance.yahoo.com", "query2.finance.yahoo.com", "feeds.finance.yahoo.com",
        "www.bankofcanada.ca", "cdn.cboe.com", "cdn-api.cboe.com",
        // Answered with 404 in sample mode, so SEC figures never reach the screenshots. The app shows Yahoo's instead.
        "data.sec.gov", "www.sec.gov"
    ]
    private static var enabled = false

    /// Turns the sample responses on. The sessions that fetch market data also name this protocol in their own
    /// configuration (see `configure`), because a global registration alone didn't reach them in CI.
    static func enable() {
        enabled = true
        URLProtocol.registerClass(SampleDataProtocol.self)
        addSampleTrades()
        addSampleHoldings()
        addSampleOverall()
    }

    /// A made-up trade log that fills the tax checks: a superficial loss across two tickers, a split and a return of capital.
    private static func addSampleTrades() {
        guard TradeLogStore.shared.all().isEmpty else { return }
        func add(_ symbol: String, _ day: String, buy: Bool = false, _ shares: Double, _ price: Double, fx: Double = 1,
                 action: PositionAction? = nil) {
            guard let date = ISO8601DateFormatter().date(from: day + "T17:00:00Z") else { return }
            TradeLogStore.shared.add(TradeRecord(
                symbol: symbol, date: date, isBuy: buy, shares: shares, price: price, currency: fx == 1 ? "CAD" : "USD",
                fxToCAD: fx, feesCAD: 0, account: .nonRegistered, setup: nil, action: action))
        }
        add("CAR-UN.TO", "2025-06-02", buy: true, 100, 45)
        add("CAR-UN.TO", "2025-12-31", 0, 150, action: .returnOfCapital)
        add("SHOP.TO", "2026-01-05", buy: true, 100, 150)
        add("SHOP.TO", "2026-03-10", 100, 100)
        add("SHOP", "2026-03-20", buy: true, 100, 80, fx: 1.25)
        add("SHOP", "2026-06-01", 2, 0, action: .split)
        SettingsStore.shared.tickerLinks = ["SHOP": "SHOP.TO"]
    }

    /// Made-up holdings in two currencies and two accounts, which fill the portfolio figures.
    private static func addSampleHoldings() {
        guard HoldingsStore.shared.all().isEmpty else { return }
        HoldingsStore.shared.save(Holding(symbol: "RY.TO", shares: 60, costBasis: 152, account: .tfsa))
        HoldingsStore.shared.save(Holding(symbol: "ENB.TO", shares: 100, costBasis: 50.1, account: .nonRegistered))
        HoldingsStore.shared.save(Holding(symbol: "JNJ", shares: 30, costBasis: 90, account: .nonRegistered))
    }

    /// A made-up overall ranking with one financial company over the limit, since the samples have no statements to rank.
    private static func addSampleOverall() {
        let symbols = ["K.TO", "CM.TO", "L.TO", "FFH.TO", "ENB.TO", "MFC.TO", "GWO.TO", "SU.TO", "ATD.TO", "MG.TO", "QBR-B.TO", "CNR.TO"]
        let rows = symbols.enumerated().map { place, symbol in
            let fall = Double(place) * 0.02
            return OverallRow(symbol: symbol, name: TSXCatalog.name(for: symbol) ?? symbol,
                              isFinancial: ["CM.TO", "FFH.TO", "MFC.TO", "GWO.TO"].contains(symbol), score: 0.84 - fall,
                              trend: 0.95 - fall, cheapness: 0.81 - fall, quality: 0.93 - fall, steadiness: 0.67 - fall)
        }
        DataCache.shared.save(OverallRanking(
            savedAt: sampleDate, universeSize: 69, rows: rows,
            excluded: [FactorExclusion(symbol: "GRT-UN.TO", reason: "Waiting for its next yearly statement: \(AnnualYears.splitNote)")], isComplete: true),
            key: OverallRunner.cacheKey)
    }

    /// Adds the sample protocol to a session's configuration while sample data is on. Otherwise the configuration is
    /// left as it was.
    static func configure(_ config: URLSessionConfiguration) {
        guard enabled else { return }
        config.protocolClasses = [SampleDataProtocol.self] + (config.protocolClasses ?? [])
    }

    private static var sampleSession: URLSession?

    /// The session for plain market-data requests: the shared session normally, or a session that serves the samples
    /// first while sample data is on.
    static var urlSession: URLSession {
        guard enabled else { return .shared }
        if let sampleSession { return sampleSession }
        let config = URLSessionConfiguration.ephemeral
        configure(config)
        let session = URLSession(configuration: config)
        sampleSession = session
        return session
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard enabled, let host = request.url?.host else { return false }
        return hosts.contains(host)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            respond(status: 404, body: Data(), type: "text/plain")
            return
        }
        let answer = SampleDataProtocol.answer(for: url)
        respond(status: answer.status, body: answer.body, type: answer.type)
    }

    override func stopLoading() {}

    private func respond(status: Int, body: Data, type: String) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
        client?.urlProtocolDidFinishLoading(self)
    }

    // MARK: Routing

    private static func answer(for url: URL) -> (status: Int, body: Data, type: String) {
        if noData { return (404, Data(), "text/plain") }
        let path = url.path
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems ?? []).map { ($0.name, $0.value ?? "") })

        if url.host == "www.bankofcanada.ca", path.contains("FXUSDCAD") {
            // A date range comes back oldest first; the recent-observations request comes back newest first, as the API does.
            return (200, bankOfCanadaJSON(ascending: query["start_date"] != nil), "application/json")
        }
        if let host = url.host, host.hasSuffix("cboe.com"), path.hasSuffix("VIX_History.csv") {
            return (200, Data(vixCSV().utf8), "text/csv")
        }
        if url.host == "query1.finance.yahoo.com" || url.host == "query2.finance.yahoo.com", path.hasPrefix("/v8/finance/chart/") {
            let symbol = String(path.dropFirst("/v8/finance/chart/".count))
            return (200, chartJSON(symbol: symbol, range: query["range"] ?? "1mo", interval: query["interval"] ?? "1d"),
                    "application/json")
        }
        // One stock has company figures, so the pictures show short interest and earnings. The rest stay unavailable.
        if path == "/v1/test/getcrumb" { return (200, Data("sample".utf8), "text/plain") }
        if path == "/v10/finance/quoteSummary/CNQ.TO" { return (200, Data(companyJSON.utf8), "application/json") }
        return (404, Data(), "text/plain")
    }

    /// Made-up figures in the shape Yahoo sends, including its text percentages and empty objects.
    private static let companyJSON = """
    {"quoteSummary":{"result":[{
      "defaultKeyStatistics":{"priceToBook":{"raw":1.9},"shortPercentOfFloat":{},"shortRatio":{"raw":2.4},"sharesShort":{"raw":21400000},
        "sharesShortPriorMonth":{"raw":18900000},"dateShortInterest":{"raw":1794787200},"sharesShortPreviousMonthDate":{"raw":1792108800}},
      "earnings":{"earningsChart":{"quarterly":[
        {"date":"4Q2025","actual":{"raw":0.82},"estimate":{"raw":0.86},"surprisePct":"-4.65","reportedDate":{"raw":1772717400}},
        {"date":"1Q2026","actual":{"raw":1.04},"estimate":{"raw":0.97},"surprisePct":"7.22","reportedDate":{"raw":1778160600}},
        {"date":"2Q2026","actual":{"raw":0.03},"estimate":{"raw":-0.02},"surprisePct":"250","reportedDate":{"raw":1786023000}},
        {"date":"3Q2026","actual":{"raw":0.91},"estimate":{"raw":0.91},"surprisePct":"0","reportedDate":{"raw":1793889000}}]}}
    }]}}
    """

    // MARK: Chart

    /// A chart response with bars ending at the sample date. Quote-summary, search, news and statements are left out, so
    /// the app shows those as unavailable, as it does when Yahoo is unreachable.
    private static func chartJSON(symbol: String, range: String, interval: String) -> Data {
        let count: Int
        switch (interval, range) {
        case ("5m", _): count = 78
        case ("30m", _): count = 65
        case ("1wk", _): count = 260
        case ("1mo", _): count = 60
        default: count = range == "1mo" ? 21 : (range == "6mo" ? 126 : 252)
        }
        let step: Int
        switch interval {
        case "5m": step = 300
        case "30m": step = 1800
        case "1wk": step = 604_800
        case "1mo": step = 2_629_800
        default: step = 86_400
        }
        let end = Int(sampleDate.timeIntervalSince1970)
        let times = (0..<count).map { end - (count - 1 - $0) * step }
        // One 260-bar path per symbol, sliced for each range, so every range ends on the same close.
        let path = pricePath(symbol: symbol, count: 260)
        let closes = Array(path.suffix(count))
        let volumes = Array(repeating: 1_000_000.0, count: count)
        let currency = symbol.hasSuffix(".TO") ? "CAD" : "USD"

        let meta: [String: Any] = [
            "symbol": symbol,
            "currency": currency,
            "exchangeName": symbol.hasSuffix(".TO") ? "TOR" : "NMS",
            "shortName": symbol,
            "regularMarketPrice": path.last ?? 0,
            // Every intraday range gets the daily path's prior close, so the daily change agrees between screens.
            "chartPreviousClose": interval.hasSuffix("m") ? path[path.count - 2] : path.count > count ? path[path.count - count - 1] : (path.first ?? 0),
            "regularMarketTime": times.last ?? end
        ]
        let quote: [String: Any] = [
            "open": closes, "high": closes, "low": closes, "close": closes, "volume": volumes
        ]
        let result: [String: Any] = [
            "meta": meta,
            "timestamp": times,
            "indicators": ["quote": [quote], "adjclose": [["adjclose": closes]]]
        ]
        let body: [String: Any] = ["chart": ["result": [result], "error": NSNull()]]
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }

    /// A deterministic random walk seeded by the symbol, so each name keeps its own shape on every run.
    private static func pricePath(symbol: String, count: Int) -> [Double] {
        var rng = SplitMix64(seed: seed(symbol))
        let isFX = symbol == "CAD=X"
        let isVIX = symbol.hasPrefix("^VIX")
        var price = isFX ? 1.42 : (isVIX ? 24 : 40 + Double(rng.index(160)))
        let volatility = isFX ? 0.002 : (isVIX ? 0.02 : 0.012)
        var out: [Double] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            let step = Double(rng.index(2001)) / 1000 - 1
            price = max(isFX ? 1.3 : 1, price * (1 + volatility * step))
            out.append(price)
        }
        return out
    }

    private static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return hash
    }

    // MARK: Bank of Canada and CBOE

    /// The sample date, 20:00 UTC on 27 November 2026, a Friday.
    private static let sampleDate: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 20)) ?? Date()
    }()

    private static let businessDays: [(day: String, rate: String)] = [
        ("2026-11-16", "1.4298"), ("2026-11-17", "1.4305"), ("2026-11-18", "1.4326"), ("2026-11-19", "1.4317"),
        ("2026-11-20", "1.4325"), ("2026-11-23", "1.4369"), ("2026-11-24", "1.4296"), ("2026-11-25", "1.4219"),
        ("2026-11-26", "1.4243"), ("2026-11-27", "1.4247")
    ]

    private static func bankOfCanadaJSON(ascending: Bool) -> Data {
        let days = ascending ? businessDays : Array(businessDays.reversed())
        let observations: [[String: Any]] = days.map { entry in
            ["d": entry.day, "FXUSDCAD": ["v": entry.rate]]
        }
        return (try? JSONSerialization.data(withJSONObject: ["observations": observations])) ?? Data()
    }

    /// Twenty business days of VIX closes. The last three are the CBOE closes the app shows on the sample screens.
    private static func vixCSV() -> String {
        let rows: [(date: String, close: String)] = [
            ("11/02/2026", "21.40"), ("11/03/2026", "22.10"), ("11/04/2026", "23.65"), ("11/05/2026", "24.80"),
            ("11/06/2026", "25.30"), ("11/09/2026", "23.90"), ("11/10/2026", "22.40"), ("11/11/2026", "21.20"),
            ("11/12/2026", "20.90"), ("11/13/2026", "21.70"), ("11/16/2026", "22.80"), ("11/17/2026", "23.20"),
            ("11/18/2026", "24.10"), ("11/19/2026", "25.60"), ("11/20/2026", "26.40"), ("11/23/2026", "25.10"),
            ("11/24/2026", "27.10"), ("11/25/2026", "28.29"), ("11/26/2026", "26.80"), ("11/27/2026", "23.81")
        ]
        var lines = ["DATE,OPEN,HIGH,LOW,CLOSE"]
        for row in rows {
            lines.append("\(row.date),\(row.close),\(row.close),\(row.close),\(row.close)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
