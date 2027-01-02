import SwiftUI
import WidgetKit

struct SettingsView: View {
    private let store = SettingsStore.shared

    @State private var refreshMinutes = SettingsStore.shared.refreshMinutes
    @State private var defaultRange = SettingsStore.shared.defaultRange
    @State private var wTechnical = SettingsStore.shared.weights.technical
    @State private var wFundamental = SettingsStore.shared.weights.fundamental
    @State private var wAnalyst = SettingsStore.shared.weights.analyst
    @State private var wTarget = SettingsStore.shared.weights.target
    @State private var showClearedAlert = false
    @State private var alertsOn = SettingsStore.shared.alertsEnabled
    @State private var vixOn = SettingsStore.shared.vixAlertEnabled
    @State private var vixLevel = SettingsStore.shared.vixAlertLevel
    @State private var featured = SettingsStore.shared.featuredSymbol ?? ""
    @State private var taxAccount = SettingsStore.shared.taxAccount

    private var watchlistSymbols: [String] { WatchlistStore.shared.load().map(\.symbol) }
    private func displaySymbol(_ s: String) -> String {
        s.replacingOccurrences(of: ".TO", with: "").replacingOccurrences(of: ".V", with: "")
    }

    private var weightTotal: Double { max(wTechnical + wFundamental + wAnalyst + wTarget, 0.0001) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Data") {
                    Picker("Widget refresh", selection: $refreshMinutes) {
                        Text("15 min").tag(15)
                        Text("30 min").tag(30)
                        Text("1 hour").tag(60)
                        Text("2 hours").tag(120)
                    }
                    .onChange(of: refreshMinutes) { _, v in store.refreshMinutes = v }
                    .cardRow(first: true)

                    Picker("Default chart range", selection: $defaultRange) {
                        ForEach(ChartRange.allCases, id: \.self) { r in
                            Text(r.label).tag(r)
                        }
                    }
                    .onChange(of: defaultRange) { _, v in store.defaultRange = v }
                    .cardRow(last: true)
                }

                Section {
                    Picker("Account", selection: $taxAccount) {
                        ForEach(TaxAccount.allCases, id: \.self) { a in
                            Text(a.title).tag(a)
                        }
                    }
                    .onChange(of: taxAccount) { _, v in store.taxAccount = v }
                    .cardRow(first: true, last: true)
                } header: {
                    Text("Tax account")
                } footer: {
                    Text("Used only for the tax notes on each stock's Quant Checks card (for example, U.S. dividend withholding). Not tax advice.")
                }

                Section {
                    weightRow("Technicals", value: $wTechnical).cardRow(first: true)
                    weightRow("Fundamentals", value: $wFundamental).cardRow()
                    weightRow("Analyst consensus", value: $wAnalyst).cardRow()
                    weightRow("Analyst target", value: $wTarget).cardRow()
                    Button("Reset to defaults") { resetWeights() }
                        .font(.subheadline)
                        .cardRow(last: true)
                } header: {
                    Text("Stock Watcher Score weights")
                } footer: {
                    Text("How much each signal counts toward the 0–100 score. Shown as the normalized share.")
                }

