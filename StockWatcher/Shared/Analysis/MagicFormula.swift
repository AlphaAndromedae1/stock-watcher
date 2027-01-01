import Foundation

/// One company's inputs for the Magic Formula: the latest annual statements and a price.
/// Monetary fields are expressed in the price currency once the runner has converted them.
/// Any field may be nil when Yahoo doesn't report it.
public struct MagicInputs: Equatable, Sendable {
    public let symbol: String
    public let name: String
    /// False when the annual statements couldn't be fetched at all.
    public let statementsAvailable: Bool
    public let price: Double?
    public let dilutedShares: Double?
    /// Pre-tax income plus interest expense for the latest year.
    public let ebit: Double?
    public let totalDebt: Double?
    public let cash: Double?
    public let currentAssets: Double?
    public let currentLiabilities: Double?
    public let currentDebt: Double?
    public let netPPE: Double?
    /// Currency the statements are in after conversion. Differs from `quoteCurrency` only
    /// when conversion wasn't possible, and such names are excluded.
    public let statementCurrency: String?
    public let quoteCurrency: String?
    /// Other income or expense for the latest year, used to spot inflated EBIT.
    public let otherIncome: Double?
    /// True when EBIT is estimated from net interest income, because interest expense wasn't reported.
    public let ebitEstimated: Bool
    /// Why no share count is in the latest year, when that happens. Shown in the exclusion reason.
    public let sharesDiagnosis: String?

    public init(symbol: String, name: String, statementsAvailable: Bool, price: Double?,
                dilutedShares: Double?, ebit: Double?, totalDebt: Double?, cash: Double?,
                currentAssets: Double?, currentLiabilities: Double?, currentDebt: Double?,
                netPPE: Double?, statementCurrency: String? = nil, quoteCurrency: String? = nil,
                otherIncome: Double? = nil, ebitEstimated: Bool = false, sharesDiagnosis: String? = nil) {
        self.symbol = symbol
        self.name = name
        self.statementsAvailable = statementsAvailable
        self.price = price
        self.dilutedShares = dilutedShares
        self.ebit = ebit
        self.totalDebt = totalDebt
        self.cash = cash
        self.currentAssets = currentAssets
        self.currentLiabilities = currentLiabilities
        self.currentDebt = currentDebt
        self.netPPE = netPPE
        self.statementCurrency = statementCurrency
        self.quoteCurrency = quoteCurrency
        self.otherIncome = otherIncome
        self.ebitEstimated = ebitEstimated
        self.sharesDiagnosis = sharesDiagnosis
    }
}

extension MagicInputs {
    /// Market cap is price × diluted shares. Enterprise value adds total debt (which includes leases) and subtracts
    /// cash and short-term investments.
    var enterpriseValue: Double? {
        guard let price, let dilutedShares else { return nil }
        return price * dilutedShares + (totalDebt ?? 0) - (cash ?? 0)
    }

    /// Net working capital plus net PP&E. Working capital excludes cash, short-term investments and current debt. Negative
    /// working capital counts as zero: it would shrink the capital base and inflate the return on capital.
    var investedCapital: Double? {
        guard let currentAssets, let currentLiabilities, let netPPE else { return nil }
        return max((currentAssets - (cash ?? 0)) - (currentLiabilities - (currentDebt ?? 0)), 0) + netPPE
    }
}

/// A ranked company. `rank` is the combined position (1 is best).
public struct MagicRow: Codable, Equatable, Sendable, Identifiable {
    public let symbol: String
    public let name: String
    public let marketCap: Double
    /// EBIT ÷ enterprise value.
    public let earningsYield: Double
    /// EBIT ÷ (net working capital + net PP&E).
    public let returnOnCapital: Double
    public let yieldRank: Int
    public let capitalRank: Int
    public let rank: Int
    /// True when EBIT was estimated because interest expense wasn't reported. Optional, so older cached
    /// rankings still decode.
    public let ebitEstimated: Bool?
    public var id: String { symbol }

