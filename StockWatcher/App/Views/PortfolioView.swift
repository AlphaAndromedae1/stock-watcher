import SwiftUI

/// The portfolio screen: value and gain, risk, dividends, and rows to the tax checks, the trade log and the other
/// records. Holdings and the trade log stay on this phone. Everything here is informational and is never part of the
/// Stock Watcher Score.
struct PortfolioView: View {
    @StateObject private var model = PortfolioViewModel()
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize: CGFloat = 38

    var body: some View {
        List {
            totalSection
            riskSection
            dividendSection
            recordsSection
            disclaimerSection
        }
        .navigationTitle("Portfolio")
        .navigationBarTitleDisplayMode(.inline)
        .addTradeButton(model)
        .task {
            model.onAppear()
            // Its own task: opening a row cancels this one, which would fail the requests still running.
            await Task { await model.refresh() }.value
        }
        .refreshable { await Task { await model.refresh(force: true) }.value }
    }

    // MARK: Value and gain

    private var totalSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                if let summary = model.summary {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Fmt.money(summary.marketValue))
                            .font(.system(size: totalSize, weight: .bold).monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text("CAD").font(.subheadline).foregroundStyle(.soft)
                    }
                    ChangeText(text: "\(Fmt.signedMoney(summary.gain)) (\(Fmt.signedPercent(summary.gainPercent)))",
                               up: summary.gain >= 0)
                        .font(.subheadline.weight(.semibold))
                    Text("Prices can be up to an hour old. Pull down to refresh.\(model.hasForeignListing ? " Costs in other currencies use today's rate, so the gain leaves out currency moves." : "")")
                        .font(.caption).foregroundStyle(.soft)
                } else if model.holdings.isEmpty {
                    Text("Add a holding to see its value and risk here. Open a stock and use Your Position.")
                        .font(.footnote).foregroundStyle(.soft)
                } else if model.isLoading {
                    ProgressView("Loading prices…")
                }
                if !model.unpriced.isEmpty {
                    CautionNote("Left out of the totals for lack of a price or currency rate: \(model.unpriced.joined(separator: ", ")).")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
        }
    }

    // MARK: Risk

    @ViewBuilder
    private var riskSection: some View {
        if let risk = model.risk {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Risk").font(.headline)
                    ForEach(risk.sectors, id: \.sector) { sectorBar($0) }
                    Text("The thin mark is \(Int(PortfolioRisk.sectorThreshold * 100))%, where the app flags a sector.")
                        .font(.caption).foregroundStyle(.soft)
                    Divider()
                    HStack(alignment: .lastTextBaseline, spacing: 8) { // the figures line up when a label wraps
                        if let symbol = risk.largestSymbol {
                            riskFigure("Largest holding", "\(symbol.replacingOccurrences(of: ".TO", with: "")) \(Fmt.percentFromFraction(risk.largestWeight, decimals: 0))")
                        }
                        riskFigure("Listed outside CAD", Fmt.percentFromFraction(risk.nonCADWeight, decimals: 0))
                        if let fall = risk.approximateDrawdown {
                            riskFigure("1-yr fall (rough)", Fmt.percentFromFraction(fall, decimals: 1))
                        }
                    }
                    if risk.oversizedPosition {
                        CautionNote("One holding is over \(Int(PortfolioRisk.positionThreshold * 100))% of the portfolio.")
                    }
                    if risk.approximateDrawdown != nil {
                        MoreInfo(title: "How the rough fall is worked out") {
                            Text("Each holding's worst fall over the last year, times its weight, added together. A holding with no price history adds nothing, so the total can read low. The falls didn't happen on the same dates, so this is a rough guide.")
                                .font(.footnote).foregroundStyle(.soft)
                        }
                    }
                }
                .padding(.vertical, 4)
                .cardRow(first: true, last: true)
            }
        }
    }

    private func sectorBar(_ share: SectorShare) -> some View {
        let over = share.weight > PortfolioRisk.sectorThreshold
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(share.sector)
                if over {
                    Text("Over \(Int(PortfolioRisk.sectorThreshold * 100))%")
                        .font(.caption.weight(.semibold)).foregroundStyle(Tone.caution)
                }
                Spacer()
                Text(Fmt.percentFromFraction(share.weight, decimals: 0)).fontWeight(.semibold).monospacedDigit()
            }
            .font(.subheadline)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tone.track)
                    Capsule().fill(Tone.blueLine).frame(width: geometry.size.width * min(max(share.weight, 0), 1))
                    Rectangle().fill(Color.primary).frame(width: 2, height: 13)
                        .offset(x: geometry.size.width * PortfolioRisk.sectorThreshold - 1)
                }
                .frame(height: 8)
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func riskFigure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.soft)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Dividends

    private var dividendSection: some View {
        let summary = model.dividends
        return Section {
            NavigationLink {
                DividendsPage(model: model)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dividends").font(.headline)
                    if summary.lines.isEmpty {
                        Text("No dividend data yet. Holdings with a price appear here.")
                            .font(.footnote).foregroundStyle(.soft)
                    } else {
                        FigureRow("Expected a year", Fmt.money(summary.totalGrossCAD))
                        FigureRow("Withheld at source", Fmt.money(-summary.totalWithholdingCAD))
                        if summary.totalCreditableCAD > 0 {
                            FigureRow("Of that, usually claimable", Fmt.money(summary.totalCreditableCAD))
                        }
                        if let note = summary.missingTaxNote {
                            Text(note).font(.footnote).foregroundStyle(.soft)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .cardRow(first: true, last: true)
        }
    }

    // MARK: Records

    private var recordsSection: some View {
        let toCheck = model.reconciliation.count
        let notes = model.placementHints.count
        let patterns = model.tradingPatterns
        let flagged = patterns.contains { !$0.flags.isEmpty }
        let trades = patterns.reduce(0) { $0 + $1.trades }
        return Section {
            row("Tax checks", model.taxReviewCount > 0 ? "\(model.taxReviewCount) to review" : nil) { TaxChecksPage(model: model) }
                .cardRow(first: true)
            row("Trade log", "\(model.trades.count) entr\(model.trades.count == 1 ? "y" : "ies")") { TradeLogPage(model: model) }
                .cardRow()
            if !model.trades.isEmpty || !model.holdings.isEmpty {
                row("Holdings vs log", toCheck > 0 ? "\(toCheck) to check" : "They agree") { ReconciliationPage(model: model) }
                    .cardRow()
            }
            row("Decision record", model.decisionRows == nil ? "Not measured" : nil) { DecisionRecordPage(model: model) }
                .cardRow(last: notes == 0 && patterns.isEmpty)
            if notes > 0 {
                row("Account placement", "\(notes) note\(notes == 1 ? "" : "s")") { PlacementPage(model: model) }
                    .cardRow(last: patterns.isEmpty)
            }
            if !patterns.isEmpty {
                row("Trading pattern", flagged ? "To review" : "\(trades) trade\(trades == 1 ? "" : "s")") { TradingPatternPage(model: model) }
                    .cardRow(last: true)
            }
        }
    }

    private func row<Page: View>(_ title: String, _ detail: String?, @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            HStack {
                Text(title)
                Spacer()
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.soft) }
            }
        }
    }

    private var disclaimerSection: some View {
        Section {
            Text("Informational only, and not tax, investment, or financial advice. Tax checks are reminders to review with a CPA. Nothing here is part of the Stock Watcher Score.")
                .font(.caption).foregroundStyle(.soft)
                .listRowBackground(Color.clear)
        }
    }
}

/// The + button and its form, on the Portfolio screen and the trade log.
private struct AddTradeButton: ViewModifier {
    @ObservedObject var model: PortfolioViewModel
    @State private var isShowing = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isShowing = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $isShowing) {
                NavigationStack {
                    AddTradeView(onSave: { trade in
                        model.addTrade(trade)
                        isShowing = false
                    }, onCancel: {
                        isShowing = false
                    })
                }
            }
    }
}

extension View {
    func addTradeButton(_ model: PortfolioViewModel) -> some View { modifier(AddTradeButton(model: model)) }
}
