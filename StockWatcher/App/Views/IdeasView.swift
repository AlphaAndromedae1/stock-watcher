import SwiftUI
import UIKit

struct IdeasView: View {
    @StateObject private var model = IdeasViewModel()
    @StateObject private var magic = MagicFormulaViewModel()
    @StateObject private var factors = FactorUniverseViewModel()
    @StateObject private var tracking = TrackingViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !model.overview.isEmpty {
                        overviewStrip
                    }
                    if let mood = model.mood {
                        MarketMoodCard(mood: mood)
                    }
                    trendsCard
                    MagicFormulaCard(model: magic)
                    FactorUniverseCard(model: factors)
                    TrackingCard(model: tracking)
                    disclaimer
                }
                .padding()
            }
            .navigationTitle("Ideas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.isLoading)
                }
            }
        }
        .task {
            model.onAppear()
            magic.onAppear()
            factors.onAppear()
            tracking.reload()
        }
        // A new ranking saves a cohort, so the track record reloads when either ranking changes.
        .onChange(of: magic.ranking) { _, _ in tracking.reload() }
        .onChange(of: factors.ranking) { _, _ in tracking.reload() }
        // Its own task: SwiftUI can cancel this one when the screen redraws mid-refresh, which would fail every request.
        .refreshable { await Task { await model.refresh() }.value }
    }

    private var overviewStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(model.overview) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.caption2).foregroundStyle(.secondary)
                        Text(Fmt.number(item.quote.price, decimals: item.quote.price > 1000 ? 0 : 2))
                            .font(.subheadline.bold().monospacedDigit())
                        if item.quote.price == item.quote.previousClose {
                            // Price equals the prior close: no new trades yet, so there's no change to show.
                            Text("No new trades").font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Text(Fmt.signedPercent(item.quote.changePercent))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.forChange(item.quote.isUp))
                        }
                        if let trend = item.trend {
                            Label(trend.title, systemImage: trend.systemImage)
                                .font(.caption2)
                                .foregroundStyle(trend.bias.color)
                                .accessibilityLabel(trend.detail)
                        }
                    }
                    .frame(minWidth: 72, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                    .cardSurface(cornerRadius: 12)
                }
            }
            .fixedSize(horizontal: false, vertical: true) // every tile as tall as the tallest
        }
        .scrollClipDisabled() // tiles run to the screen's edge instead of being cut at the padding
    }

    private var trendsCard: some View {
        let uptrends = model.uptrends
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Strongest trends", systemImage: "sparkles")
                        .font(.headline)
                    Spacer()
                    if !uptrends.isEmpty {
                        Text("\(uptrends.count)")
                            .font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }

                if let problem = model.loadProblem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }

                if model.isLoading && model.ideas.isEmpty {
                    VStack(spacing: 8) {
                        ProgressView(value: model.progress)
                        Text("Analyzing \(TSXCatalog.all.count) TSX stocks… \(Int(model.progress * 100))%")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if model.ideas.isEmpty {
                    EmptyView() // nothing loaded: the note above says why
                } else if uptrends.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No TSX names in an uptrend right now.")
                            .font(.subheadline.weight(.medium))
                        Text("The technical trend is weak across the board — often a cautious or falling market. Check back, or pull to refresh.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("TSX stocks with the strongest recent uptrend, strongest first.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("In a 20-year test, these ratings didn't predict the next month's returns.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(uptrends.enumerated()), id: \.element.id) { index, idea in
                        NavigationLink {
                            StockDetailView(symbol: idea.entry.symbol, name: idea.entry.name)
                        } label: {
                            ideaRow(idea)
                        }
                        .buttonStyle(.plain)
                        if index < uptrends.count - 1 {
                            Divider().opacity(0.4)
                        }
                    }
                }

                if let updated = model.lastUpdated {
                    Text("Updated \(Fmt.time(updated))")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func ideaRow(_ idea: IdeasViewModel.Idea) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.entry.symbol.replacingOccurrences(of: ".TO", with: "")
                    .replacingOccurrences(of: ".V", with: ""))
                    .font(.headline)
                Text(idea.entry.name)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !idea.setups.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(idea.setups, id: \.self) { s in
                            Text(s.rawValue)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            if let q = idea.quote {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.price(q.price)).font(.subheadline.monospacedDigit())
                    Text(Fmt.signedPercent(q.changePercent))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.forChange(q.isUp))
                }
            }
            recommendationPill(idea.recommendation)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func recommendationPill(_ rec: Recommendation) -> some View {
        Text(rec.trendLabel)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(rec.color, in: Capsule())
            .fixedSize()
    }

    private var disclaimer: some View {
        Text("“Strongest trends” ranks stocks by technical rating — recent momentum only, not fundamentals or a recommendation to buy. Market data is delayed. Always do your own research.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
    }
}

struct MarketMoodCard: View {
    let mood: MarketMood

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Market Mood", systemImage: "gauge.medium")
                        .font(.headline)
                    Spacer()
                    if let band = mood.band {
                        Text(band.label)
                            .font(.subheadline.bold())
                            .foregroundStyle(band.color)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    if let v = mood.headline {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(["Cboe VIX (S&P 500) · Fear gauge", mood.vixCloseLabel.map { "close \($0)" }]
                                .compactMap { $0 }
                                .joined(separator: " · "))
                                .font(.caption2).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(Fmt.number(v, decimals: 1))
                                    .font(.largeTitle.bold().monospacedDigit())
                                if let ch = mood.vixChangePercent, mood.vix != nil {
                                    Text(Fmt.signedPercent(ch))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Color.forChange(ch <= 0)) // VIX down = calmer
                                }
                            }
                        }
                    }
                }

                scale

                // The number is CBOE's S&P 500 VIX (CboeVIX). The TSX has no free feed, so this link goes to its Canadian counterpart.
                if let url = URL(string: "https://www.spglobal.com/spdji/en/indices/indicators/sp-tsx-60-vix-index/#overview") {
                    Link(destination: url) {
                        Label("Canadian counterpart: S&P/TSX 60 VIX · S&P DJI", systemImage: "arrow.up.right.square")
                            .font(.caption2)
                    }
                }

                if let band = mood.band {
                    Text(band.guidance).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var scale: some View {
        HStack(spacing: 4) {
            ForEach(MarketMood.Band.allCases, id: \.rawValue) { b in
                Capsule()
                    .fill(b == mood.band ? b.color : b.color.opacity(0.22))
                    .frame(height: b == mood.band ? 9 : 6)
            }
        }
    }
}

#Preview {
    IdeasView()
}
