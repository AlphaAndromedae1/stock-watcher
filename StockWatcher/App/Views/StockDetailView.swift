import SwiftUI
import WidgetKit
import UIKit
import Charts

struct StockDetailView: View {
    @StateObject private var model: StockDetailViewModel
    @State private var inWatchlist: Bool
    @State private var showPositionEditor = false
    /// The account row the position editor is working on. Nil when adding a new position.
    @State private var editingRow: Holding?
    @State private var chartStyle: ChartStyleKind = .line
    @State private var alerts: [PriceAlert] = []
    @State private var showAddPrice = false
    @State private var addKind: PriceAlert.Kind = .priceAbove
    @State private var showPlanEditor = false
    @State private var showSizer = false
    @State private var planRevision = 0
    @State private var showFullSummary = false
    @ScaledMetric(relativeTo: .largeTitle) private var priceSize: CGFloat = 40

    init(symbol: String, name: String) {
        _model = StateObject(wrappedValue: StockDetailViewModel(symbol: symbol, name: name))
        _inWatchlist = State(initialValue: WatchlistStore.shared.contains(symbol: symbol))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if let error = model.errorMessage, model.rating == nil {
                    errorCard(error)
                }
                // The range of outcomes first, since it's the part that held up when tested. Then the scores and chart,
                // the things you hold, and reference material that opens on tap.
                Group {
                    oddsCard
                    if model.composite != nil { scoreCard }
                    ratingCard
                    chartCard
                    positionCard
                }
                if !model.chartSignals.isEmpty {
                    collapsedGroup("Chart Signals") { chartSignalsCard }
                }
                collapsedGroup("Plan & Sizing", detail: TradePlanStore.shared.plan(for: model.symbol) == nil ? "Not set" : nil) {
                    planCard
                }
                collapsedGroup("Alerts", detail: SettingsStore.shared.alertsEnabled ? nil : "Off") { alertsCard }
                if let rating = model.rating {
                    collapsedGroup("All \(rating.allResults.count) indicators", cards: .divided) {
                        breakdownCard(title: "Oscillators", group: rating.oscillators)
                        breakdownCard(title: "Moving Averages", group: rating.movingAverages)
                    }
                }
                collapsedGroup("Business quality", cards: .divided) {
                    fundamentalsCard
                    piotroskiCard
                    altmanCard
                    cashYieldsCard
                    factorsCard
                }
                collapsedGroup("Price and outlook", cards: .divided) {
                    relativeStrengthCard
                    quantCard
                    earningsCard
                }
                collapsedGroup("About and news", cards: .divided) {
                    aboutCard
                    newsCard
                }
                disclaimer
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(displaySymbol)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    toggleWatchlist()
                } label: {
                    Image(systemName: inWatchlist ? "star.fill" : "star")
                }
                .accessibilityLabel(inWatchlist ? "Remove from watchlist" : "Add to watchlist")
            }
        }
        .task {
            reloadAlerts()
            await model.loadAll()
        }
        .sheet(isPresented: $showAddPrice) {
            AddPriceAlertSheet(
                symbol: displaySymbol,
                kind: addKind,
                suggested: model.quote?.price ?? 0,
                onSave: { value in
                    // A drawdown is entered as a positive percentage and stored as a negative fraction.
                    let threshold = addKind == .drawdownBelow ? -value / 100 : value
                    AlertStore.shared.add(PriceAlert(symbol: model.symbol, name: model.name,
                                                     kind: addKind, threshold: threshold))
                    reloadAlerts()
                    showAddPrice = false
                })
        }
        .sheet(isPresented: $showPositionEditor) {
            PositionEditor(
                symbol: displaySymbol,
                row: editingRow,
                others: model.rows.filter { $0.id != editingRow?.id },
                onSave: { shares, cost, account in
                    model.saveHolding(shares: shares, costBasis: cost, account: account, replacing: editingRow)
                    showPositionEditor = false
                },
                onRemove: {
                    if let editingRow { model.removeHolding(editingRow) }
                    showPositionEditor = false
                })
        }
        .sheet(isPresented: $showPlanEditor) {
            TradePlanEditor(
                symbol: displaySymbol,
                plan: TradePlanStore.shared.plan(for: model.symbol),
                onSave: { plan in
                    TradePlanStore.shared.save(plan, for: model.symbol)
                    planRevision += 1
                    Task { await model.runSim() }
                    showPlanEditor = false
                })
        }
        .sheet(isPresented: $showSizer) {
            PositionSizerSheet(
                symbol: displaySymbol,
                currency: model.quote?.currency,
                entry: model.quote?.price ?? 0,
                stop: TradePlanStore.shared.plan(for: model.symbol)?.stop,
                target: TradePlanStore.shared.plan(for: model.symbol)?.target)
        }
    }

    // MARK: Alerts

    private var alertsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                if !SettingsStore.shared.alertsEnabled {
                    Text("Turn on notifications in Settings for these to fire.")
                        .font(.caption).foregroundStyle(.soft)
                }

                Toggle("Notify when in an uptrend", isOn: ratingBinding(.ratingBuy))
                    .font(.subheadline)
                Toggle("Notify when in a downtrend", isOn: ratingBinding(.ratingSell))
                    .font(.subheadline)

                let priceAlerts = alerts.filter { $0.kind == .priceAbove || $0.kind == .priceBelow || $0.kind == .drawdownBelow }
                if !priceAlerts.isEmpty {
                    Divider()
                    ForEach(priceAlerts) { a in
                        HStack {
                            Image(systemName: a.kind == .priceAbove ? "arrow.up.circle"
                                : (a.kind == .drawdownBelow ? "chart.line.downtrend.xyaxis" : "arrow.down.circle"))
                                .foregroundStyle(.soft)
                            Text(a.describe).font(.subheadline)
                            Spacer()
                            Button(role: .destructive) {
                                AlertStore.shared.remove(id: a.id); reloadAlerts()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                Divider()
                // Three equal columns, each label on one line. Plain text leaves room for "Drawdown" to read in full.
                HStack(spacing: 8) {
                    Button { addKind = .priceAbove; showAddPrice = true } label: {
                        Text("Above")
                    }
                    .frame(maxWidth: .infinity)
                    Button { addKind = .priceBelow; showAddPrice = true } label: {
                        Text("Below")
                    }
                    .frame(maxWidth: .infinity)
                    Button { addKind = .drawdownBelow; showAddPrice = true } label: {
                        Text("Drawdown")
                    }
                    .frame(maxWidth: .infinity)
                }
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .buttonStyle(.bordered)
            }
        }
    }

    private func ratingBinding(_ kind: PriceAlert.Kind) -> Binding<Bool> {
        Binding(
            get: { AlertStore.shared.hasRatingAlert(symbol: model.symbol, kind: kind) },
            set: { on in
                AlertStore.shared.setRatingAlert(symbol: model.symbol, name: model.name, kind: kind, on: on)
                reloadAlerts()
            })
    }

    private func reloadAlerts() {
        alerts = AlertStore.shared.alerts(for: model.symbol)
    }

    // MARK: Plan & Sizing

    private var planCard: some View {
        let plan = TradePlanStore.shared.plan(for: model.symbol)
        let price = model.quote?.price
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Target and stop").font(.subheadline.weight(.medium))
                    Spacer()
                    Button(plan == nil ? "Set plan" : "Edit") { showPlanEditor = true }
                        .font(.subheadline)
                }
                if let plan = plan {
                    HStack(spacing: 16) {
                        if let t = plan.target { planStat("Target", Fmt.price(t), Color.forChange(true)) }
                        if let s = plan.stop { planStat("Stop", Fmt.price(s), Color.forChange(false)) }
                        Spacer()
                        if let price = price, let rr = plan.rewardRisk(entry: price) {
                            planStat("Reward : Risk", String(format: "%.1f : 1", rr), .primary)
                        }
                    }
                } else {
                    Text("Set a target and a stop to see reward:risk — and the odds of hitting each in Possible Outcomes.")
                        .font(.caption).foregroundStyle(.soft)
                }
                Divider()
                Button { showSizer = true } label: {
                    Label("Position sizer", systemImage: "function")
                }
                .font(.subheadline)
            }
        }
        .id(planRevision)
    }

    private func planStat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.soft)
            Text(value).font(.subheadline.monospacedDigit().bold()).foregroundStyle(color)
        }
    }

    // MARK: Position / P&L

    private var positionCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Your Position").font(.headline)
                    Spacer()
                    Button("Add") {
                        editingRow = nil
                        showPositionEditor = true
                    }
                    .font(.subheadline)
                }
                ForEach(model.rows) { row in
                    Button {
                        editingRow = row
                        showPositionEditor = true
                    } label: {
                        HStack {
                            Text(row.account?.title ?? "Account not set").font(.subheadline)
                            Spacer()
                            Text("\(Fmt.number(row.shares, decimals: row.shares.rounded() == row.shares ? 0 : 2)) shares · avg \(Fmt.price(row.costBasis))")
                                .font(.caption.monospacedDigit()).foregroundStyle(.soft)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if let h = model.holding, let price = model.quote?.price {
                    let gain = h.gain(at: price)
                    let currency = model.quote?.currency
                    Divider()
                    FigureRow("Shares", Fmt.number(h.shares, decimals: h.shares.rounded() == h.shares ? 0 : 2))
                    FigureRow("Average cost", Fmt.price(h.costBasis))
                    FigureRow("Market value", Fmt.money(h.marketValue(at: price), currency: currency))
                    FigureRow("Cost basis", Fmt.money(h.cost, currency: currency))
                    HStack {
                        Text("Total return").foregroundStyle(.soft)
                        Spacer()
                        ChangeText(text: "\(Fmt.signedMoney(gain, currency: currency)) (\(Fmt.signedPercent(h.gainPercent(at: price))))",
                                   up: gain >= 0)
                            .fontWeight(.semibold)
                    }
                    .font(.subheadline)
                } else {
                    Text("Add your shares and average cost to track gains/losses here and on your watchlist.")
                        .font(.caption).foregroundStyle(.soft)
                }
            }
        }
    }

    private var displaySymbol: String {
        model.symbol.replacingOccurrences(of: ".TO", with: "")
            .replacingOccurrences(of: ".V", with: "")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.quote?.shortName ?? model.name)
                .font(.subheadline)
                .foregroundStyle(.soft)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Fmt.price(model.quote?.price))
                .font(.system(size: priceSize, weight: .bold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
            if let q = model.quote {
                ChangeText(text: "\(Fmt.signed(q.change)) (\(Fmt.signedPercent(q.changePercent)))", up: q.isUp)
                    .font(.body.weight(.semibold))
            }
            if let q = model.quote {
                Text("\(q.exchange ?? "TSX") • \(q.currency ?? "CAD") • \(q.asOf.formatted(date: .abbreviated, time: .shortened)), may be delayed")
                    .font(.caption)
                    .foregroundStyle(.soft)
            }
        }
    }

    // MARK: Possible Outcomes (Monte Carlo)

    private var oddsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Possible Outcomes").font(.headline)
                    Spacer()
                    Picker("Horizon", selection: Binding(
                        get: { model.simHorizon },
                        set: { model.setSimHorizon($0) }
                    )) {
                        Text("1M").tag(21)
                        Text("3M").tag(63)
                        Text("1Y").tag(252)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                if let s = model.sim {
                    let plan = TradePlanStore.shared.plan(for: model.symbol)
                    FanChartView(result: s, target: plan?.target, stop: plan?.stop)
                    // With a target or stop, the chart's axis is plain and doesn't name the ranges, so they're listed here.
                    oddsStats(s, listRanges: plan?.target != nil || plan?.stop != nil)
                } else if !model.isLoadingRating && model.ratingCandles.count <= 30 {
                    // MonteCarlo needs more than 30 closes, so there's no result to wait for.
                    Text(model.ratingCandles.isEmpty ? "Price history didn't load." : "Not enough price history yet.")
                        .font(.caption).foregroundStyle(.soft)
                } else {
                    ProgressView().frame(maxWidth: .infinity).frame(height: 150)
                }
                Text("A range of outcomes, not a prediction. It can't foresee earnings, gaps or news.").font(.footnote)
                if !model.ratingCandles.isEmpty, !hasFullYear {
                    Text("This stock has only \(model.ratingCandles.count) days of prices here, so \"past-year\" means those days.")
                        .font(.footnote).foregroundStyle(.soft)
                }
                MoreInfo(title: "How this is worked out") {
                    Text("Simulated from this stock's own ~1-year daily history (2,500 paths). The centre assumes no trend, so the median starts at today's price. The dashed line carries the past year's trend forward. Trade-plan odds use no trend. In a 20-year test, the 90% range held about 9 times in 10.")
                        .font(.footnote).foregroundStyle(.soft)
                }
            }
        }
    }

    private func oddsStats(_ s: MonteCarloResult, listRanges: Bool) -> some View {
        func chg(_ v: Double) -> String { Fmt.signedPercent((v / s.startPrice - 1) * 100) }
        let trend = s.trendMedian.last ?? s.p50
        return VStack(spacing: 8) {
            FigureRow("Median, no trend", "\(Fmt.price(s.p50)) (\(chg(s.p50)))")
            FigureRow("Median, past-year trend", "\(Fmt.price(trend)) (\(chg(trend)))")
            if listRanges {
                FigureRow("Likely (50%)", "\(Fmt.price(s.p25)) – \(Fmt.price(s.p75))")
                FigureRow("Range (90%)", "\(Fmt.price(s.p5)) – \(Fmt.price(s.p95))")
            }
            // In the 20-year test, 3-month losses this size followed about 7% of readings under 5%, so a small figure
            // would claim more than the test supports.
            FigureRow("Ends 10%+ lower", model.simHorizon == 63 && s.probDownTenPct < 0.10
                      ? "under 10%" : Fmt.percentFromFraction(s.probDownTenPct))
            FigureRow("Ends 10%+ higher", Fmt.percentFromFraction(s.probUpTenPct))
            if let target = s.probTarget {
                FigureRow("Target hit first", Fmt.percentFromFraction(target))
            }
            if let stop = s.probStop {
                FigureRow("Stop hit first", Fmt.percentFromFraction(stop))
            }
        }
    }

    // MARK: Stock Watcher Score (custom composite)

    private var scoreCard: some View {
        Card {
            if let c = model.composite {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stock Watcher Score").font(.headline)
                            Text("Untested").font(.caption.weight(.medium)).foregroundStyle(Tone.caution)
                        }
                        Spacer()
                        Text("\(c.score)").font(.headline.monospacedDigit())
                            + Text("/100").font(.footnote).foregroundColor(Tone.soft)
                            + Text(" \(c.band.label)")
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Stock Watcher Score \(c.score) out of 100, \(c.band.label), untested")
                    ProgressView(value: Double(c.score), total: 100).tint(Tone.blueLine).accessibilityHidden(true)
                    Text("Research aid, not advice. The full score hasn't been tested against past returns, so a high score isn't a reason to buy.")
                        .font(.caption).foregroundStyle(.soft)
                    MoreInfo(title: "What's in the score") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("A weighted blend of these signals.").font(.footnote).foregroundStyle(.soft)
                            ForEach(c.components) { componentBar($0) }
                            if !c.components.contains(where: { $0.label == "Fundamentals" }) {
                                Text(model.hasNoCompanyFundamentals
                                     ? "ETFs and funds don't have company fundamentals, so this is a technical rating only."
                                     : "Fundamentals aren't available right now, so this is a technical rating only.")
                                    .font(.footnote).foregroundStyle(.soft)
                            }
                            scoreTrend
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var scoreTrend: some View {
        if model.scoreHistory.count >= 2 {
            VStack(alignment: .leading, spacing: 2) {
                Text("Score trend").font(.caption2).foregroundStyle(.soft)
                Chart(model.scoreHistory) { sample in
                    LineMark(x: .value("Date", sample.date),
                             y: .value("Score", sample.score))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Tone.blueLine)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 40)
            }
        }
    }

    private func componentBar(_ comp: CompositeEvaluator.Component) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(comp.label).font(.caption.weight(.medium))
                Spacer()
                Text(comp.detail).font(.caption2).foregroundStyle(.soft)
                Text("\(Int(comp.score))")
                    .font(.caption.monospacedDigit().bold())
                    .frame(minWidth: 26, alignment: .trailing)
            }
            ProgressView(value: comp.score, total: 100)
                .tint(Tone.blueLine)
        }
    }

    // MARK: Rating

    private var ratingCard: some View {
        Card {
            if let rating = model.rating {
                VStack(spacing: 14) {
                    RatingBarView(recommendation: rating.summary)
                    Divider()
                    if let short = model.shortTrend, let long = model.longTrend {
                        HStack(spacing: 12) {
                            trendLabel("Short-term trend", short, basis: "20-day average")
                            Divider().frame(height: 42)
                            trendLabel("Long-term trend", long, basis: "200-day average")
                        }
                        Divider()
                    }
                    HStack(spacing: 12) {
                        subRating("Oscillators", rating.oscillators)
                        Divider().frame(height: 42)
                        subRating("Moving averages", rating.movingAverages)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: rating.flow.systemImage).foregroundStyle(rating.flow.color)
                        Text(rating.flow.trendLabel)
                            .font(.caption.weight(.semibold)).foregroundStyle(rating.flow.color)
                    }
                    if let changes = model.trendChanges {
                        Text(changes.text)
                            .font(.caption).foregroundStyle(.soft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Based on \(rating.allResults.count) indicators on daily data. Describes the recent trend, not what comes next.")
                        .font(.caption2)
                        .foregroundStyle(.soft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if model.isLoadingRating {
                ProgressView("Analyzing…").frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                Text(!model.ratingCandles.isEmpty && model.ratingCandles.count < TechnicalAnalyzer.minimumBars
                     ? "Not enough price history to rate yet." : "Rating unavailable.")
                    .foregroundStyle(.soft)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            }
        }
    }

    private func trendLabel(_ title: String, _ trend: ChartSignal.Bias, basis: String) -> some View {
        let (word, icon) = switch trend {
        case .bullish: ("Up", "arrow.up.right")
        case .bearish: ("Down", "arrow.down.right")
        case .neutral: ("Mixed", "arrow.left.and.right")
        }
        return VStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.soft)
            Label(word, systemImage: icon).font(.subheadline.bold()).foregroundStyle(trend.color)
            Text("vs \(basis)").font(.caption2).foregroundStyle(.soft)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func subRating(_ title: String, _ group: RatingGroup) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.soft)
            Text(group.recommendation.leanLabel)
                .font(.subheadline.bold())
                .foregroundStyle(group.recommendation.color)
            Text("\(group.buyCount) up · \(group.neutralCount) neutral · \(group.sellCount) down")
                .font(.caption2.monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(.soft)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Chart

    private var chartCard: some View {
        Card {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Price").font(.headline)
                        Spacer()
                        Picker("Chart style", selection: $chartStyle) {
                            ForEach(ChartStyleKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    if let change = rangeChange {
                        HStack(spacing: 5) {
                            ChangeText(text: Fmt.signedPercent(change), up: change >= 0)
                            Text(rangeName).foregroundStyle(.soft)
                        }
                        .font(.footnote)
                    }
                }
                if model.chartCandles.isEmpty {
                    if model.isLoadingChart {
                        ProgressView().frame(height: 200)
                    } else {
                        Text("No chart data.").foregroundStyle(.soft).frame(height: 200)
                    }
                } else {
                    Group {
                        if chartStyle == .line {
                            PriceChartView(candles: model.chartCandles, range: model.range, up: (rangeChange ?? 0) >= 0)
                        } else {
                            CandleChartView(candles: model.chartCandles, range: model.range)
                        }
                    }
                    .opacity(model.isLoadingChart ? 0.4 : 1)

                    VolumeChartView(candles: model.chartCandles, range: model.range, history: model.ratingCandles)
                }

                Picker("Range", selection: Binding(
                    get: { model.range },
                    set: { model.setRange($0) }
                )) {
                    ForEach(ChartRange.allCases, id: \.self) { r in
                        Text(r.label).tag(r)
                    }
                }
                .pickerStyle(.segmented)

                if !model.chartCandles.isEmpty {
                    MoreInfo(title: "Show RSI and MACD") {
                        VStack(spacing: 12) {
                            RSIChartView(candles: model.chartCandles, history: model.ratingCandles,
                                         useHistory: model.usesDailyIndicators)
                            MACDChartView(candles: model.chartCandles, history: model.ratingCandles,
                                          useHistory: model.usesDailyIndicators)
                        }
                    }
                }
            }
        }
    }

    /// The change over the chart's range, from the close before it. The first bar of a 5-day chart ends half an hour into
    /// the first day, so starting there would leave out that morning's move.
    private var rangeChange: Double? {
        if model.range == .oneDay { return model.quote?.changePercent }
        // After a range change, the old candles stay until the new ones arrive.
        guard model.loadedRange == model.range,
              let start = model.closeBeforeRange ?? (model.range == .fiveDay ? nil : model.chartCandles.first?.close),
              let last = model.chartCandles.last?.close, start > 0 else { return nil }
        return (last / start - 1) * 100
    }

    private var rangeName: String {
        // A new listing's chart starts on its first day, however long the range.
        if model.loadedRange == model.range, let first = model.chartCandles.first,
           !model.range.isCovered(by: model.chartCandles.count) {
            return "since \(Fmt.date(first.date))"
        }
        switch model.range {
        case .oneDay:    return "on the day"
        case .fiveDay:   return "over 5 days"
        case .oneMonth:  return "over 1 month"
        case .sixMonth:  return "over 6 months"
        case .oneYear:   return "over 1 year"
        case .fiveYear:  return "over 5 years"
        }
    }

    // MARK: Breakdown

    private func breakdownCard(title: String, group: RatingGroup) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text(group.recommendation.leanLabel)
                        .font(.subheadline.bold())
                        .foregroundStyle(group.recommendation.color)
                }
                TallyRow(group: group)
                Divider()
                ForEach(group.results) { r in
                    IndicatorRow(result: r)
                    if r.id != group.results.last?.id { Divider().opacity(0.4) }
                }
            }
        }
    }

    // MARK: Shared tints

    private var gainColor: Color { Tone.up }
    private var lossColor: Color { Tone.down }

    // MARK: Chart Signals (objective, rule-based)

    private var chartSignalsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Objective, rule-based readings from price & volume — not chart-pattern guesses, and never part of the Score.")
                    .font(.caption).foregroundStyle(.soft)
                ForEach(model.chartSignals) { sig in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: sig.systemImage)
                            .font(.subheadline)
                            .foregroundStyle(sig.bias.color)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sig.title).font(.subheadline.bold())
                            Text(sig.detail).font(.caption).foregroundStyle(.soft)
                        }
                    }
                }
            }
        }
    }

    // MARK: Piotroski F-Score (informational, never in the Score)

    @ViewBuilder
    private var piotroskiCard: some View {
        if let p = model.piotroski {
            Card { piotroskiContent(p) }
        } else if let note = model.piotroskiNote {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Piotroski F-Score").font(.headline)
                    Text(note).font(.caption).foregroundStyle(.soft)
                }
            }
        }
    }

    private func piotroskiContent(_ p: PiotroskiScore) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Piotroski F-Score").font(.headline)
                Spacer()
                Text("\(p.score) of \(p.computable)")
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(piotroskiColor(p))
            }
            Text(piotroskiSummary(p))
                .font(.caption).foregroundStyle(.soft)
            ForEach(p.tests) { t in
                piotroskiRow(t)
            }
            Text("Compares \(p.latestYear) with the years before it. Informational only, and not part of the Stock Watcher Score.")
                .font(.caption2).foregroundStyle(.soft)
        }
    }

    private func piotroskiSummary(_ p: PiotroskiScore) -> String {
        var text = "Nine yes/no tests of profitability, cash flow, leverage, liquidity, dilution and efficiency. A common reading is 8–9 strong and 0–2 weak."
        if p.computable < 9 {
            text += " Tests without enough data are left out of the count."
        }
        return text
    }

    private func piotroskiColor(_ p: PiotroskiScore) -> Color {
        guard p.computable == 9 else { return Color.primary }
        if p.score >= 8 { return gainColor }
        if p.score <= 2 { return lossColor }
        return Tone.soft
    }

    private func piotroskiRow(_ t: PiotroskiTest) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: piotroskiIcon(t.outcome))
                .foregroundStyle(piotroskiTint(t.outcome))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title).font(.subheadline)
                Text(t.detail).font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    private func piotroskiIcon(_ o: PiotroskiTest.Outcome) -> String {
        switch o {
        case .pass: return "checkmark.circle.fill"
        case .fail: return "xmark.circle.fill"
        case .unavailable: return "minus.circle"
        }
    }

    private func piotroskiTint(_ o: PiotroskiTest.Outcome) -> Color {
        switch o {
        case .pass: return gainColor
        case .fail: return lossColor
        case .unavailable: return Color.secondary
        }
    }

    // MARK: Altman Z″ score (informational, never in the Score)

    @ViewBuilder
    private var altmanCard: some View {
        if let z = model.altman {
            Card { altmanContent(z) }
        } else if let note = model.altmanNote {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Altman Z″ score").font(.headline)
                    Text(note).font(.caption).foregroundStyle(.soft)
                }
            }
        }
    }

    private func altmanContent(_ z: AltmanScore) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Altman Z″ score").font(.headline)
                Spacer()
                Text(Fmt.number(z.z))
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(altmanColor(z.zone))
            }
            Text("\(z.zone.title). Above 2.6 is safe, 1.1 to 2.6 is grey, and below 1.1 is distress. Built for non-manufacturers, and a distress reading is a prompt to look closer, not a forecast.")
                .font(.caption).foregroundStyle(.soft)
            altmanRow("Working capital ÷ assets", ratio: z.x1, weight: 6.56)
            altmanRow("Retained earnings ÷ assets", ratio: z.x2, weight: 3.26)
            altmanRow("EBIT ÷ assets", ratio: z.x3, weight: 6.72)
            altmanRow("Book equity ÷ liabilities", ratio: z.x4, weight: 1.05)
            if z.flagged, let share = z.otherIncomeShare {
                Text("Other income is \(Fmt.percentFromFraction(share, decimals: 0)) of EBIT this year, so EBIT includes non-operating items. Read this score with caution.")
                    .font(.caption).foregroundStyle(lossColor)
            }
            if z.ebitEstimated {
                Text("A reported interest figure is missing, so EBIT is estimated from net interest income.")
                    .font(.caption).foregroundStyle(.soft)
            }
            Text("Year-end \(z.latestYear). EBIT is pre-tax income plus interest expense, less interest income. Informational only, and not part of the Stock Watcher Score.")
                .font(.caption2).foregroundStyle(.soft)
        }
    }

    private func altmanRow(_ title: String, ratio: Double, weight: Double) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text("\(Fmt.percentFromFraction(ratio, decimals: 1)) → \(Fmt.number(weight * ratio))")
                .font(.caption.monospacedDigit()).foregroundStyle(.soft)
        }
    }

    private func altmanColor(_ zone: AltmanZone) -> Color {
        switch zone {
        case .safe: return gainColor
        case .grey: return Tone.soft
        case .distress: return lossColor
        }
    }

    // MARK: Cash yields (informational, never in the Score)

    @ViewBuilder
    private var cashYieldsCard: some View {
        if let c = model.cashYields {
            Card { cashYieldsContent(c) }
        } else if let note = model.cashYieldNote {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cash yields").font(.headline)
                    Text(note).font(.caption).foregroundStyle(.soft)
                }
            }
        }
    }

    private func cashYieldsContent(_ c: CashYields) -> some View {
        let unit = c.currency.map { " " + $0 } ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cash yields").font(.headline)
                Spacer()
                Text("Year-end \(c.latestYear)").font(.caption2).foregroundStyle(.soft)
            }
            if let fcfYield = c.freeCashFlowYield {
                cashRow("Free cash flow yield",
                        value: Fmt.percentFromFraction(fcfYield, decimals: 1),
                        detail: "Free cash flow \(Fmt.bigNumber(c.freeCashFlow))\(unit)")
            }
            cashRow("Shareholder yield",
                    value: Fmt.percentFromFraction(c.shareholderYield, decimals: 1),
                    detail: "Dividends \(Fmt.bigNumber(c.dividends)) and buybacks \(Fmt.bigNumber(c.buybacks))\(unit), over a market value of \(Fmt.bigNumber(c.marketCap))\(unit)")
            Text("Built from cash flow and share data, so it doesn't depend on how EBIT is defined. It covers the last full fiscal year, so later quarters can differ a lot. Informational only, and not part of the Stock Watcher Score.")
                .font(.caption2).foregroundStyle(.soft)
        }
    }

    private func cashRow(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(value).font(.subheadline.monospacedDigit().bold())
            }
            Text(detail).font(.caption2).foregroundStyle(.soft)
        }
    }

    // MARK: Factor profile (informational, never in the Score)

    @ViewBuilder
    private var factorsCard: some View {
        if let f = model.factors {
            Card { factorsContent(f) }
        } else if let note = model.factorsNote {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Factor profile").font(.headline)
                    Text(note).font(.caption).foregroundStyle(.soft)
                }
            }
        }
    }

    private func factorsContent(_ f: FactorProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Factor profile").font(.headline)
                Spacer()
                Text("Year-end \(f.latestYear)").font(.caption2).foregroundStyle(.soft)
            }
            factorRow("Value: book-to-market",
                      value: Fmt.number(f.bookToMarket, decimals: 2),
                      detail: f.bookToMarket == nil ? "Needs book equity and a current share count." : "Book equity ÷ market value. Higher means cheaper.")
            factorRow("Profitability: gross profit ÷ assets",
                      value: Fmt.percentFromFraction(f.grossProfitability, decimals: 1),
                      detail: "Higher means more profit per dollar of assets.")
            factorRow("Accruals",
                      value: Fmt.percentFromFraction(f.accruals, decimals: 1),
                      detail: "Profit not backed by cash, scaled by assets. Lower is better, and high accruals deserve a closer look.")
            if let q = model.quant {
                factorRow("Momentum: ≈12-1 return",
                          value: Fmt.percentFromFraction(q.momentum, decimals: 1),
                          detail: "Price change over about 11 months, skipping the latest month. Higher is stronger.")
                factorRow("Volatility (yearly)",
                          value: Fmt.percentFromFraction(q.volatility, decimals: 1),
                          detail: "Typical yearly swing. Lower is steadier.")
            }
            Text("These are raw values for this one stock. The Factor ranking on the Ideas tab scores them against the TSX universe. Informational only, and not part of the Stock Watcher Score.")
                .font(.caption2).foregroundStyle(.soft)
        }
    }

    private func factorRow(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(value).font(.subheadline.monospacedDigit().bold())
            }
            Text(detail).font(.caption2).foregroundStyle(.soft)
        }
    }

    // MARK: Quant Checks (Tier 1, informational, never in the Score)

    private func quantHasContent(_ q: QuantSnapshot) -> Bool {
        if q.graham != nil || q.sector != nil { return true }
        if q.momentum != nil || q.volatility != nil { return true }
        if q.maxDrawdown != nil || q.avgDollarVolume != nil { return true }
        return q.withholding != nil
    }

    @ViewBuilder
    private var quantCard: some View {
        if let q = model.quant, quantHasContent(q) {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Quant Checks").font(.headline)
                        Spacer()
                        Text("informational").font(.caption2).foregroundStyle(.soft)
                    }
                    Text("Simple measures from price, volume and valuation. Never part of the Score.")
                        .font(.caption).foregroundStyle(.soft)
                    Group {
                        if let g = q.graham {
                            quantRow("Graham Number", value: Fmt.number(g.value),
                                     detail: grahamDetail(g),
                                     tint: g.marginOfSafety >= 0 ? gainColor : lossColor)
                        }
                        if let s = q.sector {
                            quantRow("Valuation vs peers (\(s.sectorName))",
                                     value: Fmt.signedPercent(s.premium * 100),
                                     detail: sectorDetail(s))
                        }
                        if let m = q.momentum {
                            quantRow("Momentum (≈12-1)", value: Fmt.signedPercent(m * 100),
                                     detail: momentumDetail(q), tint: momentumTint(q))
                        }
                        if let v = q.volatility {
                            quantRow("Volatility (yearly)", value: Fmt.percentFromFraction(v, decimals: 0),
                                     detail: "Typical yearly swing, annualised from daily moves.")
                        }
                        if let dd = q.maxDrawdown {
                            quantRow(hasFullYear ? "Max drawdown (1y)" : "Max drawdown", value: Fmt.percentFromFraction(dd, decimals: 0),
                                     detail: drawdownDetail(q))
                        }
                        if let r = q.returnPerRisk {
                            quantRow("Return ÷ volatility", value: Fmt.number(r),
                                     detail: "One-year return per unit of volatility. Higher is better. No risk-free rate is subtracted, so this is not the Sharpe ratio.")
                        }
                        if let adv = q.avgDollarVolume {
                            quantRow("Avg daily value traded", value: Fmt.bigNumber(adv),
                                     detail: "About three months of average daily value. Thin trading can make it costly to exit.")
                        }
                        if let w = q.withholding {
                            quantRow("Withholding (\(SettingsStore.shared.taxAccount.title))",
                                     value: withholdingValue(w), detail: w.text)
                        }
                    }
                }
            }
        }
    }

    private func quantRow(_ title: String, value: String, detail: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.bold())
                Spacer(minLength: 8)
                Text(value)
                    .font(.subheadline.monospacedDigit().bold())
                    .foregroundStyle(tint ?? Color.primary)
            }
            Text(detail).font(.caption).foregroundStyle(.soft)
        }
    }

    private func grahamDetail(_ g: GrahamValuation) -> String {
        if g.marginOfSafety >= 0 {
            return "Price is \(Fmt.percentFromFraction(g.marginOfSafety, decimals: 0)) below this conservative ceiling. It ignores growth, so treat it as a margin of safety, not a guarantee."
        }
        let above = -g.marginOfSafety
        return "Price is \(Fmt.percentFromFraction(above, decimals: 0)) above this ceiling. It ignores growth, so a premium is not automatically expensive."
    }

    private func sectorDetail(_ s: SectorValuation) -> String {
        "P/E \(Fmt.number(s.ownPE, decimals: 1)) vs a peer median of \(Fmt.number(s.peerMedianPE, decimals: 1)) across \(s.peerCount) larger TSX names. The groups are broad, so treat this as context."
    }

    private func momentumDetail(_ q: QuantSnapshot) -> String {
        var text = "About 11 months of price change, skipping the latest month. In the app's 20-year TSX test, it gave no clear edge."
        if let b = q.benchmarkMomentum {
            text += " \(YahooService.benchmark(for: model.symbol).name): \(Fmt.signedPercent(b * 100))."
        }
        return text
    }

    private func momentumTint(_ q: QuantSnapshot) -> Color? {
        guard let m = q.momentum, let b = q.benchmarkMomentum else { return nil }
        return m >= b ? gainColor : lossColor
    }

    private var hasFullYear: Bool { QuantMetrics.coversYear(model.ratingCandles.count) }

    private func drawdownDetail(_ q: QuantSnapshot) -> String {
        var text = hasFullYear ? "Worst peak-to-trough fall in the last year."
            : "Worst peak-to-trough fall in the prices available, which cover less than a year."
        if let cur = q.currentDrawdown {
            text += " Now \(Fmt.percentFromFraction(-cur, decimals: 0)) below its high."
        }
        return text
    }

    private func withholdingValue(_ w: WithholdingNote) -> String {
        guard let drag = w.drag else { return "Varies" }
        if drag > 0 { return "\(Fmt.percentFromFraction(drag, decimals: 2))/yr" }
        return w.withheld ? "Usually claimable" : "None"
    }

    // MARK: Relative Strength (vs. market benchmark)

    @ViewBuilder
    private var relativeStrengthCard: some View {
        if let rs = model.relativeStrength {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Relative Strength").font(.headline)
                        Spacer()
                        Text(rs.verdict.title)
                            .font(.subheadline.bold()).foregroundStyle(rsVerdictColor(rs.verdict))
                    }
                    Text("Return vs the \(rs.benchmarkName). Positive means the stock is outpacing the market over that window.")
                        .font(.caption).foregroundStyle(.soft)
                    ForEach(rs.windows) { w in rsRow(w) }
                }
            }
        }
    }

    private func rsVerdictColor(_ v: RelativeStrength.Verdict) -> Color {
        switch v {
        case .leading: return gainColor
        case .inLine:  return Tone.soft
        case .lagging: return lossColor
        }
    }

    private func rsRow(_ w: RelativeStrength.Window) -> some View {
        HStack(spacing: 10) {
            Text(w.label).font(.subheadline.bold().monospacedDigit())
                .frame(width: 32, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("Stock \(Fmt.signedPercent(w.stockReturn * 100))")
                    .font(.caption.monospacedDigit())
                Text("Index \(Fmt.signedPercent(w.indexReturn * 100))")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.soft)
            }
            Spacer()
            HStack(spacing: 3) {
                Image(systemName: w.excess >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption2.bold())
                Text(Fmt.signedPercent(w.excess * 100))
                    .font(.subheadline.monospacedDigit().bold())
            }
            .foregroundStyle(w.excess >= 0 ? gainColor : lossColor)
        }
    }

    // MARK: Earnings Trend

    @ViewBuilder
    private var earningsCard: some View {
        if let e = model.earnings, !e.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Earnings Trend").font(.headline)
                        Spacer()
                        if let g = model.fundamentals.revenueGrowth { trendBadge("Revenue, yearly", g) }
                    }
                    Text("Last \(e.quarters.count) reported quarters\(model.fundamentals.financialCurrency.map { ", in \($0)" } ?? ""). Yearly compares the latest quarter with the same one a year earlier.")
                        .font(.caption).foregroundStyle(.soft)

                    if e.quarters.contains(where: { $0.revenue != nil }) {
                        Text("Revenue").font(.caption.bold()).foregroundStyle(.soft)
                        Chart(e.quarters) { q in
                            if let rev = q.revenue {
                                BarMark(x: .value("Quarter", q.label),
                                        y: .value("Revenue", rev))
                                    .foregroundStyle(Tone.blueLine)
                                    .cornerRadius(3)
                            }
                        }
                        .frame(height: 96)
                        .chartYAxis {
                            AxisMarks { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let d = value.as(Double.self) { Text(Fmt.bigNumber(d)) }
                                }
                            }
                        }
                    }

                    if e.quarters.contains(where: { $0.epsActual != nil || $0.epsEstimate != nil }) {
                        Divider()
                        HStack {
                            Text("EPS (actual vs est.)").font(.caption.bold()).foregroundStyle(.soft)
                            Spacer()
                        }
                        ForEach(e.quarters.reversed()) { q in
                            if q.epsActual != nil || q.epsEstimate != nil { epsRow(q) }
                        }
                    }
                }
            }
        }
    }

    private func trendBadge(_ label: String, _ g: Double) -> some View {
        let up = g >= 0
        return HStack(spacing: 3) {
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right").font(.caption2.bold())
            Text("\(label) \(Fmt.signedPercent(g * 100))").font(.caption.bold())
        }
        .foregroundStyle(up ? gainColor : lossColor)
    }

    private func epsRow(_ q: EarningsHistory.Quarter) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            epsFigures(q)
            let notes = [q.surpriseText, q.reportedDate.map { "reported \(Fmt.date($0))" }].compactMap { $0 }
            if !notes.isEmpty {
                Text(notes.joined(separator: ", ")).font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    private func epsFigures(_ q: EarningsHistory.Quarter) -> some View {
        HStack(spacing: 8) {
            Text(q.label).font(.caption.monospacedDigit())
                .frame(width: 58, alignment: .leading).foregroundStyle(.soft)
            Spacer()
            if let est = q.epsEstimate {
                Text("est \(Fmt.number(est))").font(.caption2.monospacedDigit()).foregroundStyle(.soft)
            }
            if let act = q.epsActual {
                // No estimate means nothing to beat, so no mark.
                let beat = q.beatEstimate
                HStack(spacing: 3) {
                    if let beat {
                        Image(systemName: beat ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.caption2)
                    }
                    Text(Fmt.number(act)).font(.subheadline.monospacedDigit().bold())
                }
                .foregroundStyle(beat.map { $0 ? gainColor : lossColor } ?? Color.primary)
            }
        }
    }

    // MARK: About / Profile

    @ViewBuilder
    private var aboutCard: some View {
        if let p = model.profile, !p.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("About").font(.headline)
                        Spacer()
                        if let t = p.quoteType {
                            Text(typeLabel(t))
                                .font(.caption.bold())
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    if p.isFund { fundProfileView(p) } else { stockProfileView(p) }
                }
            }
        }
    }

    private func typeLabel(_ t: String) -> String {
        switch t.uppercased() {
        case "ETF": return "ETF"
        case "MUTUALFUND": return "Fund"
        case "EQUITY": return "Stock"
        case "INDEX": return "Index"
        default: return t.capitalized
        }
    }

    @ViewBuilder
    private func stockProfileView(_ p: StockProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = p.sector { aboutRow("Sector", s) }
            if let i = p.industry { aboutRow("Industry", i) }
            if let c = p.country { aboutRow("Country", c) }
            if let e = p.employees { aboutRow("Employees", Fmt.bigNumber(Double(e))) }
            if let sum = p.summary, !sum.isEmpty {
                Text(sum).font(.caption).foregroundStyle(.soft)
                    .lineLimit(showFullSummary ? nil : 6)
                // Only a description long enough to be cut off gets the button.
                if sum.count > 300 {
                    Button(showFullSummary ? "Show less" : "Read more") {
                        withAnimation { showFullSummary.toggle() }
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder
    private func fundProfileView(_ p: StockProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let cat = p.category { aboutRow("Category", cat) }
            if let fam = p.family { aboutRow("Provider", fam) }

            if p.stockPct != nil || p.bondPct != nil || p.cashPct != nil || p.otherPct != nil {
                Divider()
                Text("Asset mix").font(.caption).foregroundStyle(.soft)
                let stock = p.stockPct ?? 0
                let bond = p.bondPct ?? 0
                let other = p.otherPct ?? 0
                let cash = p.cashPct ?? max(0, 1 - stock - bond - other)
                allocRow("Stocks", stock, Tone.blueLine)
                if bond > 0.0001 { allocRow("Bonds", bond, Tone.orangeLine) }
                if cash > 0.0001 { allocRow("Cash", cash, Tone.soft) }
                if other > 0.0001 { allocRow("Other", other, Tone.cautionMark) }
            }

            if !p.sectorWeights.isEmpty {
                Divider()
                Text("Top sectors").font(.caption).foregroundStyle(.soft)
                ForEach(p.sectorWeights.prefix(5)) { w in weightRow(w) }
            }

            if !p.topHoldings.isEmpty {
                Divider()
                Text("Top holdings").font(.caption).foregroundStyle(.soft)
                ForEach(p.topHoldings.prefix(6)) { w in weightRow(w) }
            }
        }
    }

    private func aboutRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.caption).foregroundStyle(.soft)
            Spacer()
            Text(value).font(.subheadline).multilineTextAlignment(.trailing).lineLimit(2)
        }
    }

    private func allocRow(_ label: String, _ pct: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).frame(width: 52, alignment: .leading)
            ProgressView(value: min(max(pct, 0), 1), total: 1).tint(color)
            Text(Fmt.percentFromFraction(pct, decimals: 0))
                .font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
        }
    }

    private func weightRow(_ w: StockProfile.Weight) -> some View {
        HStack {
            Text(w.name).font(.subheadline).lineLimit(1)
            Spacer()
            Text(Fmt.percentFromFraction(w.pct, decimals: 1))
                .font(.caption.monospacedDigit()).foregroundStyle(.soft)
        }
    }

    // MARK: Fundamentals

    private var fundamentalsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Fundamentals").font(.headline)
                    Spacer()
                    if let score = model.healthScore {
                        Text("Health \(score)/100")
                            .font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }

                if model.fundamentals.isEmpty {
                    Text(model.hasNoCompanyFundamentals
                         ? "ETFs and funds don’t have company fundamentals. The technical rating above is the only input here."
                         : "Fundamental data isn’t available right now (Yahoo throttles this endpoint). Pull to refresh later — the technical rating above doesn’t depend on it.")
                        .font(.caption)
                        .foregroundStyle(.soft)
                } else {
                    if model.hasNoCompanyFundamentals {
                        Text("ETFs and funds don’t have company fundamentals. The technical rating above is the only input here.")
                            .font(.caption)
                            .foregroundStyle(.soft)
                    }
                    if let quarter = model.fundamentals.mostRecentQuarter {
                        Text("Company figures to \(Fmt.date(quarter))\(model.fundamentals.financialCurrency.map { ", reported in \($0)" } ?? "").")
                            .font(.caption).foregroundStyle(.soft)
                    }
                    keyStats
                    keyDates
                    if !model.fundamentalChecks.isEmpty {
                        Divider()
                        ForEach(model.fundamentalChecks) { check in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: check.verdict.systemImage)
                                    .foregroundStyle(check.verdict.color)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(check.scored ? check.title : "\(check.title) (context only)")
                                        .font(.subheadline.weight(.medium))
                                    Text(check.detail).font(.caption).foregroundStyle(.soft)
                                }
                            }
                        }
                        if TSXCatalog.isFinancial(model.symbol) {
                            Text("Debt isn't checked for financial companies, because borrowing and deposits are part of their business.")
                                .font(.caption).foregroundStyle(.soft)
                        }
                    }
                    analystTarget
                }
            }
        }
    }

    @ViewBuilder
    private var keyDates: some View {
        let f = model.fundamentals
        // Yahoo keeps the last report's date until the next one is set.
        let earnings = f.nextEarningsDate.flatMap { $0 >= Calendar.current.startOfDay(for: Date()) ? $0 : nil }
        if earnings != nil || f.exDividendDate != nil || f.dividendRate != nil {
            Divider()
            HStack(alignment: .top) {
                if let e = earnings {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Next earnings").font(.caption).foregroundStyle(.soft)
                        Text(Fmt.date(e)).font(.subheadline)
                    }
                }
                Spacer()
                if let x = f.exDividendDate {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Ex-dividend").font(.caption).foregroundStyle(.soft)
                        Text(Fmt.date(x)).font(.subheadline)
                        if let rate = f.dividendRate {
                            Text("\(Fmt.price(rate))/yr").font(.caption2).foregroundStyle(.soft)
                        }
                    }
                }
            }
        }
    }

    private var keyStats: some View {
        let f = model.fundamentals
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            stat("Market cap", Fmt.bigNumber(f.marketCap))
            stat("P/E (ttm)", Fmt.number(f.trailingPE))
            stat("Fwd P/E", Fmt.number(f.forwardPE))
            stat("Price/Book", Fmt.number(f.priceToBook))
            stat("Div yield", Fmt.percentFromFraction(f.dividendYield))
            stat("Beta", Fmt.number(f.beta))
            stat("52w high", Fmt.price(f.fiftyTwoWeekHigh))
            stat("52w low", Fmt.price(f.fiftyTwoWeekLow))
            if let short = f.shortPercentOfFloat { stat("Short % float", Fmt.percentFromFraction(short)) }
            if let shares = f.sharesShort { stat("Shares short", Fmt.bigNumber(shares)) }
            if let change = f.sharesShortChange(lastSplit: model.lastSplit) { stat("Since last month", Fmt.signedPercent(change * 100)) }
            if let ratio = f.shortRatio { stat("Days to cover", Fmt.number(ratio, decimals: 1)) }
            if let asOf = f.shortInterestDate { stat("Short as of", Fmt.date(asOf)) }
        }
    }

    @ViewBuilder
    private var analystTarget: some View {
        let f = model.fundamentals
        if f.targetMeanPrice != nil || f.recommendationKey != nil {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analyst consensus").font(.caption).foregroundStyle(.soft)
                    Text((f.recommendationKey ?? "—").replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.subheadline.bold())
                }
                Spacer()
                if let t = f.targetMeanPrice {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Mean target").font(.caption).foregroundStyle(.soft)
                        Text(Fmt.price(t)).font(.subheadline.bold().monospacedDigit())
                    }
                }
            }
            if let n = f.numberOfAnalysts {
                Text("From \(n) analysts").font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.soft)
            Spacer()
            Text(value).font(.subheadline.monospacedDigit())
        }
        .padding(.vertical, 2)
    }

    // MARK: News

    @ViewBuilder
    private var newsCard: some View {
        if model.newsLoaded {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("News").font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.news.isEmpty {
                        Text("No recent headlines name this company.")
                            .font(.caption).foregroundStyle(.soft)
                    }
                    ForEach(model.news) { item in
                        if let url = item.link {
                            Link(destination: url) { newsRow(item) }
                                .buttonStyle(.plain)
                        } else {
                            newsRow(item)
                        }
                        if item.id != model.news.last?.id { Divider().opacity(0.4) }
                    }
                    Text("Source: Yahoo Finance. Only headlines that name the company are shown.")
                        .font(.caption2).foregroundStyle(.soft)
                }
            }
        }
    }

    private func newsRow(_ item: NewsItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline).lineLimit(3)
                if let d = item.date {
                    Text(d, format: .relative(presentation: .named))
                        .font(.caption2).foregroundStyle(.soft)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "arrow.up.right.square")
                .font(.caption).foregroundStyle(.soft)
        }
        .contentShape(Rectangle())
    }

    // MARK: misc

    private func errorCard(_ message: String) -> some View {
        Card {
            Label(message, systemImage: "wifi.exclamationmark")
                .font(.subheadline)
                .foregroundStyle(.soft)
        }
    }

    /// A group of reference cards, closed by default, so the verdict and chart come first.
    private func collapsedGroup<Content: View>(_ title: String, detail: String? = nil, cards: CardGroup = .single, @ViewBuilder content: () -> Content) -> some View {
        CollapsibleBubble(title: title, detail: detail, cards: cards, content: content())
    }

    private var disclaimer: some View {
        Text("For research and education only — not financial advice. Ratings are algorithmic signals derived from price data (methodology mirrors TradingView). Market data may be delayed. Always do your own research.")
            .font(.caption2)
            .foregroundStyle(.soft)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
            .padding(.top, 4)
    }

    private func toggleWatchlist() {
        if inWatchlist {
            WatchlistStore.shared.remove(symbol: model.symbol)
        } else {
            WatchlistStore.shared.add(WatchItem(symbol: model.symbol, name: model.quote?.shortName ?? model.name))
        }
        inWatchlist.toggle()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

enum ChartStyleKind: String, CaseIterable {
    case line = "Line"
    case candles = "Candles"
}

/// Simple rounded card container. Inside an open group it draws no box of its own, since the group is the box.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.cardGroup) private var group

    var body: some View {
        if let group {
            if group == .divided { Divider() }
            content.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface()
        }
    }
}

