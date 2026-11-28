import SwiftUI

/// The factor ranking of the TSX universe, run on the phone and cached for a day.
struct FactorUniverseCard: View {
    @ObservedObject var model: FactorUniverseViewModel

    private static let topCount = 20

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                header
                if model.isRunning {
                    runningView
                } else if let ranking = model.ranking {
                    rankingView(ranking)
                } else {
                    introView
                }
                disclaimer
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Factor ranking · TSX", systemImage: "chart.bar.doc.horizontal")
                .font(.headline)
            Spacer()
            if let ranking = model.ranking {
                Text("\(ranking.rows.count) ranked")
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var runningView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: model.progress)
            Text("Scoring \(MagicFormula.universe.count) TSX names… \(Int(model.progress * 100))%")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var introView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Scores the \(MagicFormula.universe.count) non-financial TSX names on value, profitability, accruals, momentum and low volatility. Each factor is a percentile among these names, and the average is the factor score. It runs on your phone and keeps results for a day.")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                Task { await model.run() }
            } label: {
                Label("Run ranking", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func rankingView(_ ranking: FactorRanking) -> some View {
        let top = Array(ranking.rows.prefix(Self.topCount))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Top \(top.count), strongest first. Each factor score is a percentile (100 is the best name in this universe on that factor), averaged across the factors a name has.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(top.enumerated()), id: \.element.id) { index, row in
                NavigationLink {
                    StockDetailView(symbol: row.symbol, name: row.name)
                } label: {
                    rankRow(row)
                }
                .buttonStyle(.plain)
                if index < top.count - 1 {
                    Divider().opacity(0.4)
                }
            }
            footer(ranking)
            Button {
                Task { await model.run(refresh: true) }
            } label: {
                Label("Run again", systemImage: "arrow.clockwise")
            }
            .font(.subheadline)
        }
    }

    private func rankRow(_ row: FactorRow) -> some View {
        HStack(spacing: 10) {
            Text("\(row.rank)")
                .font(.subheadline.bold().monospacedDigit())
                .frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(displaySymbol(row.symbol))
                    .font(.headline)
                Text(row.name)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(factorLine(row))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text("Factor \(percent(row.composite))")
                    .font(.caption.bold().monospacedDigit())
                Text(liquidityLabel(row))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func factorLine(_ row: FactorRow) -> String {
        let parts: [(String, Double?)] = [
            ("Value", row.value),
            ("Profit", row.profitability),
            ("Accruals", row.accruals),
            ("Momentum", row.momentum),
            ("Low vol", row.lowVolatility)
        ]
        return parts.compactMap { part -> String? in
            guard let score = part.1 else { return nil }
            return "\(part.0) \(percent(score))"
        }.joined(separator: " · ")
    }

    private func footer(_ ranking: FactorRanking) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Updated \(Fmt.time(ranking.savedAt)) · \(ranking.excluded.count) of \(ranking.universeSize) excluded")
                .font(.caption2).foregroundStyle(.tertiary)
            if !ranking.excluded.isEmpty {
                DisclosureGroup("Why some names are excluded") {
                    ForEach(ranking.excluded) { item in
                        HStack(alignment: .top) {
                            Text(displaySymbol(item.symbol))
                                .font(.caption.bold())
                                .frame(width: 56, alignment: .leading)
                            Text(item.reason)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .font(.caption)
            }
        }
    }

    private var disclaimer: some View {
        Text("The factor ranking is a screen, not advice, and it isn't part of the Stock Watcher Score. Scores are relative to this universe, not absolute. Factor tendencies have held over long periods but can lag for years.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    /// Average daily value traded, labelled with the trading currency Yahoo reports for the stock
    /// (CAD for most TSX names, USD for any that trade in U.S. dollars).
    private func liquidityLabel(_ row: FactorRow) -> String {
        let amount = Fmt.bigNumber(row.averageDollarVolume)
        guard let currency = row.currency else { return "Avg value \(amount)" }
        return "Avg value \(currency) \(amount)"
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))"
    }

    private func displaySymbol(_ symbol: String) -> String {
        symbol.replacingOccurrences(of: ".TO", with: "").replacingOccurrences(of: ".V", with: "")
    }
}
