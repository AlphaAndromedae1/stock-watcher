import Foundation

/// A transparent, rule-of-thumb read on a company's fundamentals. These are
/// *heuristics to prompt further research*, not precise fair-value models — the
/// right benchmark always depends on the sector. Each check explains itself.
public enum FundamentalAnalyzer {

    public enum Verdict: String, Codable, Sendable {
        case good, fair, weak, unknown
    }

    public struct Check: Identifiable, Equatable, Sendable {
        public let title: String
        public let verdict: Verdict
        public let detail: String
        /// Whether the check counts toward the fundamental health score. Dividend yield,
        /// short interest, insider trades and beta are shown for context but not scored.
        public let scored: Bool
        public var id: String { title }

        public init(title: String, verdict: Verdict, detail: String, scored: Bool = true) {
            self.title = title
            self.verdict = verdict
            self.detail = detail
            self.scored = scored
        }
    }

    /// The fewest scored checks a company needs before a health score is shown. Fewer than this
    /// and one good or bad reading would decide the score.
    public static let minimumScoredChecks = 3

    /// Peers' P/E within this premium of the peer median counts as fair; beyond it, weak.
    private static let fairPremium = 0.25

    /// The figures to check and score for one stock. The list's financial companies lose debt-to-equity: a bank runs on
    /// borrowed money and deposits, so an ordinary one would count as weak.
    public static func scorable(_ f: Fundamentals, symbol: String) -> Fundamentals {
        guard TSXCatalog.isFinancial(symbol) else { return f }
        var out = f
        out.debtToEquity = nil
        return out
    }

