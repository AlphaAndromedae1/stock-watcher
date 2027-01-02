import SwiftUI

/// The ten stocks that rank highest on trend, cheapness, quality and steadiness together, with a limit on financial companies.
struct OverallCard: View {
    @ObservedObject var model: OverallViewModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Top \(OverallRanking.listSize) overall", systemImage: "list.number").font(.headline)
                if model.isRunning {
                    ProgressView(value: model.progress)
                    Text("Comparing \(TSXCatalog.all.count) TSX stocks… \(Int(model.progress * 100))%")
                        .font(.caption).foregroundStyle(.soft)
                } else if let ranking = model.ranking {
                    if ranking.isComplete {
                        result(ranking.topList)
                    } else {
                        CautionNote("Only \(ranking.rows.count) of \(ranking.universeSize) stocks had enough figures, which is too few to compare fairly. Try again in a few minutes.")
                    }
                    footer(ranking)
                } else {
                    Text("Compares \(TSXCatalog.all.count) TSX stocks, banks included, on trend, cheapness, quality and steadiness. It runs on your phone and keeps the result for a day.")
                        .font(.caption).foregroundStyle(.soft)
                    Button {
                        Task { await model.run() }
                    } label: {
                        Label("Compare stocks", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                }
                DisclosureGroup("How it's scored") { explanation }.font(.caption)
                Text("Not advice. A past test can't tell whether this works. From June 2023 to December 2026 the top third beat all the stocks together by about 2.5 points a year after costs, but shuffled rankings did as well about one time in five. An earlier version of the scoring, tested on the same months, was about 1 point ahead. Most first places went to a bank or insurer. The top 10 list itself hasn't been tested.")
                    .font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    private func result(_ list: (shown: [OverallRow], skipped: [OverallRow])) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Strongest first, with at most \(OverallRanking.maxFinancials) financial companies.")
                .font(.caption).foregroundStyle(.soft)
            ForEach(Array(list.shown.enumerated()), id: \.element.id) { index, stock in
                if index > 0 { Divider() }
                row(stock, place: index + 1)
            }
            if !list.skipped.isEmpty {
                Text("Left out by that limit: \(list.skipped.map { displaySymbol($0.symbol) }.joined(separator: ", ")).")
                    .font(.caption).foregroundStyle(.soft)
            }
        }
    }

    private func row(_ row: OverallRow, place: Int) -> some View {
        NavigationLink {
            StockDetailView(symbol: row.symbol, name: row.name)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(place)").font(.subheadline.monospacedDigit()).foregroundStyle(.soft)
                    .frame(minWidth: 20, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(displaySymbol(row.symbol)).font(.headline)
                        Text(row.name).font(.footnote).foregroundStyle(.soft).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(points(row.score))").font(.headline.monospacedDigit())
                            .accessibilityLabel("\(points(row.score)) out of 100")
                    }
                    Text("Trend \(points(row.trend)) · Cheap \(points(row.cheapness)) · Quality \(points(row.quality)) · Steady \(points(row.steadiness))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.soft)
                    if let commodity = row.commodity {
                        Text("Moves with \(commodity.rawValue) prices").font(.caption).foregroundStyle(.soft)
                    } else if row.isFinancial {
                        Text("Financial company").font(.caption).foregroundStyle(.soft)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func footer(_ ranking: OverallRanking) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Updated \(Fmt.date(ranking.savedAt)), \(Fmt.time(ranking.savedAt)) · \(ranking.rows.count) of \(ranking.universeSize) compared")
                .font(.caption2).foregroundStyle(.soft)
            if !ranking.excluded.isEmpty {
                DisclosureGroup("Why some stocks are left out") {
                    ForEach(ranking.excluded) { item in
                        HStack(alignment: .top) {
                            Text(displaySymbol(item.symbol)).font(.caption.bold()).frame(width: 56, alignment: .leading)
                            Text(item.reason).font(.caption).foregroundStyle(.soft)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .font(.caption)
            }
            Button {
                Task { await model.run(refresh: true) }
            } label: {
                Label("Run again", systemImage: "arrow.clockwise")
            }
            .font(.subheadline)
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Four parts count equally. Each ratio is used once, but the same profit can feed both cheapness and quality. A part's score is the stock's place among those it's compared with, where 100 is best.")
            Text("**Trend:** the app's trend rating and 12-month momentum.")
            Text("**Cheapness:** earnings and book value against the company's price.")
            Text("**Quality:** return on capital, gross profit, and how well cash backs up earnings. Financial companies use return on equity.")
            Text("**Steadiness:** smaller price swings. Calm stocks returned less than average in the 20-year test, so this favours a smoother ride, not higher returns.")
            Text("Banks, insurers and other financial companies are compared with each other on cheapness and quality, because debt and deposits work differently for them. Earnings leave out one-off gains and charges. Any other company with an operating loss takes last place on earnings and return on capital.")
            Text("The list shows at most \(OverallRanking.maxFinancials) financial companies, so one kind of business can't fill it. That spreads risk, but it hasn't been shown to raise returns. The track record follows the full ranking, without the limit.")
            Text("Gold, oil and gas, copper and base metal, uranium and fertilizer producers are marked, because their place may say more about those prices than about the company. Pipelines aren't.")
        }
        .font(.caption).foregroundStyle(.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func points(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }

    private func displaySymbol(_ symbol: String) -> String {
        symbol.replacingOccurrences(of: ".TO", with: "")
    }
}
