import SwiftUI

// The pages behind the Portfolio screen's rows. They share its model, so nothing is loaded twice.

/// What the holdings should pay in a year, in total and one by one.
struct DividendsPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            let summary = model.dividends
            if summary.lines.isEmpty {
                Text("No dividend data yet. Holdings with a price appear here.")
                    .font(.footnote).foregroundStyle(.soft)
                    .cardRow(first: true, last: true)
            } else {
                Section {
                    FigureRow("Expected dividends a year", Fmt.money(summary.totalGrossCAD)).cardRow(first: true)
                    FigureRow("Withheld at source", Fmt.money(-summary.totalWithholdingCAD)).cardRow()
                    if summary.totalCreditableCAD > 0 {
                        FigureRow("Of that, usually claimable", Fmt.money(summary.totalCreditableCAD)).cardRow()
                    }
                    FigureRow("After withholding", Fmt.money(summary.totalNetCAD)).cardRow(last: summary.missingTaxNote == nil)
                    if let note = summary.missingTaxNote {
                        Text(note).font(.footnote).foregroundStyle(.soft).cardRow(last: true)
                    }
                } footer: {
                    Text("Yahoo's annual rate or yield, or else the last year's recorded dividends.")
                }
                Section {
                    ForEach(Array(summary.lines.enumerated()), id: \.offset) { index, line in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(line.symbol).font(.headline)
                                Spacer()
                                Text(Fmt.money(line.annualNetCAD))
                                    .font(.subheadline.monospacedDigit())
                            }
                            Text(line.nextExDividend.map { DividendCalendar.exDividendText($0, now: Date()) } ?? "No ex-dividend date listed")
                                .font(.footnote).foregroundStyle(.soft)
                            if let exDate = line.nextExDividend, let last = DividendCalendar.lastDayToBuy(symbol: line.symbol, exDate: exDate, now: Date()) {
                                Text("Last day to buy \(Fmt.date(last))")
                                    .font(.footnote).foregroundStyle(.soft)
                            }
                            Text(line.withholdingNote)
                                .font(.footnote).foregroundStyle(.soft)
                        }
                        .cardRow(first: index == 0, last: index == summary.lines.count - 1)
                    }
                } header: {
                    Text("By holding, after withholding").textCase(nil)
                } footer: {
                    Text("Withholding uses each holding's account, or the account in Settings when a holding has none. Figures are estimates from the annual dividend rate.")
                }
            }
        }
        .navigationTitle("Dividends")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The tax checks, built from the trade log.
struct TaxChecksPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            Section {
                let peaks = model.foreignPeaks
                if peaks.isEmpty {
                    FigureRow("Foreign property (T1135)", "No foreign trades in the log").cardRow(first: true)
                } else {
                    let years = peaks.keys.sorted()
                    ForEach(years, id: \.self) { year in
                        let peak = peaks[year] ?? 0
                        VStack(alignment: .leading, spacing: 2) {
                            FigureRow("\(year) peak cost", Fmt.money(peak))
                            if peak > TradeLedger.t1135Threshold {
                                CautionNote("Over $100,000 at some point in \(year). Check whether Form T1135 applies.")
                            }
                        }
                        .cardRow(first: year == years.first)
                    }
                }

                ForEach(model.realized, id: \.year) { gains in
                    FigureRow("\(gains.year) net gain or loss", Fmt.signedMoney(gains.netCAD)).cardRow()
                    FigureRow("\(gains.year) taxable part", Fmt.signedMoney(gains.taxableCAD)).cardRow()
                }