    /// - Parameter peerMedianPE: The median trailing P/E of same-sector peers. When it's available, the
    ///   P/E check compares the stock with its sector. Otherwise it falls back to fixed bands.
    public static func evaluate(_ f: Fundamentals, peerMedianPE: Double? = nil) -> [Check] {
        guard !f.isEmpty else { return [] }
        var checks: [Check] = []

        // Valuation — trailing P/E, against sector peers when there are enough of them.
        if let pe = f.trailingPE {
            if pe <= 0 {
                checks.append(Check(title: "Valuation (P/E)", verdict: .weak,
                                    detail: "No positive trailing earnings."))
            } else if let median = peerMedianPE, median > 0 {
                let premium = pe / median - 1
                let v: Verdict = premium <= 0 ? .good : (premium <= fairPremium ? .fair : .weak)
                let direction = premium >= 0 ? "above" : "below"
                checks.append(Check(title: "Valuation (P/E)", verdict: v,
                                    detail: "P/E \(String(format: "%.1f", pe)) is \(Fmt.percentFromFraction(abs(premium), decimals: 0)) \(direction) the peer median of \(String(format: "%.1f", median))."))
            } else {
                let v: Verdict = pe < 20 ? .good : (pe < 35 ? .fair : .weak)
                checks.append(Check(title: "Valuation (P/E)", verdict: v,
                                    detail: "Each $1 of annual earnings costs about $\(String(format: "%.0f", pe)). Too few peer P/Es to compare with, so this uses fixed bands."))
            }
        }

        // Growth bias — PEG
        if let peg = f.pegRatio, peg > 0 {
            let v: Verdict = peg < 1 ? .good : (peg < 2 ? .fair : .weak)
            checks.append(Check(title: "Growth-adjusted value (PEG)",
                                verdict: v,
                                detail: "PEG \(String(format: "%.2f", peg)). Under ~1 suggests growth may not be fully priced in."))
        }

        // Profitability — net margin
        if let m = f.profitMargin {
            let v: Verdict = m <= 0 ? .weak : (m < 0.08 ? .fair : .good)
            checks.append(Check(title: "Profitability (net margin)",
                                verdict: v,
                                detail: "Keeps \(Fmt.percentFromFraction(m)) of revenue as profit."))
        }

        // Return on equity
        if let roe = f.returnOnEquity {
            let v: Verdict = roe <= 0 ? .weak : (roe < 0.10 ? .fair : .good)
            checks.append(Check(title: "Return on equity",
                                verdict: v,
                                detail: "Generates \(Fmt.percentFromFraction(roe)) on shareholder capital."))
        }

        // Balance-sheet strength — debt/equity
        if let de = f.debtToEquity {
            // Yahoo reports this as a percentage at every size (e.g. 55 == 0.55x, and 3 == 0.03x). Negative equity
            // gives a negative ratio, which must not pass the "under 1" test, so it's weak.
            let ratio = de / 100
            let v: Verdict = de < 0 ? .weak : (ratio < 1 ? .good : (ratio < 2 ? .fair : .weak))
            let note = de < 0 ? "Negative equity: liabilities are larger than assets."
                : "Debt is about \(String(format: "%.2f", ratio))× equity. Lower is safer; capital-heavy sectors run higher."
            checks.append(Check(title: "Balance sheet (debt/equity)",
                                verdict: v,
                                detail: note))
        }

        // Revenue growth
        if let g = f.revenueGrowth {
            let v: Verdict = g < 0 ? .weak : (g < 0.05 ? .fair : .good)
            checks.append(Check(title: "Revenue growth (YoY)",
                                verdict: v,
                                detail: "Sales \(g < 0 ? "shrank" : "grew") \(Fmt.percentFromFraction(abs(g))) year over year."))
        }

        // Income — dividend yield. A dividend isn't better quality on its own, so it isn't scored.
        if let dy = f.dividendYield, dy > 0 {
            checks.append(Check(title: "Dividend yield",
                                verdict: .good,
                                detail: "Pays \(Fmt.percentFromFraction(dy)) annually. Check the payout ratio is sustainable.",
                                scored: false))
        }

        // Short interest — crowd betting against the stock (higher = riskier). Sentiment, so not scored.
        if let sp = f.shortPercentOfFloat {
            let v: Verdict = sp < 0.03 ? .good : (sp < 0.08 ? .fair : .weak)
            var note = "\(Fmt.percentFromFraction(sp)) of float sold short."
            if let sr = f.shortRatio { note += " ~\(Fmt.number(sr, decimals: 1)) days to cover." }
            if sp >= 0.08 { note += " Heavily shorted — risk, but also squeeze fuel." }
            checks.append(Check(title: "Short interest", verdict: v, detail: note, scored: false))
        }

        // Insider activity — sentiment, so not scored. Insider selling has many benign reasons.
        if let net = f.insiderNetShares, net != 0 {
            let buying = net > 0
            let v: Verdict = buying ? .good : .weak
            let note = buying
                ? "Insiders were net buyers recently — often a confidence signal."
                : "Insiders were net sellers recently (note: selling has many benign reasons)."
            checks.append(Check(title: "Insider activity", verdict: v, detail: note, scored: false))
        }

        // Volatility — beta. Low beta is a risk trait, not a quality one, and the factor section covers volatility.
        if let beta = f.beta {
            let v: Verdict = beta < 1.2 ? .good : (beta < 1.6 ? .fair : .weak)
            checks.append(Check(title: "Volatility (beta)",
                                verdict: v,
                                detail: "Moves about \(String(format: "%.2f", beta))× the market. Above 1 is more volatile than the index.",
                                scored: false))
        }

        return checks
    }

    /// A compact 0–100 "fundamental health" score from the scored checks, for a quick glance.
    /// Returns nil unless at least `minimumScoredChecks` scored checks are available.
    public static func healthScore(_ f: Fundamentals, peerMedianPE: Double? = nil) -> Int? {
        let checks = evaluate(f, peerMedianPE: peerMedianPE).filter { $0.scored && $0.verdict != .unknown }
        guard checks.count >= minimumScoredChecks else { return nil }
        let points = checks.reduce(0.0) { acc, c in
            switch c.verdict {
            case .good: return acc + 1.0
            case .fair: return acc + 0.5
            case .weak, .unknown: return acc
            }
        }
        return Int((points / Double(checks.count) * 100).rounded())
    }
}
