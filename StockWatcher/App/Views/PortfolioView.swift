import SwiftUI

/// The portfolio screen: risk, dividends, the tax checks built from the trade log, the decision record, and the
/// trade log itself. Holdings and the trade log stay on this phone. Everything here is informational and is
/// never part of the Stock Watcher Score.
struct PortfolioView: View {
    @StateObject private var model = PortfolioViewModel()
    @State private var showingAddTrade = false

    var body: some View {
        List {
            riskSection
            dividendSection
            placementSection
            taxSection
            patternSection
            decisionSection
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
        .task {
            model.onAppear()
            await model.refresh()
        }
        .refreshable { await model.refresh() }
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
                    Text("Each holding's worst fall over the last year, times its weight, added together. The holdings' falls didn't happen on the same dates, so this is a rough guide.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Loading prices. Holdings with no price or currency rate are left out of the totals.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !model.unpriced.isEmpty {
                Text("Left out of the totals: \(model.unpriced.joined(separator: ", ")).")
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
                infoRow("Withholding", Fmt.price(-summary.totalWithholdingCAD, currency: "CAD"))
                infoRow("After withholding", Fmt.price(summary.totalNetCAD, currency: "CAD"))
                ForEach(summary.lines, id: \.symbol) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(line.symbol).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(Fmt.price(line.annualNetCAD, currency: "CAD"))
                                .font(.caption.monospacedDigit())
                        }
                        Text(line.nextExDividend.map { "Next ex-dividend \(Fmt.date($0))" } ?? "No ex-dividend date listed")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(line.withholdingNote)
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text("Withholding uses the account in Settings, since holdings don't record an account yet. Figures are estimates from the annual dividend rate.")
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
                    infoRow("Superficial loss: \(item.sale.symbol)", Fmt.signedMoney(item.sale.gainCAD))
                    Text("Denied on \(item.deniedShares.formatted()) of \(item.sale.shares.formatted()) shares, \(Fmt.price(item.deniedLossCAD, currency: "CAD")) of the loss.")
                        .font(.caption2).foregroundStyle(.orange)
                    if item.replacedInRegisteredAccount {
                        Text("Part of the replacement is in a registered account, so that part of the loss is lost for good.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
            }

            ForEach(model.taxLoss, id: \.symbol) { candidate in
                VStack(alignment: .leading, spacing: 2) {
                    infoRow("Possible tax-loss sale: \(candidate.symbol)", Fmt.signedMoney(candidate.unrealizedLossCAD))
                    if candidate.recentBuy {
                        Text("Shares bought in a registered account in the last 30 days would still be held after this sale, so the loss could be denied.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("Tax checks")
        } footer: {
            Text("Built from the trade log only, in CAD at the rates you entered. Net gains use the 2025 one-half inclusion rate, and losses aren't carried between years. Check each item for review, not as tax advice.")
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
                        Text("\(trade.isBuy ? "Buy" : "Sell") \(trade.symbol)")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(Fmt.date(trade.date)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(trade.shares.formatted()) at \(trade.price.formatted()) \(trade.currency) · \(trade.account.title)\(trade.setup.map { " · \($0)" } ?? "")")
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

    private func signed(_ fraction: Double) -> String {
        String(format: "%+.1f%%", fraction * 100)
    }
}
