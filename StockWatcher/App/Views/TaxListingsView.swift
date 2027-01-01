import SwiftUI

/// Two facts the tax checks can't read from a ticker: which tickers are the same stock, and which companies count as
/// foreign. The user sets both, and nothing is linked automatically.
struct TaxListingsView: View {
    @ObservedObject var model: PortfolioViewModel

    var body: some View {
        List {
            if model.taxSymbols.isEmpty {
                Text("Stocks appear here once they're in your trade log or holdings.")
                    .font(.caption).foregroundStyle(.soft)
                    .cardRow(first: true, last: true)
            }
            ForEach(model.taxSymbols, id: \.self) { symbol in
                Section(symbol) {
                    let options = linkOptions(symbol)
                    let isLinked = model.tickerLinks[symbol] != nil
                    if !options.isEmpty {
                        Picker("Same stock as", selection: link(symbol)) {
                            Text("None").tag("")
                            ForEach(options, id: \.self) { Text($0).tag($0) }
                        }
                        .cardRow(first: true, last: isLinked)
                    }
                    // A linked ticker takes the residency of the one it counts as.
                    if !isLinked {
                        Picker("Counts as", selection: mark(symbol)) {
                            Text("Guess from the listing").tag(Bool?.none)
                            Text("Canadian company").tag(Bool?.some(false))
                            Text("Foreign property").tag(Bool?.some(true))
                        }
                        .cardRow(first: options.isEmpty, last: true)
                    }
                }
            }
            Section {
                Text("**Same stock as:** use this when you hold one stock under two tickers, such as SHOP and SHOP.TO. The tax checks then share one cost between them.")
                    .cardRow(first: true)
                Text("**Counts as:** Form T1135 and U.S. withholding depend on where the company is resident, not where it trades. Choose Canadian company for a Canadian stock bought in the U.S., and Foreign property for a foreign company that trades in Canada or shares held outside Canada. That includes Canadian Depositary Receipts (CDRs): CIBC says its own are foreign property, and other issuers' are probably the same. The dividend notes use this choice too. A Canadian listing marked Foreign property gets U.S. withholding, unless Yahoo lists the company in another country. A U.S. ticker goes by the country Yahoo lists until you choose.")
                    .cardRow(last: true)
            }
            .font(.caption).foregroundStyle(.soft)
        }
        .navigationTitle("Tickers and residency")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Tickers this one can count as. Links go one step only, so a ticker that others count as can't be linked itself.
    private func linkOptions(_ symbol: String) -> [String] {
        guard !model.tickerLinks.values.contains(symbol) else { return [] }
        let others = model.taxSymbols.filter { $0 != symbol && model.tickerLinks[$0] == nil }
        // Keeps a saved link selectable after its stock leaves the log.
        guard let current = model.tickerLinks[symbol], !others.contains(current) else { return others }
        return others + [current]
    }

    private func link(_ symbol: String) -> Binding<String> {
        Binding(get: { model.tickerLinks[symbol] ?? "" },
                set: { model.tickerLinks[symbol] = $0.isEmpty ? nil : $0 })
    }

    private func mark(_ symbol: String) -> Binding<Bool?> {
        Binding(get: { model.foreignMarks[symbol] }, set: { model.foreignMarks[symbol] = $0 })
    }
}
