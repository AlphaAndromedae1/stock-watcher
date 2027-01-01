import SwiftUI

/// The portfolio screen: risk, dividends, the tax checks built from the trade log, the decision record, and the
/// trade log itself. Holdings and the trade log stay on this phone. Everything here is informational and is
/// never part of the Stock Watcher Score.
struct PortfolioView: View {
    @StateObject private var model = PortfolioViewModel()
    @State private var showingAddTrade = false
    /// The mismatch the user is asked to confirm before a holding is changed.
    @State private var pendingUpdate: ReconciliationItem?
    /// The prefilled trade to check and save for a gap in the log.
    @State private var draftToAdd: TradeDraft?

    var body: some View {
        List {
            riskSection
            dividendSection
            placementSection
            taxSection
            patternSection
            decisionSection
            reconciliationSection
            tradesSection
            disclaimerSection
        }
        .navigationTitle("Portfolio")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddTrade = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddTrade) {
            NavigationStack {
                AddTradeView(onSave: { trade in
                    model.addTrade(trade)
                    showingAddTrade = false
                }, onCancel: {
                    showingAddTrade = false
                })
            }
        }
        .sheet(item: $draftToAdd) { draft in
            NavigationStack {
                AddTradeView(draft: draft, onSave: { trade in
                    model.addTrade(trade)
                    draftToAdd = nil
                }, onCancel: {
                    draftToAdd = nil
                })
            }
        }
        .confirmationDialog("Update the holding from the trade log?",
                            isPresented: Binding(get: { pendingUpdate != nil },
                                                 set: { if !$0 { pendingUpdate = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingUpdate) { item in
            Button("Update holding") {
                pendingUpdate = nil
                Task { await model.adoptLog(item) }
            }
            Button("Cancel", role: .cancel) { pendingUpdate = nil }
        } message: { item in
            Text(updateMessage(item))
        }
        .task {
            model.onAppear()
            await model.refresh()
        }
        .refreshable { await model.refresh(force: true) }
    }

    // MARK: Risk

    @ViewBuilder
    private var riskSection: some View {
        Section {
            if let risk = model.risk {
                infoRow("Value in CAD", Fmt.price(risk.totalCAD, currency: "CAD"))
                infoRow("Listed outside CAD", Fmt.percentFromFraction(risk.nonCADWeight, decimals: 0))
                if let symbol = risk.largestSymbol {
                    infoRow("Largest holding", "\(symbol) · \(Fmt.percentFromFraction(risk.largestWeight, decimals: 0))")
                }
                ForEach(risk.sectors, id: \.sector) { share in
                    infoRow(share.sector, Fmt.percentFromFraction(share.weight, decimals: 0))
                }
                if !risk.concentratedSectors.isEmpty {
                    let names = risk.concentratedSectors.map { $0.sector }.joined(separator: ", ")
                    Text("Over \(Int(PortfolioRisk.sectorThreshold * 100))% in one sector: \(names).")
                        .font(.caption).foregroundStyle(.orange)
                }
                if risk.oversizedPosition {
                    Text("One holding is over \(Int(PortfolioRisk.positionThreshold * 100))% of the portfolio.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let fall = risk.approximateDrawdown {
                    infoRow("Worst 1-year fall (rough)", Fmt.percentFromFraction(fall, decimals: 1))
                    Text("Each holding's worst fall over the last year, times its weight, added together. A holding with no price history adds nothing, so the total can read low. The falls didn't happen on the same dates, so this is a rough guide.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else if model.holdings.isEmpty {
                Text("Add a holding to see its risk here.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Loading prices. Holdings with no price or currency rate are left out of the totals.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !model.unpriced.isEmpty {
                Text("Left out of the totals for lack of a price or currency rate: \(model.unpriced.joined(separator: ", ")).")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } header: {
            Text("Risk")
        }
    }

    // MARK: Dividends

    @ViewBuilder
    private var dividendSection: some View {
        let summary = model.dividends
        Section {
            if summary.lines.isEmpty {
                Text("No dividend data yet. Holdings with a price appear here.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                infoRow("Expected dividends a year", Fmt.price(summary.totalGrossCAD, currency: "CAD"))
                infoRow("Withheld at source", Fmt.price(-summary.totalWithholdingCAD, currency: "CAD"))
                if summary.totalCreditableCAD > 0 {
                    infoRow("Of that, usually claimable", Fmt.price(summary.totalCreditableCAD, currency: "CAD"))
                }
                infoRow("After withholding", Fmt.price(summary.totalNetCAD, currency: "CAD"))
                Text("Yahoo's annual rate or yield, or else the last year's recorded dividends.")
                    .font(.caption2).foregroundStyle(.secondary)
                // Position-based IDs: the same stock held in two accounts gives two lines with one symbol.
                ForEach(Array(summary.lines.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(line.symbol).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(Fmt.price(line.annualNetCAD, currency: "CAD"))
                                .font(.caption.monospacedDigit())
                        }
                        Text(line.nextExDividend.map { DividendCalendar.exDividendText($0, now: Date()) } ?? "No ex-dividend date listed")
                            .font(.caption2).foregroundStyle(.secondary)
                        if let exDate = line.nextExDividend, let last = DividendCalendar.lastDayToBuy(symbol: line.symbol, exDate: exDate, now: Date()) {
                            Text("Last day to buy \(Fmt.date(last))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(line.withholdingNote)
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text("Withholding uses each holding's account, or the account in Settings when a holding has none. Figures are estimates from the annual dividend rate.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } header: {
            Text("Dividends")
        }
    }

    // MARK: Account placement

    @ViewBuilder
    private var placementSection: some View {
        let hints = model.placementHints
        if !hints.isEmpty {
            Section {
                ForEach(hints) { hint in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hint.symbol).font(.subheadline.weight(.medium))
                        Text(hint.text)
                            .font(.caption2)
                            .foregroundStyle(hint.review ? Color.orange : Color.secondary)
                    }
                }
            } header: {
                Text("Account placement")
            } footer: {
                Text("Placement notes come from each holding's account. Set the account on the stock's Position editor.")
            }
        }
    }

    // MARK: Tax checks

    @ViewBuilder
    private var taxSection: some View {
        Section {
            let peaks = model.foreignPeaks
            if peaks.isEmpty {
                infoRow("Foreign property (T1135)", "No foreign trades in the log")
            } else {
                ForEach(peaks.keys.sorted(), id: \.self) { year in
                    let peak = peaks[year] ?? 0
                    VStack(alignment: .leading, spacing: 2) {
                        infoRow("\(year) peak cost", Fmt.price(peak, currency: "CAD"))
                        if peak > TradeLedger.t1135Threshold {
                            Text("Over $100,000 at some point in \(year). Check whether Form T1135 applies.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }

            ForEach(model.realized, id: \.year) { gains in
                infoRow("\(gains.year) net gain or loss", Fmt.signedMoney(gains.netCAD))
                infoRow("\(gains.year) taxable part", Fmt.signedMoney(gains.taxableCAD))
            }

            ForEach(model.superficial, id: \.sale.tradeID) { item in
                VStack(alignment: .leading, spacing: 2) {
                    infoRow("Possible superficial loss: \(item.sale.symbol)", Fmt.signedMoney(item.sale.gainCAD))
                    Text("Denied on \(item.deniedShares.formatted()) of \(item.sale.shares.formatted()) shares, \(Fmt.price(item.deniedLossCAD, currency: "CAD")) of the loss.")
                        .font(.caption2).foregroundStyle(.orange)
                    if item.addedToCostCAD > 0 {
                        Text("\(Fmt.price(item.addedToCostCAD, currency: "CAD")) is added to the cost of the non-registered replacement shares.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    if item.countsOlderRegisteredShares {
                        Text("Some of this is matched by older shares in a registered account. The CRA may count those, and that part couldn't be recovered. Confirm with a CPA.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    if item.replacedInRegisteredAccount {
                        Text("The part matched by shares in a registered account is lost for good.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
            }

            ForEach(model.taxLoss, id: \.symbol) { candidate in
                VStack(alignment: .leading, spacing: 2) {
                    infoRow("Possible tax-loss sale: \(candidate.symbol)", Fmt.signedMoney(candidate.unrealizedLossCAD))
                    if candidate.recentBuy {
                        Text("You bought shares in the last 30 days and would still hold some in another account after this sale, so the loss could be denied.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
            }

            NavigationLink("Tickers and residency") { TaxListingsView(model: model) }
        } header: {
            Text("Tax checks")
        } footer: {
            Text("Built from the trade log only, in CAD at the rates you entered. Sales count in the year they settle, as investment gains at the one-half rate. Losses aren't carried back or forward. A loss isn't final until 30 days after the sale. These checks can't see a spouse's or company's accounts, an FHSA, options, shares moved between accounts, or trades you didn't log. Use them for review, not as tax advice.")
        }
    }

    // MARK: Trading pattern

    @ViewBuilder
    private var patternSection: some View {
        let patterns = TradingPattern.summarize(trades: model.trades, now: Date())
        if !patterns.isEmpty {
            Section {
                // The raw figures always show, whether or not a flag fires, so the numbers behind a flag are visible.
                ForEach(patterns) { pattern in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pattern.account.title).font(.subheadline.weight(.medium))
                        infoRow("Trades", "\(pattern.trades)")
                        infoRow("Shares sold", pattern.soldShares.formatted())
                        infoRow("Average days held",
                                pattern.averageDaysHeld.map { "\(Int($0.rounded()))" } ?? "No sales")
                        infoRow("Sold shares held under 30 days",
                                pattern.shareHeldUnder30Days.map { Fmt.percentFromFraction($0, decimals: 0) } ?? "No sales")
                        ForEach(pattern.flags, id: \.self) { flag in
                            Text(flag).font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Factors this log can't measure. Review them yourself:")
                        .font(.caption.weight(.semibold))
                    ForEach(TradingPattern.unmeasuredFactors, id: \.self) { factor in
                        Text("• \(factor)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Trading pattern, last 12 months")
            } footer: {
                Text("The flags are the app's own choice, and the CRA sets no number. No single factor decides whether trading is a business, and the whole picture does. This is a pattern to review, not a verdict.")
            }
        }
    }

    // MARK: Decision record

    @ViewBuilder
    private var decisionSection: some View {
        Section {
            Button {
                Task { await model.measureDecisions() }
            } label: {
                Label(model.decisionRows == nil ? "Measure setups" : "Measure again",
                      systemImage: "chart.bar.xaxis")
            }
            .disabled(model.isMeasuring)

            if model.isMeasuring {
                ProgressView()
            } else if let rows = model.decisionRows {
                if rows.isEmpty {
                    Text("No buys with a setup have a finished window yet. Results need at least one complete month after the buy.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(row.setup) · \(row.trades) trade\(row.trades == 1 ? "" : "s")")
                            .font(.subheadline.weight(.medium))
                        Text("Stocks \(signed(row.averageReturn)) vs XIC.TO \(signed(row.averageBenchmark)), excess \(signed(row.averageExcess))")
                            .font(.caption.monospacedDigit())
                        Text("Beat XIC.TO in \(Fmt.percentFromFraction(row.beatBenchmark, decimals: 0)) of these trades")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Compares each setup with XIC.TO from the month of the buy. One request per traded name.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Decision record")
        } footer: {
            Text("Stock returns are in each stock's own currency, and XIC.TO is in CAD. Samples are small, so read them as a log of your own choices, not as proof of a setup.")
        }
    }

    // MARK: Trade log

    // MARK: Holdings vs trade log

    @ViewBuilder
    private var reconciliationSection: some View {
        let items = model.reconciliation
        if !items.isEmpty || !model.trades.isEmpty || !model.holdings.isEmpty {
            Section {
                if items.isEmpty {
                    Text("Holdings and the trade log agree.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reconciliationTitle(item))
                            .font(.subheadline.weight(.medium))
                        Text(reconciliationDetail(item))
                            .font(.caption).foregroundStyle(.secondary)
                        reconciliationActions(item)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Holdings vs trade log")
            } footer: {
                Text("Compared one account at a time. Nothing changes until you confirm. A prefilled trade has a placeholder date, which you must replace with the real purchase date.")
            }
        }
    }

    @ViewBuilder
    private func reconciliationActions(_ item: ReconciliationItem) -> some View {
        let suggested = Reconciliation.draft(for: item, holdings: model.holdings, trades: model.trades, now: Date())
        let canUpdate = [ReconciliationKind.noHolding, .sharesDiffer, .noTrades].contains(item.kind)
        if suggested != nil || canUpdate || item.kind == .accountNotSet {
            HStack {
                if let suggested {
                    Button(item.kind == .noTrades ? "Add opening trade" : "Add missing trade") {
                        draftToAdd = suggested
                    }
                }
                if canUpdate {
                    Button("Update holding from log") { pendingUpdate = item }
                }
                if item.kind == .accountNotSet {
                    NavigationLink("Set account") {
                        StockDetailView(symbol: item.symbol, name: TSXCatalog.name(for: item.symbol) ?? item.symbol)
                    }
                }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }

    private func reconciliationTitle(_ item: ReconciliationItem) -> String {
        let place = item.account.map { " · \($0.title)" } ?? ""
        return "\(item.symbol)\(place)"
    }

    private func reconciliationDetail(_ item: ReconciliationItem) -> String {
        let held = shareText(item.holdingShares)
        let logged = shareText(item.logShares)
        switch item.kind {
        case .noTrades:
            return "The holding shows \(held) shares, but the trade log has no trades here. Add the opening trade, or remove the holding if it's wrong."
        case .noHolding:
            return "The trade log shows \(logged) shares, but there's no holding here."
        case .sharesDiffer:
            return "The holding shows \(held) shares and the trade log shows \(logged)."
        case .tradesOversold:
            return "The log sells more shares than it buys here. Check for a missing or mistyped buy, or a sale dated before its purchase."
        case .accountNotSet:
            return "This holding has no account, so it can't be checked against the log. Use Set account to open the stock and choose its account."
        }
    }

    private func updateMessage(_ item: ReconciliationItem) -> String {
        let place = item.account?.title ?? "this account"
        if item.logShares > 1e-6 {
            return "Set \(item.symbol) in \(place) to \(shareText(item.logShares)) shares at the trade log's average cost. Your trade log isn't changed."
        }
        return "Remove the \(item.symbol) holding in \(place), since the trade log shows no shares. Your trade log isn't changed."
    }

    private func shareText(_ shares: Double) -> String {
        Fmt.number(shares, decimals: shares.rounded() == shares ? 0 : 2)
    }

    @ViewBuilder
    private var tradesSection: some View {
        let sorted = model.trades.sorted { $0.date > $1.date }
        Section {
            if sorted.isEmpty {
                Text("No trades yet. Tap + to record one. Holdings still show from the Watchlist.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sorted) { trade in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(tradeKind(trade)) \(trade.symbol)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(Fmt.date(trade.date)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(tradeDetail(trade))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                for index in offsets {
                    model.removeTrade(id: sorted[index].id)
                }
            }
        } header: {
            Text("Trade log")
        }
    }

    private var disclaimerSection: some View {
        Section {
            Text("Informational only, and not tax, investment, or financial advice. Tax checks are reminders to review with a CPA. Nothing here is part of the Stock Watcher Score.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: Helpers

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text(value).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func tradeKind(_ trade: TradeRecord) -> String {
        switch trade.action {
        case .split: return "Split"
        case .returnOfCapital: return "Return of capital"
        case nil: return trade.isBuy ? "Buy" : "Sell"
        }
    }

    private func tradeDetail(_ trade: TradeRecord) -> String {
        switch trade.action {
        case .split: return "\(trade.shares.formatted()) new shares for each old one · every account"
        case .returnOfCapital: return "\(Fmt.price(trade.price, currency: "CAD")) in total · \(trade.account.title)"
        case nil:
            return "\(trade.shares.formatted()) at \(trade.price.formatted()) \(trade.currency) · \(trade.account.title)\(trade.setup.map { " · \($0)" } ?? "")"
        }
    }

    private func signed(_ fraction: Double) -> String {
        String(format: "%+.1f%%", fraction * 100)
    }
}