/// How cards show inside an open group: on their own, or several with a line above each.
enum CardGroup {
    case single, divided
}

private struct CardGroupKey: EnvironmentKey {
    static let defaultValue: CardGroup? = nil
}

extension EnvironmentValues {
    var cardGroup: CardGroup? {
        get { self[CardGroupKey.self] }
        set { self[CardGroupKey.self] = newValue }
    }
}

/// A reference group shown as a bubble, like the topics on the Learn tab. Tapping the title opens or closes the group inside the same bubble.
struct CollapsibleBubble<Content: View>: View {
    let title: String
    var detail: String?
    let cards: CardGroup
    let content: Content
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isOpen.toggle() }
            } label: {
                HStack {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.soft) }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.soft)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes this group" : "Opens this group")

            if isOpen {
                VStack(alignment: .leading, spacing: 16) { content }
                    .environment(\.cardGroup, cards)
                    .padding([.horizontal, .bottom], 16)
            }
        }
        .cardSurface()
    }
}

/// Sheet to enter/edit a holding (shares + average cost).
struct PositionEditor: View {
    let symbol: String
    /// The row being edited, or nil when adding a new position.
    let row: Holding?
    /// The stock's other rows, in the accounts it's already held in. A save can't land in one of these accounts.
    let others: [Holding]
    let onSave: (Double, Double, TaxAccount?) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sharesText: String
    @State private var costText: String
    /// "none" when the account isn't set, otherwise a `TaxAccount` raw value.
    @State private var accountChoice: String

