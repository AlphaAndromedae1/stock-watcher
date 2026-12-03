import SwiftUI
import BackgroundTasks

/// The signal log: what has been logged on this phone, the last run, a run in the foreground, the upload, and the export.
struct SignalLogView: View {
    @State private var summary = SignalLogStore.shared.summary()
    @State private var lastRun = SignalLogStore.shared.status()
    @State private var lastUpload = SignalUploader.lastStatus(directory: SignalLogStore.shared.directory)
    @State private var exportFile: URL?
    @State private var hasToken = SignalUploadToken.load() != nil
    @State private var tokenText = ""
    @State private var busy = false
    @State private var nextRun = SessionGuard.nextRunStart(after: Date())
    @State private var queued: Bool?

    var body: some View {
        List {
            Section {
                LabeledContent("Days logged", value: "\(summary.days)")
                LabeledContent("Rows", value: "\(summary.rows)")
                LabeledContent("Size on this phone",
                               value: ByteCountFormatter.string(fromByteCount: Int64(summary.bytes), countStyle: .file))
            }

            Section {
                LabeledContent("Next run", value: nextRun.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Queued with iOS", value: queuedText)
            } footer: {
                Text("iOS picks the exact time, usually overnight while the phone charges. If this says No, open the app once to queue the run.")
            }

            Section {
                if let lastRun {
                    LabeledContent("Finished", value: lastRun.finishedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Logged", value: "\(lastRun.logged)")
                    LabeledContent("Skipped", value: "\(lastRun.skipped)")
                    if lastRun.stoppedOnRateLimit {
                        Text("Yahoo rate-limited this run, so it stopped early. The next run continues.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if lastRun.cancelled {
                        Text("This run was cancelled before it finished.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("No run yet").foregroundStyle(.secondary)
                }
                Button(busy ? "Working…" : "Log now") { logNow() }
                    .disabled(busy)
                if let exportFile {
                    ShareLink("Export CSV", item: exportFile)
                }
            } header: {
                Text("Last run")
            } footer: {
                Text("Each name's rating is saved once per completed session. Background runs are scheduled by iOS, most likely "
                     + "overnight while the phone charges, so some days can be missed. Log now runs the same check here, and takes "
                     + "a couple of minutes.")
            }

            Section {
                if hasToken {
                    LabeledContent("Token", value: "Saved")
                    Button("Upload now") { uploadNow() }
                        .disabled(busy)
                    Button("Remove token", role: .destructive) {
                        SignalUploadToken.remove()
                        hasToken = false
                    }
                } else {
                    SecureField("GitHub token", text: $tokenText)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("Save token") { saveToken() }
                        .disabled(tokenText.trimmingCharacters(in: .whitespaces).isEmpty)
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
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Signal log")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
    }

    @ViewBuilder
    private var uploadSummary: some View {
        if let lastUpload {
            if lastUpload.tokenRejected {
                Text("The token was rejected. Create a new token and save it again.")
                    .font(.caption).foregroundStyle(.red)
            } else {
                LabeledContent("Last upload", value: lastUpload.finishedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Sent", value: "\(lastUpload.uploaded.count) file(s)")
                LabeledContent("Unchanged", value: "\(lastUpload.unchangedCount)")
                if !lastUpload.failed.isEmpty {
                    Text("Not sent this time: \(lastUpload.failed.joined(separator: ", ")). The next run tries again.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            Text("No upload yet").foregroundStyle(.secondary)
        }
    }

    private var queuedText: String {
        switch queued {
        case .none: return "Checking…"
        case .some(true): return "Yes"
        case .some(false): return "No"
        }
    }

    private func checkQueued() {
        BGTaskScheduler.shared.getPendingTaskRequests { requests in
            let found = requests.contains { $0.identifier == SignalLogBackground.identifier }
            DispatchQueue.main.async { queued = found }
        }
    }

    private func saveToken() {
        let token = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        tokenText = ""
        hasToken = SignalUploadToken.save(token)
    }

    private func logNow() {
        busy = true
        Task {
            _ = await SignalLogJob.run()
            busy = false
            reload()
        }
    }

    private func uploadNow() {
        busy = true
        Task {
            _ = await SignalLogJob.uploadNow()
            busy = false
            reload()
        }
    }

    private func reload() {
        nextRun = SessionGuard.nextRunStart(after: Date())
        checkQueued()
        summary = SignalLogStore.shared.summary()
        lastRun = SignalLogStore.shared.status()
        lastUpload = SignalUploader.lastStatus(directory: SignalLogStore.shared.directory)
        exportFile = SignalLogStore.shared.exportFile()
        hasToken = SignalUploadToken.load() != nil
    }
}
