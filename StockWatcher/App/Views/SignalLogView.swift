import SwiftUI
import BackgroundTasks

/// The signal log: what has been logged on this phone, the last run, a run in the foreground, the upload, and the export.
struct SignalLogView: View {
    // `reload()` fills these in when the screen opens. Settings builds this view on every redraw, so reading the log here
    // would read all of it each time a slider moves.
    @State private var summary = SignalLogStore.Summary(days: 0, rows: 0, bytes: 0)
    @State private var lastRun: SignalLogStatus?
    @State private var lastUpload: UploadStatus?
    @State private var exportFile: URL?
    @State private var hasToken = false
    @State private var tokenText = ""
    @ObservedObject private var activity = SignalLogActivity.shared
    /// The earliest time iOS may start the queued run. Nil when none is queued.
    @State private var nextRun: Date?
    @State private var queued: Bool?
    @State private var lastAutomaticStart: Date?
    @State private var lastAutomaticResult: String?
    @State private var refreshAllowed = true

    var body: some View {
        List {
            Section {
                LabeledContent("Days logged", value: "\(summary.days)").cardRow(first: true)
                LabeledContent("Rows", value: "\(summary.rows)").cardRow()
                LabeledContent("Size on this phone",
                               value: ByteCountFormatter.string(fromByteCount: Int64(summary.bytes), countStyle: .file))
                               .cardRow(last: true)
            }

            Section {
                LabeledContent("Next run", value: nextRunText).cardRow(first: true)
                LabeledContent("Queued with iOS", value: queuedText).cardRow()
                LabeledContent("Last automatic run",
                               value: lastAutomaticStart?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                               .cardRow(last: lastAutomaticResult == nil && refreshAllowed)
                if let lastAutomaticResult {
                    Text(lastAutomaticResult).font(.caption).foregroundStyle(.soft).cardRow(last: refreshAllowed)
                }
                if !refreshAllowed {
                    Text("Background App Refresh is off for this app, so automatic runs can't start. Turn it on in the iPhone's Settings.")
                        .font(.caption).foregroundStyle(Tone.down)
                        .cardRow(last: true)
                }
            } footer: {
                Text("iOS picks the exact time, usually overnight while the phone charges. Swiping the app away in the app switcher or "
                     + "Low Power Mode can stop it. If this says No, open the app once to queue the run.")
            }

            Section {
                if let lastRun {
                    LabeledContent("Finished", value: lastRun.finishedAt.formatted(date: .abbreviated, time: .shortened)).cardRow(first: true)
                    LabeledContent("Logged", value: "\(lastRun.logged)").cardRow()
                    if let filledIn = lastRun.filledIn, filledIn > 0 {
                        LabeledContent("Missed days filled in", value: "\(filledIn)").cardRow()
                    }
                    if let upToDate = lastRun.upToDate {
                        LabeledContent("Already up to date", value: "\(upToDate)").cardRow()
                    }
                    LabeledContent("Skipped", value: "\(lastRun.skipped)").cardRow()
                    if let failed = lastRun.failed, failed > 0 {
                        LabeledContent("Failed to fetch", value: "\(failed)").cardRow()
                    }
                    if lastRun.stoppedOffline == true {
                        Text("The connection kept failing, so this run stopped early. Try again when you're online.")
                            .font(.caption).foregroundStyle(.soft)
                            .cardRow()
                    }
                    if lastRun.stoppedOnRateLimit {
                        Text("Yahoo rate-limited this run, so it stopped early. The next run continues.")
                            .font(.caption).foregroundStyle(.soft)
                            .cardRow()
                    }
                    if lastRun.cancelled {
                        Text("This run was cancelled before it finished.")
                            .font(.caption).foregroundStyle(.soft)
                            .cardRow()
                    }
                } else {
                    Text("No run yet").foregroundStyle(.soft).cardRow(first: true)
                }
                if let lastRun, hasToken, !activity.busy {
                    LabeledContent("Uploaded", value: uploadedText(since: lastRun.finishedAt)).cardRow()
                }
                Button(activity.busy ? activity.status ?? "Working…" : "Log now") { logNow() }
                    .disabled(activity.busy)
                    .cardRow(last: exportFile == nil)
                if let exportFile {
                    ShareLink("Export CSV", item: exportFile).cardRow(last: true)
                }
            } header: {
                Text("Last run")
            } footer: {
                Text("Each name's rating is saved once per completed session. A run also fills in days missed since the log "
                     + "began, going back about 50 trading days, so it doesn't have to run every day. Log now runs the same check here, but only "
                     + "while the app is open: leaving it pauses the run. Stay for about 2 minutes; it uploads when it finishes.")
            }

            Section {
                if hasToken {
                    LabeledContent("Token", value: "Saved").cardRow(first: true)
                    Button("Upload now") { uploadNow() }
                        .disabled(activity.busy)
                        .cardRow()
                    Button("Remove token", role: .destructive) {
                        SignalUploadToken.remove()
                        hasToken = false
                    }
                    .cardRow()
                }
                if !hasToken || lastUpload?.tokenRejected == true {
                    SecureField("GitHub token", text: $tokenText)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .cardRow(first: !hasToken)
                    Button("Save token") { saveToken() }
                        .disabled(tokenText.trimmingCharacters(in: .whitespaces).isEmpty)
                        .cardRow()
                }
                uploadSummary
            } header: {
                Text("Upload")
            } footer: {
                Text("After every run, the files that have changed are sent to a private repository you control, using a token "
                     + "that can write only to that repository. The token stays in this phone's Keychain. "
                     + "Nothing from your portfolio is in these files.")
            }

            Section {
                Text("The log is kept on this phone, outside the cache, so Clear cache leaves it alone. It is lost if the app "
                     + "is deleted, so the upload and the export are your copies.")
                    .font(.caption).foregroundStyle(.soft)
                    .cardRow(first: true, last: true)
            }
        }
        .navigationTitle("Signal log")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: activity.busy) { _, _ in reload() }
    }

