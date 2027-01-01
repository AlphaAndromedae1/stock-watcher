import SwiftUI

/// The stock that ranks highest on trend, cheapness, quality and steadiness together. When that's a commodity producer or
/// a financial company, the next one that isn't is shown too.
struct OverallCard: View {
    @ObservedObject var model: OverallViewModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ranks highest overall", systemImage: "list.number").font(.headline)
                if model.isRunning {
                    ProgressView(value: model.progress)
                    Text("Comparing \(TSXCatalog.all.count) TSX stocks… \(Int(model.progress * 100))%")
                        .font(.caption).foregroundStyle(.soft)
                } else if let ranking = model.ranking {
                    if ranking.isComplete {
                        result(ranking.picks)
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
                Text("Not advice. A past test can't tell whether this works. From June 2023 to December 2026 the top third beat all the stocks together by about 2.5 points a year after costs, but shuffled rankings did as well about one time in five. An earlier version of the scoring, tested on the same months, was about 1 point ahead. Most first places went to a bank or insurer.")
                    .font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    @ViewBuilder
    private func result(_ picks: [OverallRow]) -> some View {
        ForEach(Array(picks.enumerated()), id: \.element.id) { index, pick in
            if index > 0 {
                Divider()
                Text(index == 2 ? "Next best that's neither"
                     : picks[0].commodity != nil ? "Next best not tied to a commodity" : "Best company outside financials")
                    .font(.subheadline.weight(.medium))
            }
            row(pick)
            if let commodity = pick.commodity {
                Text("This stock moves with \(commodity.rawValue) prices, so its place may say more about them than about the company.")
                    .font(.caption).foregroundStyle(.soft)
            } else if pick.isFinancial {
                Text("Banks, insurers and other financial companies are scored a little differently, and often come first.")
                    .font(.caption).foregroundStyle(.soft)
            }
        }
    }

    private func row(_ row: OverallRow) -> some View {
        NavigationLink {
            StockDetailView(symbol: row.symbol, name: row.name)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(displaySymbol(row.symbol)).font(.title3.bold())
                    Text(row.name).font(.footnote).foregroundStyle(.soft).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(points(row.score)) / 100").font(.headline.monospacedDigit())
                }
                Text("Trend \(points(row.trend)) · Cheapness \(points(row.cheapness)) · Quality \(points(row.quality)) · Steadiness \(points(row.steadiness))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.soft)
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
            Text("Gold, oil and gas, copper and base metal, uranium and fertilizer producers are marked. Pipelines aren't.")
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