    init(symbol: String, row: Holding?, others: [Holding],
         onSave: @escaping (Double, Double, TaxAccount?) -> Void,
         onRemove: @escaping () -> Void) {
        self.symbol = symbol
        self.row = row
        self.others = others
        self.onSave = onSave
        self.onRemove = onRemove
        _sharesText = State(initialValue: row.map { Self.trimmed($0.shares) } ?? "")
        _costText = State(initialValue: row.map { Self.trimmed($0.costBasis) } ?? "")
        // A new position starts in an account the stock isn't held in yet, where possible.
        let firstFree = TaxAccount.allCases.first { account in !others.contains { $0.account == account } }
        _accountChoice = State(initialValue: row?.account?.rawValue ?? firstFree?.rawValue ?? "none")
    }

    /// The account picked, or nil for "not set".
    private var chosenAccount: TaxAccount? {
        accountChoice == "none" ? nil : TaxAccount(rawValue: accountChoice)
    }

    /// True when the chosen account already holds this stock in another row.
    private var conflicts: Bool {
        others.contains { $0.account == chosenAccount }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(symbol) position") {
                    HStack {
                        Text("Shares")
                        Spacer()
                        TextField("0", text: $sharesText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Avg cost / share")
                        Spacer()
                        TextField("0.00", text: $costText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    Picker("Account", selection: $accountChoice) {
                        Text("Not set").tag("none")
                        ForEach(TaxAccount.allCases, id: \.rawValue) { account in
                            Text(account.title).tag(account.rawValue)
                        }
                    }
                } footer: {
                    if conflicts {
                        Text("\(symbol) is already held in this account. Edit that position instead.")
                            .foregroundStyle(Tone.caution)
                    } else {
                        Text("The account lets the Portfolio screen show withholding and placement notes for this holding.")
                    }
                }
                if row != nil {
                    Section {
                        Button("Remove position", role: .destructive) { onRemove() }
                    }
                }
            }
            .navigationTitle("Position")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(Self.parse(sharesText), Self.parse(costText), chosenAccount)
                    }
                    .disabled(conflicts)
                }
            }
        }
    }

    private static func parse(_ s: String) -> Double {
        DecimalInput.parse(s) ?? 0
    }

    private static func trimmed(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(v)
    }
}