                Section {
                    Picker("Featured stock", selection: $featured) {
                        Text("Auto (Top Pick)").tag("")
                        ForEach(watchlistSymbols, id: \.self) { sym in
                            Text(displaySymbol(sym)).tag(sym)
                        }
                    }
                    .onChange(of: featured) { _, v in
                        store.featuredSymbol = v.isEmpty ? nil : v
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    .cardRow(first: true, last: true)
                } header: {
                    Text("Widget")
                } footer: {
                    Text("Which stock the Featured Stock widget shows. Takes effect when app↔widget sharing is active (App Debug shows “Active”); on free sideloads the widget shows the Top Pick instead.")
                }

                Section {
                    Toggle("Enable alerts", isOn: $alertsOn)
                        .onChange(of: alertsOn) { _, on in
                            if on {
                                Task { @MainActor in
                                    let granted = await NotificationManager.shared.requestAuthorization()
                                    alertsOn = granted
                                    store.alertsEnabled = granted
                                    if granted { AppBackground.schedule() }
                                }
                            } else {
                                store.alertsEnabled = false
                            }
                        }
                        .cardRow(first: true)
                    Toggle("Market fear (VIX) alert", isOn: $vixOn)
                        .disabled(!alertsOn)
                        .onChange(of: vixOn) { _, v in store.vixAlertEnabled = v }
                        .cardRow()
                    if alertsOn && vixOn {
                        Stepper(value: $vixLevel, in: SettingsStore.vixAlertLevels) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Notify at \(vixLevel) or higher").monospacedDigit()
                                Text("Market mood: \(MarketMood.band(for: Double(vixLevel)).label)")
                                    .font(.caption).foregroundStyle(.soft)
                            }
                        }
                        .onChange(of: vixLevel) { _, v in store.vixAlertLevel = v }
                        .cardRow()
                    }
                    NavigationLink {
                        AlertsListView()
                    } label: {
                        Label("Manage alerts", systemImage: "bell.badge")
                    }
                    .cardRow(last: true)
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Price and rating alerts are checked in the background and delivered as notifications. Add them from any stock's detail screen. The VIX alert comes once when the VIX reaches your level, and again only after it has been back under it. iOS decides when background checks run, so an alert can be late.")
                }

                BackupSection()

                Section("Cache") {
                    HStack {
                        Text("Storage")
                        Spacer()
                        Text(DataCache.shared.locationDescription)
                            .foregroundStyle(.soft).font(.caption)
                    }
                    .cardRow(first: true)
                    HStack {
                        Text("Cached files")
                        Spacer()
                        Text("\(DataCache.shared.fileCount())").foregroundStyle(.soft)
                    }
                    .cardRow()
                    Button("Clear cache") {
                        DataCache.shared.clearAll()
                        showClearedAlert = true
                    }
                    .cardRow(last: true)
                }

                // The diagnostics screen is for development builds only, so it isn't in the release app.
                #if DEBUG
                Section {
                    NavigationLink {
                        DebugView()
                    } label: {
                        Label("App Debug", systemImage: "ladybug.fill")
                    }
                    .cardRow(first: true, last: true)
                } footer: {
                    Text("Diagnostics for data, App Group sharing and connectivity.")
                }
                #endif

                Section {
                    NavigationLink {
                        DebugLogView()
                    } label: {
                        Label("Error log", systemImage: "exclamationmark.triangle")
                    }
                    .cardRow(first: true, last: true)
                } footer: {
                    Text("Failed requests, bad replies and crashes recorded on this device. Nothing is sent anywhere.")
                }

                Section {
                    NavigationLink {
                        SignalLogView()
                    } label: {
                        Label("Signal log", systemImage: "list.bullet.rectangle")
                    }
                    .cardRow(first: true, last: true)
                } footer: {
                    Text("Each day's ratings, saved on this phone for scoring later. Export it to share.")
                }

                UpdateSection()

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Self.versionString).foregroundStyle(.soft)
                    }
                    .cardRow(first: true)
                    Text("Market data is delayed. Research/education only — not financial advice.")
                        .font(.caption).foregroundStyle(.soft)
                        .cardRow(last: true)
                }
            }
            .navigationTitle("Settings")
            .alert("Cache cleared", isPresented: $showClearedAlert) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func weightRow(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.subheadline)
                Spacer()
                Text("\(Int((value.wrappedValue / weightTotal) * 100))%")
                    .font(.caption.monospacedDigit()).foregroundStyle(.soft)
            }
            Slider(value: value, in: 0...1, step: 0.05)
                .onChange(of: value.wrappedValue) { _, _ in saveWeights() }
        }
    }

    private func saveWeights() {
        store.weights = CompositeEvaluator.Weights(
            technical: wTechnical, fundamental: wFundamental,
            analyst: wAnalyst, target: wTarget)
    }

    private func resetWeights() {
        let d = CompositeEvaluator.Weights.default
        wTechnical = d.technical; wFundamental = d.fundamental
        wAnalyst = d.analyst; wTarget = d.target
        store.weights = d
    }

    static var versionString: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(AppRelease.installed.map(String.init) ?? b))"
    }
}

/// Looks for a newer build, and hands it to TrollStore Lite to install.
private struct UpdateSection: View {
    @ObservedObject private var model = AppUpdateModel.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Button {
                if let build = model.available {
                    openURL(AppRelease.installLink(build))
                } else {
                    Task { await model.check() }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.available == nil ? "Check for updates" : "Install the update")
                    if let status = model.status {
                        Text(status).font(.caption).foregroundStyle(.soft)
                    }
                }
            }
            .disabled(model.isChecking)
            .cardRow(first: true)
            Link("Open the download page", destination: AppRelease.page)
                .cardRow(last: true)
        } header: {
            Text("Updates")
        } footer: {
            Text("The app looks for a new version once a day. TrollStore Lite installs it after you confirm. If Magnifier opens instead, turn on URL Scheme Enabled in TrollStore Lite's settings.")
        }
    }
}

#Preview {
    SettingsView()
}

struct AlertsListView: View {
    @State private var alerts = AlertStore.shared.all()

    var body: some View {
        List {
            if alerts.isEmpty {
                ContentUnavailableView("No alerts", systemImage: "bell.slash",
                                       description: Text("Add alerts from a stock's detail screen."))
                .cardRow(first: true, last: true)
            } else {
                ForEach(alerts) { a in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.symbolDisplay).font(.headline)
                            Text(a.describe).font(.caption).foregroundStyle(.soft)
                        }
                        Spacer()
                        Toggle("", isOn: enabledBinding(a)).labelsHidden()
                    }
                    .cardRow(first: a.id == alerts.first?.id, last: a.id == alerts.last?.id)
                }
                .onDelete { indexSet in
                    for i in indexSet { AlertStore.shared.remove(id: alerts[i].id) }
                    reload()
                }
            }
        }
        .navigationTitle("Alerts")
        .toolbar { if !alerts.isEmpty { EditButton() } }
        .onAppear(perform: reload)
    }

    private func reload() { alerts = AlertStore.shared.all() }

    private func enabledBinding(_ a: PriceAlert) -> Binding<Bool> {
        Binding(
            get: { a.enabled },
            set: { on in
                var copy = a; copy.enabled = on
                AlertStore.shared.update(copy); reload()
            })
    }
}