    public init(symbol: String, name: String, marketCap: Double, earningsYield: Double,
                returnOnCapital: Double, yieldRank: Int, capitalRank: Int, rank: Int,
                ebitEstimated: Bool? = nil) {
        self.symbol = symbol
        self.name = name
        self.marketCap = marketCap
        self.earningsYield = earningsYield
        self.returnOnCapital = returnOnCapital
        self.yieldRank = yieldRank
        self.capitalRank = capitalRank
        self.rank = rank
        self.ebitEstimated = ebitEstimated
    }
}

/// A company left out of the ranking, and why.
public struct MagicExclusion: Codable, Equatable, Sendable, Identifiable {
    public let symbol: String
    public let reason: String
    public var id: String { symbol }

    public init(symbol: String, reason: String) {
        self.symbol = symbol
        self.reason = reason
    }
}

public struct MagicRanking: Codable, Equatable, Sendable {
    public let savedAt: Date
    /// How many companies were considered (ranked plus excluded).
    public let universeSize: Int
    public let rows: [MagicRow]
    public let excluded: [MagicExclusion]

    public init(savedAt: Date, universeSize: Int, rows: [MagicRow], excluded: [MagicExclusion]) {
        self.savedAt = savedAt
        self.universeSize = universeSize
        self.rows = rows
        self.excluded = excluded
    }
}

/// Greenblatt's Magic Formula: rank by earnings yield and by return on capital, then
/// add the two ranks. Informational only, and never part of the Stock Watcher Score.
public enum MagicFormula {
    /// Every TSX catalog name except financials (banks and insurers). Greenblatt also
    /// excluded utilities; they stay in because the agreed universe is 59 names.
    public static var universe: [TSXCatalog.Entry] {
        TSXCatalog.all.filter { $0.sector != "Financials" }
    }

    /// Gold miners and royalty companies in the universe. Their earnings move with the gold price,
    /// so their rank reflects gold prices as well as the business.
    public static let goldSymbols: Set<String> = ["K.TO", "ABX.TO", "AEM.TO", "FNV.TO", "WPM.TO"]

    public static func isGoldMiner(_ symbol: String) -> Bool {
        goldSymbols.contains(symbol)
    }

    /// Names excluded by a documented judgment rather than a rule the data can detect.
    /// CGI holds funds for clients, which sit on both sides of its balance sheet. The
    /// working-capital calculation can't separate them, so its return on capital isn't reliable.
    public static let manualExclusions: [String: String] = [
        "GIB-A.TO": "Client funds distort working capital, so return on capital isn't reliable"
    ]

    /// Whether a run ranked enough names to use. Below three there's no top third to show or track, and a run that
    /// ranks almost nothing usually means the statements or prices didn't load.
    public static func isUsable(_ ranking: MagicRanking) -> Bool {
        ranking.rows.count >= 3
    }

