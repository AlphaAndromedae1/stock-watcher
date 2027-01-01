import SwiftUI

struct WatchlistView: View {
    @StateObject private var model = WatchlistViewModel()
    @ObservedObject var router: DeepLinkRouter
    @State private var showingSearch = false

    var body: some View {
        NavigationStack {
            Group {
                if model.items.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationDestination(item: $router.target) { link in
                StockDetailView(symbol: link.symbol, name: link.name)
            }
            .navigationTitle("TSX Watchlist")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !model.items.isEmpty { EditButton() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSearch = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingSearch) {
                NavigationStack {
                    SearchView(onPick: { entry in
                        model.add(WatchItem(symbol: entry.symbol, name: entry.name))
                        showingSearch = false
                    })
                    .navigationTitle("Add Symbol")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingSearch = false }
                        }
                    }
                }
            }
        }
        .task { model.onAppear() }
        .refreshable { await model.refresh() }
    }

    private var list: some View {
        List {
            Section {
                NavigationLink {
                    PortfolioView()
                } label: {
                    portfolioCard
                }
                .cardRow(first: true, last: true)
            }
            Section {
                ForEach(model.items) { item in
                    NavigationLink {
                        StockDetailView(symbol: item.symbol, name: item.name)
                    } label: {
                        QuoteRow(item: item, quote: model.quotes[item.symbol],
                                 spark: model.sparks[item.symbol] ?? [],
                                 holding: model.holdings[item.symbol])
                    }
                    .cardRow(first: item.id == model.items.first?.id, last: item.id == model.items.last?.id)
                }
                .onDelete(perform: model.remove(atOffsets:))
                .onMove(perform: model.move(from:to:))
            } header: {
                HStack {
                    Text("\(model.items.count) stock\(model.items.count == 1 ? "" : "s")")
                    Spacer()
                    if let updated = model.lastUpdated {
                        Text("Updated \(Fmt.time(updated)) · delayed")
                    }
                }
                .font(.footnote).foregroundStyle(.soft).textCase(nil)
            }
        }
        .listStyle(.insetGrouped)
        .overlay(alignment: .top) {
            if model.isLoading && model.quotes.isEmpty {
                ProgressView().padding(.top, 40)
            }
        }
    }

    private var portfolioCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let p = model.portfolio {
                Text("Portfolio · \(p.count < p.total ? "\(p.count) of " : "")\(p.total) holding\(p.total == 1 ? "" : "s")")
                    .font(.footnote).foregroundStyle(.soft)
                Text(Fmt.money(p.marketValue))
                    .font(.title.bold().monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                ChangeText(text: "\(Fmt.signedMoney(p.gain)) (\(Fmt.signedPercent(p.gainPercent)))", up: p.gain >= 0)
                    .font(.subheadline)
                Divider().padding(.vertical, 6)
            } else {
                Text("Portfolio").font(.headline)
            }
            Text("Risk, dividends, tax checks and trade log")
                .font(.footnote).foregroundStyle(.soft)
        }
        .padding(.vertical, 2)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No stocks yet", systemImage: "chart.line.uptrend.xyaxis")
        } description: {
            Text("Add TSX-listed stocks to track their price and see their trend rating.")
        } actions: {
            Button("Add a stock") { showingSearch = true }
                .prominentButton()
        }
    }
}

/// A single watchlist row: name + symbol on the left, price + change on the right.
struct QuoteRow: View {
    let item: WatchItem
    let quote: Quote?
    var spark: [Double] = []
    var holding: Holding? = nil

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(symbolDisplay)
                    .font(.headline)
                Text(item.name)
                    .font(.footnote)
                    .foregroundStyle(.soft)
                    .lineLimit(1)
                if let h = holding, let q = quote {
                    Text("Your P/L \(Fmt.signedPercent(h.gainPercent(at: q.price)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.soft)
                }
            }
            Spacer(minLength: 0)
            if let q = quote {
                if spark.count > 1 {
                    MiniSparkline(values: spark, up: q.isUp)
                        .frame(width: 44, height: 28)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.price(q.price))
                        .font(.headline.monospacedDigit())
                    ChangeText(text: Fmt.signedPercent(q.changePercent), up: q.isUp)
                        .font(.subheadline)
                }
                .frame(minWidth: 80, alignment: .trailing)
            } else {
                ProgressView()
            }
        }
        .padding(.vertical, 2)
    }

    private var symbolDisplay: String {
        item.symbol.replacingOccurrences(of: ".TO", with: "")
            .replacingOccurrences(of: ".V", with: "")
    }
}

#Preview {
    WatchlistView(router: DeepLinkRouter())
}