                ForEach(model.superficial, id: \.sale.tradeID) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        FigureRow("Possible superficial loss: \(item.sale.symbol)", Fmt.signedMoney(item.sale.gainCAD))
                        CautionNote("Denied on \(item.deniedShares.formatted()) of \(item.sale.shares.formatted()) shares, \(Fmt.money(item.deniedLossCAD)) of the loss.")
                        if item.addedToCostCAD > 0 {
                            CautionNote("\(Fmt.money(item.addedToCostCAD)) is added to the cost of the non-registered replacement shares.")
                        }
                        if item.countsOlderRegisteredShares {
                            CautionNote("Some of this is matched by older shares in a registered account. The CRA may count those, and that part couldn't be recovered. Confirm with a CPA.")
                        }
                        if item.replacedInRegisteredAccount {
                            CautionNote("The part matched by shares in a registered account is lost for good.")
                        }
                    }
                    .cardRow()
                }

                ForEach(model.taxLoss, id: \.symbol) { candidate in
                    VStack(alignment: .leading, spacing: 2) {
                        FigureRow("Possible tax-loss sale: \(candidate.symbol)", Fmt.signedMoney(candidate.unrealizedLossCAD))
                        if candidate.recentBuy {
                            CautionNote("You bought shares in the last 30 days and would still hold some in another account after this sale, so the loss could be denied.")
                        }
                    }
                    .cardRow()
                }

                NavigationLink("Tickers and residency") { TaxListingsView(model: model) }
                    .cardRow(last: true)
            } footer: {
                Text("Sales count in the year they settle, and a loss isn't final until 30 days after the sale. Use these checks for review, not as tax advice.")
            }
            Section {
                // In a stack, so opening it grows one row instead of adding a second box.
                VStack { MoreInfo(title: "What these checks can and can't see") {
                    Text("Built from the trade log only, in CAD at the rates you entered. Sales count in the year they settle, as investment gains at the one-half rate. Losses aren't carried back or forward. A loss isn't final until 30 days after the sale. These checks can't see a spouse's or company's accounts, an FHSA, options, shares moved between accounts, or trades you didn't log. Use them for review, not as tax advice.")
                        .font(.footnote).foregroundStyle(.soft)
                } }
                .cardRow(first: true, last: true)
            }
        }
        .navigationTitle("Tax checks")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every recorded trade, newest first. Swipe to delete.
struct TradeLogPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            let sorted = model.trades.sorted { $0.date > $1.date }
            Section {
                if sorted.isEmpty {
                    Text("No trades yet. Tap + to record one. Holdings still show from the Watchlist.")
                        .font(.footnote).foregroundStyle(.soft)
                        .cardRow(first: true, last: true)
                }
                ForEach(sorted) { trade in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(tradeKind(trade)) \(trade.symbol)")
                                .font(.headline)
                            Spacer()
                            Text(Fmt.date(trade.date)).font(.footnote).foregroundStyle(.soft)
                        }
                        Text(tradeDetail(trade))
                            .font(.footnote).foregroundStyle(.soft)
                    }
                    .cardRow(first: trade.id == sorted.first?.id, last: trade.id == sorted.last?.id)
                }
                .onDelete { offsets in
                    for index in offsets {
                        model.removeTrade(id: sorted[index].id)
                    }
                }
            }
        }
        .navigationTitle("Trade log")
        .navigationBarTitleDisplayMode(.inline)
        .addTradeButton(model)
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
        case .returnOfCapital: return "\(Fmt.money(trade.price)) in total · \(trade.account.title)"
        case nil:
            return "\(trade.shares.formatted()) at \(trade.price.formatted()) \(trade.currency) · \(trade.account.title)\(trade.setup.map { " · \($0)" } ?? "")"
        }
    }
}

/// Holdings compared with the trade log, and the ways to fix a gap.
struct ReconciliationPage: View {
    @ObservedObject var model: PortfolioViewModel
    /// The mismatch the user is asked to confirm before a holding is changed.
    @State private var pendingUpdate: ReconciliationItem?
    /// The prefilled trade to check and save for a gap in the log.
    @State private var draftToAdd: TradeDraft?