/// Sheet to set a target and stop (trade plan) for a stock.
struct TradePlanEditor: View {
    let symbol: String
    let plan: TradePlan?
    let onSave: (TradePlan) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var targetText: String
    @State private var stopText: String

    init(symbol: String, plan: TradePlan?, onSave: @escaping (TradePlan) -> Void) {
        self.symbol = symbol
        self.plan = plan
        self.onSave = onSave
        _targetText = State(initialValue: plan?.target.map { String(format: "%.2f", $0) } ?? "")
        _stopText = State(initialValue: plan?.stop.map { String(format: "%.2f", $0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(symbol) plan") {
                    field("Target (take profit)", $targetText)
                    field("Stop / review", $stopText)
                }
                if plan != nil {
                    Section { Button("Clear plan", role: .destructive) { onSave(TradePlan()) } }
                }
            }
            .navigationTitle("Trade Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(TradePlan(target: parse(targetText), stop: parse(stopText))) }
                }
            }
        }
    }

    private func field(_ label: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("—", text: binding)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func parse(_ s: String) -> Double? {
        let v = Double(s.trimmingCharacters(in: .whitespaces))
        return (v ?? 0) > 0 ? v : nil
    }
}

/// Sheet: risk-based position sizer.
struct PositionSizerSheet: View {
    let symbol: String
    let currency: String?
    let entry: Double
    let stop: Double?
    let target: Double?