    @ViewBuilder
    private var uploadSummary: some View {
        if let lastUpload {
            if lastUpload.tokenRejected {
                Text("The token was rejected, or can't write to the data repository. Paste a new one and save it.")
                    .font(.caption).foregroundStyle(Tone.down)
                    .cardRow(last: true)
            } else {
                LabeledContent("Last upload", value: lastUpload.finishedAt.formatted(date: .abbreviated, time: .shortened)).cardRow()
                if lastUpload.uploaded.isEmpty && lastUpload.failed.isEmpty {
                    LabeledContent("Result", value: "Everything already uploaded").cardRow(last: true)
                } else {
                    LabeledContent("Sent", value: "\(lastUpload.uploaded.count) file(s)").cardRow()
                    LabeledContent("Unchanged", value: "\(lastUpload.unchangedCount)").cardRow(last: lastUpload.failed.isEmpty)
                }
                if !lastUpload.failed.isEmpty {
                    Text("Not sent this time: \(lastUpload.failed.joined(separator: ", ")). The next run tries again.")
                        .font(.caption).foregroundStyle(.soft)
                        .cardRow(last: true)
                }
            }
        } else {
            Text("No upload yet").foregroundStyle(.soft).cardRow(last: true)
        }
    }

    private var queuedText: String {
        switch queued {
        case .none: return "Checking…"
        case .some(true): return "Yes"
        case .some(false): return "No"
        }
    }

    private func uploadedText(since runEnd: Date) -> String {
        guard let lastUpload, lastUpload.finishedAt >= runEnd else { return "Not yet" }
        return lastUpload.tokenRejected || !lastUpload.failed.isEmpty ? "Not all sent" : "Yes"
    }

    private var nextRunText: String {
        guard let nextRun else { return "—" }
        return nextRun > Date() ? "After \(nextRun.formatted(date: .abbreviated, time: .shortened))" : "When iOS allows"
    }

    private func checkQueued() {
        BGTaskScheduler.shared.getPendingTaskRequests { requests in
            let request = requests.first { $0.identifier == SignalLogBackground.identifier }
            DispatchQueue.main.async {
                queued = request != nil
                nextRun = request?.earliestBeginDate
            }
        }
    }

    private func saveToken() {
        let token = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        tokenText = ""
        hasToken = SignalUploadToken.save(token)
    }

    private func logNow() {
        runKeptAwake {
            _ = await SignalLogJob.run { SignalLogActivity.shared.status = $0 }
        }
    }

    private func uploadNow() {
        runKeptAwake {
            _ = await SignalLogJob.uploadNow()
        }
    }

    private func runKeptAwake(_ work: @escaping () async -> Void) {
        guard activity.claim() else { return }
        // A locked screen suspends the app partway through the run.
        UIApplication.shared.isIdleTimerDisabled = true
        // A little more time if the app is left. iOS ends the app if this isn't ended when it expires.
        var extra = UIBackgroundTaskIdentifier.invalid
        let endExtra = {
            guard extra != .invalid else { return }
            UIApplication.shared.endBackgroundTask(extra)
            extra = .invalid
        }
        extra = UIApplication.shared.beginBackgroundTask(expirationHandler: endExtra)
        Task {
            await work()
            UIApplication.shared.isIdleTimerDisabled = false
            activity.release()
            endExtra()
        }
    }

    private func reload() {
        checkQueued()
        lastAutomaticStart = UserDefaults.standard.object(forKey: SignalLogBackground.lastStartKey) as? Date
        lastAutomaticResult = UserDefaults.standard.string(forKey: SignalLogBackground.lastResultKey)
        refreshAllowed = UIApplication.shared.backgroundRefreshStatus == .available
        summary = SignalLogStore.shared.summary()
        lastRun = SignalLogStore.shared.status()
        lastUpload = SignalUploader.lastStatus(directory: SignalLogStore.shared.directory)
        exportFile = SignalLogStore.shared.exportFile()
        hasToken = SignalUploadToken.load() != nil
    }
}
