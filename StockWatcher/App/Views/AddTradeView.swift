import SwiftUI

/// Enter one trade by hand. Nothing is imported. The rate to CAD on the trade date is typed in for U.S. listings,
/// so the adjusted cost base can be kept in CAD.
struct AddTradeView: View {
    var onSave: (TradeRecord) -> Void
    var onCancel: () -> Void

    @State private var symbol = ""
    @State private var isBuy = true
    @State private var date = Date()
    @State private var sharesText = ""
    @State private var priceText = ""
    @State private var currency = "CAD"
    @State private var fxText = "1"
    @State private var feesText = "0"
    @State private var account: TaxAccount = .nonRegistered
    @State private var setupChoice = "None"

    var body: some View {
        Form {
            Section("Trade") {
                TextField("Symbol, e.g. RY.TO", text: $symbol)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Picker("Side", selection: $isBuy) {
                    Text("Buy").tag(true)
                    Text("Sell").tag(false)
                }
                .pickerStyle(.segmented)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                TextField("Shares", text: $sharesText)
                    .keyboardType(.decimalPad)
                TextField("Price per share", text: $priceText)
                    .keyboardType(.decimalPad)
            }

            Section {
                Picker("Listing currency", selection: $currency) {
                    Text("CAD").tag("CAD")
                    Text("USD").tag("USD")
                }
                if currency != "CAD" {
                    TextField("CAD per USD on this date", text: $fxText)
                        .keyboardType(.decimalPad)
                }
            } header: {
                Text("Currency")
            } footer: {
                Text("For a U.S. listing, enter the exchange rate on the trade date. Find it from your broker's statement or the Bank of Canada.")
            }

            Section("Fees and account") {
                TextField("Fees in CAD", text: $feesText)
                    .keyboardType(.decimalPad)
                Picker("Account", selection: $account) {
                    ForEach(TaxAccount.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
            }

            Section {
                Picker("Setup", selection: $setupChoice) {
                    Text("None").tag("None")
                    ForEach(Setup.allCases, id: \.rawValue) { setup in
                        Text(setup.rawValue).tag(setup.rawValue)
                    }
                }
            } footer: {
                Text("The setup is used only for the decision record, which compares setups with XIC.TO.")
            }
        }
        .navigationTitle("Add trade")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if let trade = parsedTrade { onSave(trade) }
                }
                .disabled(parsedTrade == nil)
            }
        }
    }

    /// The trade as entered, or nil while the form is incomplete or a number is invalid.
    private var parsedTrade: TradeRecord? {
        let cleanSymbol = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard !cleanSymbol.isEmpty,
              let shares = number(sharesText), shares > 0,
              let price = number(priceText), price > 0,
              let fees = number(feesText), fees >= 0 else { return nil }

        let fx: Double
        if currency == "CAD" {
            fx = 1
        } else {
            guard let rate = number(fxText), rate > 0 else { return nil }
            fx = rate
        }

        return TradeRecord(symbol: cleanSymbol, date: date, isBuy: isBuy, shares: shares, price: price,
                           currency: currency, fxToCAD: fx, feesCAD: fees, account: account,
                           setup: setupChoice == "None" ? nil : setupChoice)
    }

    /// Reads a number typed with a decimal point or a comma as a thousands separator.
    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }
}
