import SwiftUI
import UIKit

struct IdeasView: View {
    @StateObject private var model = IdeasViewModel()
    @ObservedObject private var magic = MagicFormulaViewModel.shared
    @ObservedObject private var factors = FactorUniverseViewModel.shared
    @ObservedObject private var overall = OverallViewModel.shared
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
                    OverallCard(model: overall)
                    trendsSection
                    MagicFormulaCard(model: magic)
                    FactorUniverseCard(model: factors)
                    TrackingCard(model: tracking)
                    disclaimer
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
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
            overall.onAppear()
            tracking.reload()
        }
        // A new ranking saves a cohort, so the track record reloads when any of them changes.
        .onChange(of: overall.ranking) { _, _ in tracking.reload() }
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
                        Text(item.name).font(.footnote).foregroundStyle(.soft)
                        Text(Fmt.number(item.quote.price, decimals: item.quote.price > 1000 ? 0 : 2))
                            .font(.headline.monospacedDigit())
                        if item.quote.price == item.quote.previousClose {
                            // Price equals the prior close: no new trades yet, so there's no change to show.
                            Text("No new trades").font(.footnote).foregroundStyle(.soft)
                        } else {
                            ChangeText(text: Fmt.signedPercent(item.quote.changePercent), up: item.quote.isUp)
                                .font(.footnote)
                        }
                        if let trend = item.trend {
                            Text(trend.title)
                                .font(.caption)
                                .foregroundStyle(.soft)
                                .accessibilityLabel(trend.detail)
                        }
                    }
                    .frame(minWidth: 88, maxHeight: .infinity, alignment: .topLeading)
                    .padding(10)
                    .cardSurface(cornerRadius: 12)
                }
            }
            .fixedSize(horizontal: false, vertical: true) // every tile as tall as the tallest
        }
        .scrollClipDisabled() // tiles run to the screen's edge instead of being cut at the padding
    }

    private var trendsSection: some View {
        let uptrends = model.uptrends
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Strongest trends").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !uptrends.isEmpty {
                        Text("\(uptrends.count) stock\(uptrends.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(.soft)
                    }
                }
                if !uptrends.isEmpty {
                    Text("Strongest first.").font(.footnote).foregroundStyle(.soft)
                    Text("In a 20-year test, these ratings didn't predict the next month's returns.")
                        .font(.footnote).foregroundStyle(.soft)
                }
                if let updated = model.lastUpdated {
                    Text("Updated \(Fmt.time(updated))").font(.footnote).foregroundStyle(.soft)
                }
            }
            .padding(.horizontal, 16)

            if let problem = model.loadProblem { CautionNote(problem) }

            if model.isLoading && model.ideas.isEmpty {
                Card {
                    VStack(spacing: 8) {
                        ProgressView(value: model.progress)
                        Text("Analyzing \(TSXCatalog.all.count) TSX stocks… \(Int(model.progress * 100))%")
                            .font(.caption).foregroundStyle(.soft)
                    }
                }
            } else if model.ideas.isEmpty {
                EmptyView() // nothing loaded: the note above says why
            } else if uptrends.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No TSX names in an uptrend right now.")
                            .font(.subheadline.weight(.medium))
                        Text("The technical trend is weak across the board — often a cautious or falling market. Check back, or pull to refresh.")
                            .font(.caption).foregroundStyle(.soft)
                    }
                }
            } else {
                trendGroup(.strongBuy, uptrends)
                trendGroup(.buy, uptrends)
            }
        }
    }

    /// The stocks with one rating, under its name, so the rating isn't repeated on every row.
    @ViewBuilder
    private func trendGroup(_ rating: Recommendation, _ uptrends: [IdeasViewModel.Idea]) -> some View {
        let ideas = uptrends.filter { $0.recommendation == rating }
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Label(rating.trendLabel, systemImage: "arrowtriangle.up.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(rating.color)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                ForEach(ideas) { idea in
                    Divider().padding(.leading, 16)
                    NavigationLink {
                        StockDetailView(symbol: idea.entry.symbol, name: idea.entry.name)
                    } label: {
                        ideaRow(idea)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
        }
    }

    private func ideaRow(_ idea: IdeasViewModel.Idea) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.entry.symbol.replacingOccurrences(of: ".TO", with: "")
                    .replacingOccurrences(of: ".V", with: ""))
                    .font(.headline)
                HStack(spacing: 0) {
                    Text(idea.entry.name).lineLimit(1)
                    if !idea.setups.isEmpty {
                        Text(" · " + idea.setups.map(\.rawValue).joined(separator: ", "))
                            .lineLimit(1).layoutPriority(1)
                    }
                }
                .font(.footnote).foregroundStyle(.soft)
            }
            Spacer(minLength: 4)
            if let q = idea.quote {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.price(q.price)).font(.headline.monospacedDigit())
                    ChangeText(text: Fmt.signedPercent(q.changePercent), up: q.isUp).font(.footnote)
                }
                .layoutPriority(2)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var disclaimer: some View {
        Text("“Strongest trends” ranks stocks by technical rating — recent momentum only, not fundamentals or a recommendation to buy. Market data is delayed. Always do your own research.")
            .font(.caption2)
            .foregroundStyle(.soft)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
    }
}

struct MarketMoodCard: View {
    let mood: MarketMood

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Market Mood").font(.headline)
                    Spacer()
                    if let band = mood.band {
                        HStack(spacing: 6) {
                            Circle().fill(band.mark).frame(width: 10, height: 10)
                            Text(band.label).font(.headline)
                        }
                    }
                }
                if let value = mood.headline {
                    (Text("Cboe VIX ")
                        + Text(Fmt.number(value, decimals: 1)).font(.subheadline.bold()).foregroundColor(.primary)
                        + Text(details))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.soft)
                }
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        ForEach(MarketMood.Band.allCases, id: \.rawValue) { band in
                            Capsule().fill(band == mood.band ? band.mark : Tone.track).frame(height: 9)
                        }
                    }
                    HStack {
                        Text("Calm")
                        Spacer()
                        Text("Panic")
                    }
                    .font(.caption).foregroundStyle(.soft)
                }
                .accessibilityHidden(true)
                if let band = mood.band {
                    Text(band.guidance).font(.footnote)
                }
                // The number is CBOE's S&P 500 VIX (CboeVIX). The TSX has no free feed, so this link goes to its Canadian counterpart.
                if let url = URL(string: "https://www.spglobal.com/spdji/en/indices/indicators/sp-tsx-60-vix-index/#overview") {
                    Link("Canadian counterpart: S&P/TSX 60 VIX", destination: url)
                        .font(.footnote)
                }
            }
        }
    }

    /// The day's change, what the gauge covers, and the day it closed, after the VIX figure.
    private var details: String {
        let change = mood.vix == nil ? nil : mood.vixChangePercent.map { Fmt.signedPercent($0) }
        return [change, "S&P 500", mood.vixCloseLabel.map { "close \($0)" }]
            .compactMap { $0 }.map { " · " + $0 }.joined()
    }
}

#Preview {
    IdeasView()
}