    @Environment(\.dismiss) private var dismiss
    @State private var accountText: String
    @State private var riskText: String
    @State private var entryText: String
    @State private var stopText: String

    init(symbol: String, currency: String?, entry: Double, stop: Double?, target: Double?) {
        self.symbol = symbol
        self.currency = currency
        self.entry = entry
        self.stop = stop
        self.target = target
        _accountText = State(initialValue: String(format: "%.0f", SettingsStore.shared.accountSize))
        _riskText = State(initialValue: String(format: "%.0f", SettingsStore.shared.maxRiskPerTrade))
        _entryText = State(initialValue: entry > 0 ? String(format: "%.2f", entry) : "")
        _stopText = State(initialValue: stop.map { String(format: "%.2f", $0) } ?? "")
    }

    private var result: PositionSizeResult {
        PositionSizer.size(account: Double(accountText) ?? 0,
                           maxRiskUSD: Double(riskText) ?? 0,
                           entry: Double(entryText) ?? 0,
                           stop: Double(stopText) ?? 0,
                           target: target)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    money("Account size", $accountText)
                    money("Max risk / trade", $riskText)
                }
                Section("\(symbol) trade") {
                    money("Entry", $entryText)
                    money("Stop", $stopText)
                }
                Section {
                    let r = result
                    row("Shares", "\(r.shares)")
                    row("Position value", Fmt.price(r.positionValue))
                    row("Risk at stop", Fmt.price(r.dollarRisk))
                    if let rr = r.rewardRisk { row("Reward : Risk", String(format: "%.1f : 1", rr)) }
                    if let note = r.note {
                        Text(note).font(.caption).foregroundStyle(Tone.caution)
                    }
                } header: {
                    Text("Result")
                } footer: {
                    Text("All amounts are in \(currency ?? "the stock's own currency"), so enter your account size and max risk in it too. If the price gaps past your stop, you can lose more than the risk shown.")
                }
            }
            .navigationTitle("Position Sizer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { saveDefaults(); dismiss() }
                }
            }
            .onDisappear { saveDefaults() }
        }
    }

    private func saveDefaults() {
        if let a = Double(accountText), a > 0 { SettingsStore.shared.accountSize = a }
        if let m = Double(riskText), m > 0 { SettingsStore.shared.maxRiskPerTrade = m }
    }

    private func money(_ label: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: binding)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label); Spacer(); Text(value).monospacedDigit() }
    }
}

