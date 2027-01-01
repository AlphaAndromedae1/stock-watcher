import SwiftUI

/// Enter one trade, split or return of capital by hand. Nothing is imported. The rate to CAD on the settlement date is typed
/// in for U.S. listings, so the adjusted cost base can be kept in CAD.
struct AddTradeView: View {
    private enum Kind: String, CaseIterable {
        case buy = "Buy", sell = "Sell", split = "Split", returnOfCapital = "Return of capital"
    }

    var onSave: (TradeRecord) -> Void
    var onCancel: () -> Void
    /// Set when the form opens from a reconciliation gap, so the placeholder date is flagged for checking.
    private let isDraft: Bool

    @State private var symbol: String
    @State private var kind = Kind.buy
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

            Section {
                TextField("Symbol, e.g. RY.TO", text: $symbol)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: kind) { old, new in
                    // A share count must not be saved as a split ratio, or a price as a total amount.
                    if [.split, .returnOfCapital].contains(old) || [.split, .returnOfCapital].contains(new) {
                        sharesText = ""
                        priceText = ""
                    }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
                switch kind {
                case .buy, .sell:
                    TextField("Shares", text: $sharesText)
                        .keyboardType(.decimalPad)
                    TextField("Price per share", text: $priceText)
                        .keyboardType(.decimalPad)
                case .split:
                    TextField("New shares for each old one", text: $sharesText)
                        .keyboardType(.decimalPad)
                case .returnOfCapital:
                    TextField("Total amount in CAD", text: $priceText)
                        .keyboardType(.decimalPad)
                }
            } header: {
                Text("Trade")
            } footer: {
                switch kind {
                case .buy, .sell:
                    EmptyView()
                case .split:
                    Text("Enter 4 for a 4-for-1 split, or 0.1 for a 1-for-10 consolidation. It applies to the stock in every account, so enter it once, and date it the first day the shares trade at the new price. If you hold the stock under two tickers, enter it for each one with the same date.")
                case .returnOfCapital:
                    Text("Only for shares in a non-registered account, and only counted once you've logged their purchase. The amount is in box 42 of the T3 slip. It lowers the cost of your shares. If you sold during the year, enter each payment on its own date.")
                }
            }

            if kind == .buy || kind == .sell { tradeSections }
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

    /// The parts of the form that only a buy or a sell needs.
    @ViewBuilder
    private var tradeSections: some View {
        Section {
            Picker("Listing currency", selection: $currency) {
                Text("CAD").tag("CAD")
                Text("USD").tag("USD")
            }
            // Left at 1, a U.S. trade would save as if one U.S. dollar cost one Canadian dollar.
            .onChange(of: currency) { _, new in
                fxText = new == "CAD" ? "1" : ""
                rateNote = nil
            }
            if currency != "CAD" {
                TextField("CAD per USD on the settlement date", text: $fxText)
                    .keyboardType(.decimalPad)
                Button("Fill in the Bank of Canada rate") {
                    Task { await fillBankOfCanadaRate() }
                }
                if let rateNote {
                    Text(rateNote).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Currency")
        } footer: {
            Text("For a U.S. listing, enter the exchange rate on the settlement date. That's the next business day now, and was two or three business days after the trade before late May 2024. The button works it out from the symbol and date. The CRA uses that date for sales, and the app uses it for purchases too. Trades you've already saved keep the rate you entered.")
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

    /// Fills the rate with the Bank of Canada's rate for the settlement date, or the last published one before it. The
    /// user can still change it, and the note says which day it came from.
    private func fillBankOfCanadaRate() async {
        let settles = TradeLedger.settlementDay(symbol: symbol.trimmingCharacters(in: .whitespaces),
                                                tradedOn: TradeLedger.storedDate(picked: date, in: .current))
        if let rate = await BankOfCanadaFX.rate(on: settles) {
            fxText = Self.text(rate.usdToCad)
            rateNote = "Bank of Canada rate for \(rate.date)."
            // That day's rate comes out in the late afternoon, so a new trade can only get the latest one.
            let settleDay = BankOfCanadaFX.dayText(settles)
            if rate.date < settleDay, settleDay >= BankOfCanadaFX.dayText(Date()) {
                rateNote = "This trade settles on \(settleDay), and that day's rate isn't out yet. This is the latest one, for \(rate.date). To use the exact rate, save the trade after that day."
            }
        } else {
            rateNote = "Couldn't reach the Bank of Canada. Enter the rate by hand."
        }
    }

    /// The trade as entered, or nil while the form is incomplete or a number is invalid.
    private var parsedTrade: TradeRecord? {
        let cleanSymbol = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        guard !cleanSymbol.isEmpty else { return nil }
        let day = TradeLedger.storedDate(picked: date, in: .current)
        if kind == .split || kind == .returnOfCapital {
            guard let amount = number(kind == .split ? sharesText : priceText), amount.isFinite, amount > 0,
                  kind != .split || amount != 1 else { return nil }
            return TradeRecord(symbol: cleanSymbol, date: day, isBuy: false, shares: kind == .split ? amount : 0,
                               price: kind == .split ? 0 : amount, currency: "CAD", fxToCAD: 1, feesCAD: 0,
                               account: .nonRegistered, setup: nil, action: kind == .split ? .split : .returnOfCapital)
        }
        guard let shares = number(sharesText), shares.isFinite, shares > 0,
              let price = number(priceText), price.isFinite, price > 0,
              let fees = number(feesText), fees.isFinite, fees >= 0 else { return nil }

        let fx: Double
        if currency == "CAD" {
            fx = 1
        } else {
            guard let rate = number(fxText), rate.isFinite, rate > 0 else { return nil }
            fx = rate
        }

        return TradeRecord(symbol: cleanSymbol, date: day, isBuy: kind == .buy, shares: shares, price: price,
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
