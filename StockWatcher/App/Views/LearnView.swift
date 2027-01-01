import SwiftUI

struct LearnView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Before you buy a stock, you're really asking two questions: *is this a good business*, and *is this a good price*. These are the things that matter most, roughly in order.")
                        .font(.subheadline)
                        .foregroundStyle(.soft)
                        .padding(.horizontal, 4)

                    // Each topic opens when tapped, so the screen reads as a short list of sections.
                    ForEach(LearnContent.sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(section.title)
                                .font(.title3.bold())
                                .padding(.horizontal, 4)
                            ForEach(section.topics) { topic in
                                topicCard(topic)
                            }
                        }
                    }

                    Text(LearnContent.disclaimer)
                        .font(.caption2)
                        .foregroundStyle(.soft)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding()
            }
            .navigationTitle("Learn")
        }
    }

    @ViewBuilder
    private func topicCard(_ topic: LearnContent.Topic) -> some View {
        Card {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(topic.points, id: \.self) { point in
                        HStack(alignment: .top, spacing: 8) {
                            Text("•").foregroundStyle(.tint)
                            Text(LocalizedStringKey(point)).font(.subheadline)
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Label(topic.title, systemImage: topic.icon)
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
        }
    }
}

enum LearnContent {
    struct Topic: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let points: [String]
    }

    /// Canadian tax heads-up: when the CRA treats trading as a business.
    static let dayTrading = Topic(
        title: "Day trading & the CRA", icon: "exclamationmark.triangle.fill", points: [
        "**There's no fixed \u{201C}day-trader\u{201D} line in Canada.** The U.S. \u{201C}4 trades in 5 days\u{201D} rule is a brokerage margin rule, not a tax test, and Canada has no trade-count test for tax either. The CRA decides *case by case* whether your profits are **capital gains** (only half taxable) or **business income** (fully taxable).",
        "**If your activity looks like a *business* of trading, 100% of the gains are taxed** as ordinary income at your marginal rate — not the one-half (50%) capital-gains inclusion (verify the current rate with the CRA). The flip side: genuine trading losses can then offset other income.",
        "**Factors the CRA weighs** (IT-479R ¶11–13). No single one decides: high **frequency** of trades, **short holding periods**, lots of **time spent** on markets, **knowledge** of markets, use of **margin / borrowed money**, a **speculative** choice of shares (options, penny stocks, non-dividend names), and trading as part of your **ordinary business.** An intention to sell at a gain isn't enough on its own.",
        "**TFSA and FHSA warning:** neither is **automatically tax-free.** If the CRA finds you're *carrying on a business* of trading inside one, the profits become **taxable.** The Tax Court (2023 TCC 17) and the Federal Court of Appeal (2024 FCA 108) upheld this for a TFSA in *Ahamed*, and CRA's folio S3-F10-C1 (¶1.86) says the same for TFSAs and FHSAs. Frequent, speculative trading is the classic trigger. RRSPs and RRIFs are treated differently (see below).",
        "**Superficial-loss rule:** sell at a loss, buy the same (or an identical) security within **30 days** before or after, and still own some 30 days after the sale, and the loss is **denied.** Only the part matched by the shares you bought is denied. It's added to the cost of the new shares instead of being claimed now. A purchase by your **spouse or common-law partner** counts too.",
        "**Keep records.** Track every trade's proceeds, adjusted cost base (ACB) and fees in **Canadian dollars** — the CRA expects you to report them, and \u{201C}I lost track\u{201D} isn't accepted.",
        "**Bottom line:** there's no magic number of trades — it's judgment on the factors above. If you trade actively (*especially inside a TFSA*), read CRA's folio **S3-F10-C1** and the bulletin **IT-479R \u{201C}Transactions in Securities\u{201D}** (labelled archived on canada.ca, though CRA's folio still cites it) and talk to a CPA. This is general information, **not tax advice.**"
    ])

    /// When day-trading profits are taxed in Canada, and under which treatment.
    static let whenTaxed = Topic(
        title: "When day-trading profits are taxed", icon: "calendar.badge.clock", points: [
        "**Generally, you're taxed in the year a sale settles.** Settlement is one business day after the trade, so a sale on the last trading day of December counts in the next year. For a sale in U.S. dollars, the CRA uses the exchange rate on the settlement date. Open investment positions generally aren't taxed.",
        "**Investor treatment (capital gains):** only **half** of net gains are taxable, and losses offset only capital gains.",
        "**Trader treatment (business income):** the whole net profit is taxable at your marginal rate, and losses can offset other income. Self-employed CPP contributions **may** apply: for 2026 that's 11.9% of net income between $3,500 and $74,600, then 8% up to $85,000.",
        "**Which one applies is a judgment on the pattern** (see the card above). Short holds and frequent trading push toward business income; holds of months push toward capital gains.",
        "**Inside a TFSA or FHSA,** business-type trading is taxable too, so the tax-free shelter doesn't cover it.",
        "**Inside an RRSP or RRIF,** CRA says day trading *qualified investments* isn't taxable business income while it stays in the plan (folio S3-F10-C1, ¶1.89). Withdrawals are taxed as income anyway.",
        "**Not tax advice.** Classification depends on your facts. Confirm with the CRA's current guidance and a CPA before you file."
    ])

    /// General Canadian tax facts for stock investors. The 2026 brackets come from CRA's rate page
    /// and the one-half inclusion rate. Always point users to the CRA for current rules.
    static let caTaxes = Topic(
        title: "Taxes & investing (Canada)", icon: "building.columns.fill", points: [
        "**Capital gains:** you're generally taxed when you **sell**, not while you hold. A fund can still pass a capital gain to you on a T3 slip. The inclusion rate is **one-half (50%)**, so half of a gain is taxable at your marginal rate. The proposed rise to 66.7% was cancelled in March 2025.",
        "**Income-tax brackets for 2026 returns (CRA):** federal 14% to $58,523, 20.5% to $117,045, 26% to $181,440, 29% to $258,482, and 33% above. Ontario adds 5.05% to $53,891, 9.15% to $107,785, 11.16% to $150,000, 12.16% to $220,000, and 13.16% above, plus the Ontario surtax.",
        "**Capital losses offset capital gains only** — not your salary or other income. Unused losses carry **back 3 years or forward indefinitely.**",
        "**Adjusted cost base (ACB):** your cost is the **average** across every purchase of the same security, in **Canadian dollars.** Broker T5008 slips often omit it, so tracking ACB is **your** responsibility.",
        "**Dividends depend on source:** **eligible Canadian** dividends get the **dividend tax credit** (a lower effective rate); **foreign** dividends (e.g. U.S.) are taxed as **ordinary income** with no credit and usually have **~15% withheld** at source.",
        "**TFSA:** Canadian gains and dividends are **tax-free** — but **U.S. dividend withholding (~15%) still applies and generally can't be recovered,** and if the CRA decides you run a trading business in it, the TFSA pays tax on that income (see above).",
        "**RRSP / RRIF:** grows **tax-deferred**; **U.S. stocks and U.S.-listed ETFs held *directly* are exempt** from the 15% U.S. dividend withholding under the Canada-U.S. treaty. Withdrawals are taxed as income.",
        "**Non-registered:** capital gains and the dividend tax credit apply, and foreign withholding can **generally** be claimed through the **foreign tax credit**, up to the Canadian tax on that income.",
        "**Superficial-loss rule:** buy the **same or identical** security within **30 days before or after** a loss sale, still own some 30 days after it, and the loss on the matching shares is **denied.** In a taxable account it shifts into the new shares' cost (deferred); buy them **inside your TFSA/RRSP and that loss is gone for good.** A spouse's purchase counts too. Selling part of a first purchase isn't caught by itself, according to a 2005 CRA letter, as long as nobody buys more within the 30 days.",
        "**Foreign-property reporting (T1135):** if the **total cost** of your foreign property — e.g. U.S. stocks in a **non-registered** account — tops **CAD $100,000** at any point in the year, you must file **Form T1135.** Registered accounts don't count. What matters is where the company is resident, not the currency or exchange. Shares of a Canadian company count only if they're held outside Canada. Canadian Depositary Receipts (CDRs) trade in Canada, but CIBC says its CDRs are foreign property.",
        "**Return of capital (ROC):** ETFs and REITs that are trusts report ROC on the **T3 slip, box 42**. It isn't taxed when paid, but it **reduces your ACB**. If ACB goes below zero, the negative amount is a **capital gain** that year and your ACB resets to zero. Reinvested distributions are still taxable and must be reported.",
        "**Not tax advice.** Rates and rules change yearly and depend on your situation — confirm with the **CRA** and a **CPA** before filing."
    ])

    static let evaluationTopics: [Topic] = [
        Topic(title: "Understand the business", icon: "building.2.fill", points: [
            "**What does the company actually sell, and how does it make money?** If you can't explain it simply, that's a red flag.",
            "**Durable advantage (moat):** brand, scale, network effects, switching costs, or low-cost production that keeps competitors out.",
            "**Industry & cycle:** banks, energy and miners (much of the TSX) move with interest rates and commodity prices — know what drives the sector."
        ]),
        Topic(title: "Valuation — is the price reasonable?", icon: "tag.fill", points: [
            "**P/E ratio:** price relative to earnings. Compare it to the company's own history *and* to peers — a '20' means little without context.",
            "**PEG ratio:** P/E adjusted for growth. Around 1 or below can signal growth isn't fully priced in.",
            "**Price/Book & Price/Sales:** useful for banks, insurers and unprofitable growth names where P/E breaks down.",
            "**A great company at a bad price is a bad investment.** Valuation is how you avoid overpaying.",
            "**ETF prices can drift from NAV.** NAV is the fund's value per unit, struck once a day after the close. The price can trade at a premium or a discount to it. Designated brokers can create or redeem large blocks of units, which pulls the price back. That link is weaker in illiquid funds and in volatile markets.",
            "**Check the spread and volume before buying a thinly traded ETF.** A wide gap between the bid and ask makes a market order cost more than the quoted price."
        ]),
        Topic(title: "Financial health", icon: "heart.text.square.fill", points: [
            "**Debt:** check debt-to-equity and whether earnings comfortably cover interest. High debt is dangerous when rates rise.",
            "**Cash flow:** free cash flow matters more than headline earnings — it's harder to fake.",
            "**Liquidity:** can it fund operations without constantly raising money or diluting shareholders?"
        ]),
        Topic(title: "Profitability & returns", icon: "percent", points: [
            "**Margins:** higher and stable net/operating margins signal pricing power and efficiency.",
            "**Return on equity (ROE) / invested capital (ROIC):** how well management turns capital into profit. Consistently >10–15% is strong.",
            "**Trend matters:** are margins and returns improving or deteriorating over several years?"
        ]),
        Topic(title: "Growth", icon: "chart.line.uptrend.xyaxis", points: [
            "**Revenue and earnings growth** over multiple years, not one quarter.",
            "**Quality of growth:** organic and profitable beats growth bought with debt or endless share issuance.",
            "**Runway:** is the market still expanding, or is the company fighting for a shrinking pie?"
        ]),
        Topic(title: "Dividends & shareholder returns", icon: "dollarsign.circle.fill", points: [
            "**Yield** is attractive (many TSX blue chips pay well), but check the **payout ratio** — a yield funded by debt isn't safe.",
            "**Track record:** a long history of maintaining/raising the dividend signals discipline.",
            "**Buybacks** can boost per-share value when done at sensible prices.",
            "**Fund yields can include return of capital.** That part isn't income now. It lowers your cost base, so check the T3 slip before counting a fund's whole payout as yield."
        ]),
        Topic(title: "Risk & position sizing", icon: "shield.lefthalf.filled", points: [
            "**Diversify:** don't let one stock or one sector dominate your portfolio.",
            "**Volatility (beta):** know how much the stock swings versus the market before you size a position.",
            "**Know your thesis and your exit:** write down why you're buying and what would make you sell.",
            "**Time horizon & currency:** TSX stocks trade in CAD — consider FX if you think in USD."
        ]),
        Topic(title: "Timing & sentiment (secondary)", icon: "clock.fill", points: [
            "**Technicals** (trend, moving averages, RSI/MACD) help with *entry timing* — they don't tell you if the business is good.",
            "**Use them as a tiebreaker,** not the whole decision. This app's Technical Rating is a technical reading.",
            "**Beware the news cycle:** price already reflects what everyone knows. Edge comes from a differentiated, well-reasoned view."
        ]),
        Topic(title: "Chart signals — objective, not patterns", icon: "waveform.path.ecg", points: [
            "**These are rule-based readings from price & volume** — *not* subjective shapes like head-and-shoulders or cup-and-handle (which are noisy and weakly predictive). The detail screen's **Chart Signals** card surfaces them, and none feed the Score.",
            "**Golden / death cross:** the 50-day average crossing **above** (golden, bullish) or **below** (death, bearish) the 200-day — a slow but widely-watched trend signal.",
            "**52-week high / low:** where price sits in its yearly range. New highs show strength, new lows weakness — neither is a buy or sell on its own.",
            "**Trend structure:** higher-highs + higher-lows = uptrend; lower-highs + lower-lows = downtrend; mixed = ranging.",
            "**Support & resistance:** recent swing lows (floors) and highs (ceilings) where price has turned before.",
            "**Volume spikes & gaps:** unusually heavy volume or an opening gap usually marks news — *confirmation* of a move, not a reason on its own."
        ]),
        Topic(title: "Factor profile: what each measure asks", icon: "chart.bar.doc.horizontal", points: [
            "**Value (book-to-market):** book equity against market value. Cheaper stocks have historically tended to do better over long periods, though they can lag for years.",
            "**Profitability (gross profit ÷ assets):** how much gross profit each dollar of assets earns. Higher profitability has tended to go with better returns.",
            "**Accruals:** profit that isn't yet backed by cash. High accruals have tended to reverse, so lower is better.",
            "**Momentum (≈12-1) and volatility:** older studies found that past-year winners kept rising for a while and that steadier stocks held up better. In the app's own 20-year TSX test, momentum gave no clear edge and steadier stocks returned less.",
            "**Raw values for one stock aren't a verdict.** The Ideas tab's Factor ranking scores the TSX universe. Each factor is a percentile among the ranked names (100 is the best), and the score averages the factors a name has, with at least three of five needed. Informational only, and not part of the Stock Watcher Score."
        ]),
        Topic(title: "Cash yields: free cash flow and shareholder yield", icon: "banknote", points: [
            "**Free cash flow yield = free cash flow ÷ market value.** It's the cash the business generates each year, relative to what the market charges for the whole company.",
            "**Shareholder yield = (dividends + buybacks) ÷ market value.** It counts the cash returned to shareholders, including buybacks, which dividend yield alone misses.",
            "**Cash-based, so no EBIT question.** Both use cash flow and share data, not operating profit, which is harder to define consistently across companies.",
            "**Cash can be lumpy.** A single year can be unusually high or low, so check several years before relying on one.",
            "**Informational only.** Neither is part of the Stock Watcher Score."
        ]),
        Topic(title: "Magic Formula: cheap and productive", icon: "wand.and.stars", points: [
            "**Ranks companies two ways:** earnings yield (operating profit against what the whole company costs) and return on capital (profit earned on the capital the business uses). Good on both ranks higher.",
            "**Earnings yield = EBIT ÷ enterprise value.** Enterprise value is market value plus debt minus cash. Here EBIT is pre-tax income plus interest, and market value is price times diluted shares.",
            "**Return on capital = EBIT ÷ (working capital excluding cash and current debt + net PP&E).**",
            "**A screen, not a verdict.** It surfaces cheap, productive companies for a closer look, and results can lag for years.",
            "**Greenblatt tested it on U.S. stocks and left out utilities and financials.** This ranking leaves out financials but keeps utilities, so treat it as a starting point."
        ]),
        Topic(title: "Piotroski F-Score: a nine-point health check", icon: "checklist", points: [
            "**Nine yes/no tests** across profitability (positive ROA and cash flow, rising ROA, cash flow above earnings), leverage (debt falling), liquidity (current ratio rising), dilution (no new shares), and efficiency (gross margin and asset turnover rising).",
            "**Read it as a health check, not a buy signal.** A common reading is 8–9 as strong and 0–2 as weak. A low score is a reason to ask why, not a verdict.",
            "**It compares the latest year with the years before it,** so it needs two or three years of statements. Tests without that history are left out of the count.",
            "**Not used for banks or insurers,** where leverage and liquidity don't mean the same thing, or for funds. The app says \u{201C}not applicable\u{201D} for those.",
            "**The original research leaned on cheap, high book-to-market stocks,** so treat the score as a screen, not a proven forecast."
        ]),
        Topic(title: "Altman Z″: a bankruptcy-risk screen", icon: "shield.lefthalf.filled", points: [
            "**Combines four balance-sheet and profit ratios into one number:** working capital, retained earnings, operating profit (EBIT), and book equity against liabilities. This version is for non-manufacturers.",
            "**Zones:** above 2.6 is safe, 1.1 to 2.6 is grey, and below 1.1 is distress. A distress reading is a reason to look at the balance sheet, not a forecast of bankruptcy.",
            "**EBIT here is pre-tax income plus interest expense.** When other income is a large share of EBIT, the score is flagged, because non-operating items are inflating it.",
            "**Not used for banks, insurers, utilities, REITs, pipelines, telecoms, or funds.** Steady, debt-heavy companies score as distressed even when healthy. The app says \u{201C}not applicable\u{201D} for those.",
            "**Informational only.** It isn't part of the Stock Watcher Score."
        ]),
        Topic(title: "Quant checks: what they measure", icon: "function", points: [
            "**Graham Number:** √(22.5 × EPS × book value per share). A conservative ceiling from Benjamin Graham's defensive-investor work. It applies only to profitable companies and ignores growth, so a price above it is not automatically expensive.",
            "**Momentum (≈12-1):** older studies found that past-year winners kept rising for a while. In the app's own 20-year TSX test, it gave no clear edge. The app shows about 11 months, because its data window is one year, against the TSX Composite.",
            "**Volatility & drawdown:** how far a price typically swings in a year, and how far it has fallen from its high. Know both before sizing a position.",
            "**Return ÷ volatility:** a rough reward-per-risk read. It is not the Sharpe ratio, which also subtracts a risk-free rate.",
            "**Liquidity:** average daily value traded. Thinly traded stocks can be hard to sell at a fair price.",
            "**Sector P/E:** compares valuation with same-sector TSX names. Sectors here are broad, so treat it as context.",
            "**Withholding:** U.S. dividends have about 15% withheld at source. A TFSA generally can't recover it. Held directly in an RRSP, U.S. dividends are generally exempt.",
            "**These are informational.** None is part of the Stock Watcher Score, and none is a buy or sell signal on its own."
        ]),
        Topic(title: "Market mood & fear (VIX)", icon: "gauge.medium", points: [
            "**VIX is the \u{201C}fear gauge\u{201D}** — the S&P 500's expected 30-day volatility priced into options. It rises when investors get nervous and spikes when they panic.",
            "**Rough levels:** under ~15 calm, 15–20 normal, 20–28 guarded, 28–38 fearful, 38+ panic — the same bands the Ideas tab's Market Mood card uses.",
            "**It's market-wide, not per-stock.** It tells you the weather, not whether one company is a buy.",
            "**A very high VIX means big swings,** up and down. Some past spikes came near market lows and others came well before them, so it doesn't time a bottom.",
            "**It's not the only signal.** Also watch the put/call ratio, the CNN Fear & Greed Index, widening credit spreads, weak market breadth, and money fleeing into gold and bonds.",
            "**Use it as context, not a trigger:** it frames how stressed the whole market is, which can inform position sizing and whether to wait for calmer conditions.",
            "**Watch the direction:** a falling VIX (green on the Market Mood card) means fear is easing; a rising one means it's building."
        ])
    ]

    /// A group of topics on the screen, in reading order.
    struct TopicSection: Identifiable {
        let id = UUID()
        let title: String
        let topics: [Topic]
    }

    /// How the app's Technical Rating works, shown as a topic.
    static let ratingTopic = Topic(title: "How this app's rating works", icon: "chart.bar.fill", points: [
        "The **Technical Rating** aggregates 13 oscillators (RSI, MACD, Stochastic, CCI, ADX and more) and up to 15 moving averages into a single reading — the same methodology TradingView uses. Each indicator votes Up, Down or Neutral; the votes are averaged and bucketed into **Strong downtrend → Strong uptrend**.",
        "**Short-term and long-term trend** are separate from the rating. Short-term compares the price and its 10-day average with the 20-day average. Long-term compares the price and its 50-day average with the 200-day average. Both above is **Up**, both below is **Down**, and anything else is **Mixed**. They describe where the price has been, and aren't a reason to buy or sell.",
        "**The rating's direction changes often.** On this app's TSX stocks from 2006 to 2026 it changed about 50 times a year per stock, and about 7 in 10 of those changes went back within 10 trading days. The stock page shows how often it changed lately.",
        "It is a **momentum/trend signal computed from price only**. It does *not* read the balance sheet. Pair it with the **Fundamentals** section and the checklist above before acting.",
        "**It describes, it doesn't predict.** In a 20-year test on this app's TSX stocks, stocks rated an uptrend did no better over the next month than stocks rated a downtrend. Possible Outcomes, which shows how far a price could move, held up better in the same kind of test."
    ])

    /// The screen's sections, in reading order. Topics are looked up by title.
    static let sections: [TopicSection] = [
        TopicSection(title: "Start here", topics: [dayTrading, whenTaxed, caTaxes]),
        TopicSection(title: "Is the business good?", topics: named([
            "Understand the business", "Financial health", "Profitability & returns", "Growth",
            "Dividends & shareholder returns"
        ])),
        TopicSection(title: "Is the price right?", topics: named([
            "Valuation — is the price reasonable?", "Cash yields: free cash flow and shareholder yield"
        ])),
        TopicSection(title: "Managing the position", topics: named([
            "Risk & position sizing", "Timing & sentiment (secondary)",
            "Chart signals — objective, not patterns", "Market mood & fear (VIX)"
        ])),
        TopicSection(title: "The app's tools", topics: named([
            "Factor profile: what each measure asks", "Magic Formula: cheap and productive",
            "Piotroski F-Score: a nine-point health check", "Altman Z″: a bankruptcy-risk screen",
            "Quant checks: what they measure"
        ]) + [ratingTopic])
    ]

    /// The evaluation topics with these titles, in the order given.
    private static func named(_ titles: [String]) -> [Topic] {
        titles.compactMap { title in evaluationTopics.first { $0.title == title } }
    }

    static let disclaimer = """
    Educational content only — not financial or investment advice. Investing involves risk, including loss of principal. Do your own research and consider a licensed advisor.
    """
}