/// Sheet to set a price threshold for a price alert.
struct AddPriceAlertSheet: View {
    let symbol: String
    let kind: PriceAlert.Kind
    let suggested: Double
    let onSave: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(symbol: String, kind: PriceAlert.Kind, suggested: Double, onSave: @escaping (Double) -> Void) {
        self.symbol = symbol
        self.kind = kind
        self.suggested = suggested
        self.onSave = onSave
        // A drawdown is entered as a percentage, starting at a common 20%. Prices start at the current price.
        if kind == .drawdownBelow {
            _text = State(initialValue: "20")
        } else {
            _text = State(initialValue: suggested > 0 ? String(format: "%.2f", suggested) : "")
        }
    }

    private var isDrawdown: Bool { kind == .drawdownBelow }

    private var title: String {
        switch kind {
        case .priceAbove: return "Alert when above"
        case .priceBelow: return "Alert when below"
        case .drawdownBelow: return "Alert when down from high"
        case .ratingBuy, .ratingSell: return "Alert"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(symbol) — \(title)") {
                    HStack {
                        Text(isDrawdown ? "Percent below 1-year high" : "Price")
                        Spacer()
                        TextField(isDrawdown ? "20" : "0.00", text: $text)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .navigationTitle("New Alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let v = DecimalInput.parse(text) ?? 0
                        let valid = isDrawdown ? (v > 0 && v < 100) : v > 0
                        if valid { onSave(v) } else { dismiss() }
                    }
                }
            }
        }
    }
}