    var body: some View {
        List {
            let items = model.reconciliation
            if !items.isEmpty || !model.trades.isEmpty || !model.holdings.isEmpty {
                Section {
                    if items.isEmpty {
                        Text("Holdings and the trade log agree.")
                            .font(.footnote).foregroundStyle(.soft)
                            .cardRow(first: true, last: true)
                    }
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reconciliationTitle(item))
                                .font(.headline)
                            Text(reconciliationDetail(item))
                                .font(.footnote).foregroundStyle(.soft)
                            reconciliationActions(item)
                        }
                        .padding(.vertical, 2)
                        .cardRow(first: item.id == items.first?.id, last: item.id == items.last?.id)
                    }
                } footer: {
                    Text("Compared one account at a time. Nothing changes until you confirm. A prefilled trade has a placeholder date, which you must replace with the real purchase date.")
                }
            }
        }
        // Reads the holdings again after "Set account" comes back from the stock's screen.
        .onAppear { model.onAppear() }
        .navigationTitle("Holdings vs log")
        .navigationBarTitleDisplayMode(.inline)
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
    }

    @ViewBuilder
    private func reconciliationActions(_ item: ReconciliationItem) -> some View {
        let suggested = Reconciliation.draft(for: item, holdings: model.holdings, trades: model.trades, now: Date())
        let canUpdate = [ReconciliationKind.noHolding, .sharesDiffer, .noTrades].contains(item.kind)
        if suggested != nil || canUpdate || item.kind == .accountNotSet {
            VStack(alignment: .leading) {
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
            .font(.subheadline)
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
}

/// How the buys with a setup did against XIC.TO.
struct DecisionRecordPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            Section {
                Button {
                    Task { await model.measureDecisions() }
                } label: {
                    Label(model.decisionRows == nil ? "Measure setups" : "Measure again",
                          systemImage: "chart.bar.xaxis")
                }
                .disabled(model.isMeasuring)
                .cardRow(first: true)

                if model.isMeasuring {
                    ProgressView().cardRow(last: true)
                } else if let rows = model.decisionRows {
                    if rows.isEmpty {
                        Text("No buys with a setup have a finished window yet. Results need at least one complete month after the buy.")
                            .font(.footnote).foregroundStyle(.soft)
                            .cardRow(last: true)
                    }
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(row.setup) · \(row.trades) trade\(row.trades == 1 ? "" : "s")")
                                .font(.headline)
                            Text("Stocks \(signed(row.averageReturn)) vs XIC.TO \(signed(row.averageBenchmark)), excess \(signed(row.averageExcess))")
                                .font(.subheadline.monospacedDigit())
                            Text("Beat XIC.TO in \(Fmt.percentFromFraction(row.beatBenchmark, decimals: 0)) of these trades")
                                .font(.footnote).foregroundStyle(.soft)
                        }
                        .cardRow(last: row.id == rows.last?.id)
                    }
                } else {
                    Text("Compares each setup with XIC.TO from the month of the buy. One request per traded name.")
                        .font(.footnote).foregroundStyle(.soft)
                        .cardRow(last: true)
                }
            } footer: {
                Text("Stock returns are in each stock's own currency, and XIC.TO is in CAD. Samples are small, so read them as a log of your own choices, not as proof of a setup.")
            }
        }
        .navigationTitle("Decision record")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func signed(_ fraction: Double) -> String {
        String(format: "%+.1f%%", fraction * 100)
    }
}

/// A note on how each holding's account is taxed.
struct PlacementPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            let hints = model.placementHints
            if !hints.isEmpty {
                Section {
                    ForEach(hints) { hint in
                        VStack(alignment: .leading, spacing: 2) {
                            Text([hint.symbol, hint.account?.title].compactMap { $0 }.joined(separator: " · ")).font(.headline)
                            Text(hint.text)
                                .font(.footnote)
                                .foregroundStyle(hint.review ? Tone.caution : Tone.soft)
                        }
                        .cardRow(first: hint.id == hints.first?.id, last: hint.id == hints.last?.id)
                    }
                } footer: {
                    Text("Placement notes come from each holding's account. Set the account on the stock's Position editor.")
                }
            }
        }
        .navigationTitle("Account placement")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The trading figures the CRA may look at, for the last 12 months.
struct TradingPatternPage: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            let patterns = model.tradingPatterns
            if !patterns.isEmpty {
                Section {
                    // The raw figures always show, whether or not a flag fires, so the numbers behind a flag are visible.
                    ForEach(patterns) { pattern in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pattern.account.title).font(.headline)
                            FigureRow("Trades", "\(pattern.trades)")
                            FigureRow("Shares sold", pattern.soldShares.formatted())
                            FigureRow("Average days held",
                                    pattern.averageDaysHeld.map { "\(Int($0.rounded()))" } ?? "No sales")
                            FigureRow("Sold shares held under 30 days",
                                    pattern.shareHeldUnder30Days.map { Fmt.percentFromFraction($0, decimals: 0) } ?? "No sales")
                            ForEach(pattern.flags, id: \.self) { flag in
                                CautionNote(flag)
                            }
                        }
                        .cardRow(first: pattern.id == patterns.first?.id)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Factors this log can't measure. Review them yourself:")
                            .font(.subheadline.weight(.semibold))
                        ForEach(TradingPattern.unmeasuredFactors, id: \.self) { factor in
                            Text("• \(factor)").font(.footnote).foregroundStyle(.soft)
                        }
                    }
                    .cardRow(last: true)
                } header: {
                    Text("Last 12 months")
                } footer: {
                    Text("The flags are the app's own choice, and the CRA sets no number. No single factor decides whether trading is a business, and the whole picture does. This is a pattern to review, not a verdict.")
                }
            }
        }
        .navigationTitle("Trading pattern")
        .navigationBarTitleDisplayMode(.inline)
    }
}