    public static func rank(_ inputs: [MagicInputs], savedAt: Date = Date()) -> MagicRanking {
        var scored: [Scored] = []
        var excluded: [MagicExclusion] = []

        // Sorted by symbol first, so the result never depends on the order the data arrived in.
        for item in inputs.sorted(by: { $0.symbol < $1.symbol }) {
            if let reason = manualExclusions[item.symbol] {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: reason))
                continue
            }
            if !item.statementsAvailable {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "Annual statements unavailable"))
                continue
            }
            guard let price = item.price, price > 0 else {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "No current price"))
                continue
            }
            guard let shares = item.dilutedShares, shares > 0 else {
                let reason = item.sharesDiagnosis.map { "Share count missing (\($0))" } ?? "Share count missing"
                excluded.append(MagicExclusion(symbol: item.symbol, reason: reason))
                continue
            }
            guard let ebit = item.ebit else {
                excluded.append(MagicExclusion(symbol: item.symbol,
                                               reason: "EBIT unavailable (pre-tax income or interest not reported)"))
                continue
            }
            guard ebit > 0 else {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "EBIT not positive"))
                continue
            }
            if let s = item.statementCurrency, let q = item.quoteCurrency, s != q {
                excluded.append(MagicExclusion(symbol: item.symbol,
                                               reason: "Statements in \(s), price in \(q), not converted"))
                continue
            }
            // Large non-operating income (one-off gains such as a stake sale) inflates pre-tax
            // income, and so EBIT. Exclude the name rather than rank a one-off.
            if let other = item.otherIncome {
                let share = abs(other) / ebit
                if share >= Altman.distortionThreshold {
                    excluded.append(MagicExclusion(
                        symbol: item.symbol,
                        reason: "Non-operating income is \(Fmt.percentFromFraction(share, decimals: 0)) of EBIT, so EBIT is inflated by one-off items"))
                    continue
                }
            }
            guard let capital = item.investedCapital else {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "Balance sheet incomplete"))
                continue
            }

            let marketCap = price * shares
            guard let enterpriseValue = item.enterpriseValue, enterpriseValue > 0 else {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "Enterprise value not positive"))
                continue
            }

            guard capital > 0 else {
                excluded.append(MagicExclusion(symbol: item.symbol, reason: "Invested capital not positive"))
                continue
            }
            // Return on capital is EBIT ÷ capital, so a capital figure that is a sliver of enterprise value gives a
            // huge return that means little. Capital is under 1% of EV only when the denominator is near zero, so
            // those names are excluded rather than ranked on it. (Capital ÷ EV equals earnings yield ÷ return on capital.)
            guard capital >= 0.01 * enterpriseValue else {
                excluded.append(MagicExclusion(symbol: item.symbol,
                                               reason: "Invested capital is under 1% of enterprise value, so return on capital isn't reliable"))
                continue
            }

            scored.append(Scored(input: item, marketCap: marketCap,
                                 earningsYield: ebit / enterpriseValue,
                                 returnOnCapital: ebit / capital))
        }

        // Rank each measure (1 is best), then order by the sum, breaking ties on yield.
        // Ties are broken by symbol, so equal values always get the same ranks.
        let yieldOrder = scored.indices.sorted { a, b in
            if scored[a].earningsYield != scored[b].earningsYield {
                return scored[a].earningsYield > scored[b].earningsYield
            }
            return scored[a].input.symbol < scored[b].input.symbol
        }
        let capitalOrder = scored.indices.sorted { a, b in
            if scored[a].returnOnCapital != scored[b].returnOnCapital {
                return scored[a].returnOnCapital > scored[b].returnOnCapital
            }
            return scored[a].input.symbol < scored[b].input.symbol
        }
        var yieldRank = Array(repeating: 0, count: scored.count)
        var capitalRank = Array(repeating: 0, count: scored.count)
        for (position, index) in yieldOrder.enumerated() {
            yieldRank[index] = position + 1
        }
        for (position, index) in capitalOrder.enumerated() {
            capitalRank[index] = position + 1
        }

        let finalOrder = scored.indices.sorted { a, b in
            let sumA = yieldRank[a] + capitalRank[a]
            let sumB = yieldRank[b] + capitalRank[b]
            if sumA != sumB {
                return sumA < sumB
            }
            if scored[a].earningsYield != scored[b].earningsYield {
                return scored[a].earningsYield > scored[b].earningsYield
            }
            return scored[a].input.symbol < scored[b].input.symbol
        }

        var rows: [MagicRow] = []
        for (position, index) in finalOrder.enumerated() {
            let s = scored[index]
            rows.append(MagicRow(symbol: s.input.symbol, name: s.input.name, marketCap: s.marketCap,
                                 earningsYield: s.earningsYield, returnOnCapital: s.returnOnCapital,
                                 yieldRank: yieldRank[index], capitalRank: capitalRank[index],
                                 rank: position + 1, ebitEstimated: s.input.ebitEstimated ? true : nil))
        }
        return MagicRanking(savedAt: savedAt, universeSize: inputs.count, rows: rows, excluded: excluded)
    }

    private struct Scored {
        let input: MagicInputs
        let marketCap: Double
        let earningsYield: Double
        let returnOnCapital: Double
    }
}
