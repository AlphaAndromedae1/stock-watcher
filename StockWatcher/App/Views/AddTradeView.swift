import SwiftUI

/// Enter one trade by hand. Nothing is imported. The rate to CAD on the trade date is typed in for U.S. listings,
/// so the adjusted cost base can be kept in CAD.
struct AddTradeView: View {
    var onSave: (TradeRecord) -> Void
    var onCancel: () -> Void
    /// Set when the form opens from a reconciliation gap, so the placeholder date is flagged for checking.
    private let isDraft: Bool

    @State private var symbol: String
    @State private var isBuy: Bool
    @State private var date: Date
    @State private var sharesText: String
    @State private var priceText: String
    @State private var currency: String
    @State private var fxText: String
    @State private var feesText: String
    @State private var account: TaxAccount
    @State private var setupChoice: String
    /// Says which Bank of Canada day the filled-in rate came from, or that the rate couldn't be fetched.
    @State private var rateNote: String?

    init(draft: TradeDraft? = nil, onSave: @escaping (TradeRecord) -> Void, onCancel: @escaping () -> Void) {
        self.onSave = onSave
        self.onCancel = onCancel
        self.isDraft = draft != nil
        _symbol = State(initialValue: draft?.symbol ?? "")
        _isBuy = State(initialValue: true)
        _date = State(initialValue: draft?.date ?? Date())
        _sharesText = State(initialValue: draft?.shares.map(Self.text) ?? "")
        _priceText = State(initialValue: draft?.price.map(Self.text) ?? "")
        _currency = State(initialValue: draft?.currency ?? "CAD")
        // A U.S. listing needs its exchange rate typed in, so it's left blank rather than guessed.
        _fxText = State(initialValue: (draft?.currency ?? "CAD") == "CAD" ? "1" : "")
        _feesText = State(initialValue: "0")
        _account = State(initialValue: draft?.account ?? .nonRegistered)
        _setupChoice = State(initialValue: "None")
    }

    var body: some View {
        Form {
            if isDraft {
                Section {
                    Text("The date is a placeholder. Replace it with the real purchase date before saving, because the tax checks use it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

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
                    Button("Fill in the Bank of Canada rate for this date") {
                        Task { await fillBankOfCanadaRate() }
                    }
                    if let rateNote {
                        Text(rateNote).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Currency")
            } footer: {
                Text("For a U.S. listing, enter the exchange rate on the trade date. Find it from your broker's statement or the Bank of Canada.")
            }

            Section {
                TextField("Fees in CAD", text: $feesText)
                    .keyboardType(.decimalPad)
                Picker("Account", selection: $account) {
                    ForEach(TaxAccount.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
            } header: {
                Text("Fees and account")
            } footer: {
                Text("Reinvested dividends: enter them as a buy at the reinvestment price, with fees of 0. The dividend is still taxable.")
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

    /// Fills the rate with the Bank of Canada's rate for the trade date, or the last published one before it. The user
    /// can still change it, and the note says which day it came from.
    private func fillBankOfCanadaRate() async {
        if let rate = await BankOfCanadaFX.rate(on: date) {
            fxText = Self.text(rate.usdToCad)
            rateNote = "Bank of Canada rate for \(rate.date)."
        } else {
            rateNote = "Couldn't reach the Bank of Canada. Enter the rate by hand."
        }
    }

    /// The trade as entered, or nil while the form is incomplete or a number is invalid.
    private var parsedTrade: TradeRecord? {
        let cleanSymbol = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard !cleanSymbol.isEmpty,
              let shares = number(sharesText), shares.isFinite, shares > 0,
              let price = number(priceText), price.isFinite, price > 0,
              let fees = number(feesText), fees.isFinite, fees >= 0 else { return nil }

        let fx: Double
        if currency == "CAD" {
            fx = 1
        } else {
            guard let rate = number(fxText), rate.isFinite, rate > 0 else { return nil }
            fx = rate
        }

        return TradeRecord(symbol: cleanSymbol, date: TradeLedger.storedDate(picked: date, in: .current), isBuy: isBuy, shares: shares, price: price,
                           currency: currency, fxToCAD: fx, feesCAD: fees, account: account,
                           setup: setupChoice == "None" ? nil : setupChoice)
    }

    /// A number as text for a field, without trailing zeros. Parsed back by `number`, which ignores locale.
    private static func text(_ value: Double) -> String {
        var out = String(format: "%.4f", value)
        while out.contains("."), out.hasSuffix("0") || out.hasSuffix(".") {
            out.removeLast()
        }
        return out
    }

    /// Reads a typed number in the device's own format, so "1,5" is 1.5 on a comma-decimal device.
    private func number(_ text: String) -> Double? {
        DecimalInput.parse(text)
    }
}
