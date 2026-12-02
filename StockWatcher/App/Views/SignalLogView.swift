import SwiftUI

/// The signal log: what has been logged on this phone, the last run, a run in the foreground, and the export.
struct SignalLogView: View {
    @State private var summary = SignalLogStore.shared.summary()
    @State private var lastRun = SignalLogStore.shared.status()
    @State private var exportFile: URL?   // built when the screen appears, not on every redraw
    @State private var running = false

    var body: some View {
        List {
            Section {
                LabeledContent("Days logged", value: "\(summary.days)")
                LabeledContent("Rows", value: "\(summary.rows)")
                LabeledContent("Size on this phone",
                               value: ByteCountFormatter.string(fromByteCount: Int64(summary.bytes), countStyle: .file))
            }

            Section("Last run") {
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
            }

            Section {
                Button(running ? "Logging…" : "Log now") { logNow() }
                    .disabled(running)
                if let exportFile {
                    ShareLink("Export CSV", item: exportFile)
                }
            } footer: {
                Text("Each name's rating is saved once per completed session. Background runs are scheduled by iOS, most likely "
                     + "overnight while the phone charges, so some days can be missed. Log now runs the same check here, and takes "
                     + "a couple of minutes.")
            }

            Section {
                Text("The log is kept on this phone, outside the cache, so Clear cache leaves it alone. It is lost if the app "
                     + "is deleted, so export it to keep a copy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Signal log")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
    }

    private func logNow() {
        running = true
        Task {
            _ = await SignalLogRunner.run()
            running = false
            reload()
        }
    }

    private func reload() {
        summary = SignalLogStore.shared.summary()
        lastRun = SignalLogStore.shared.status()
        exportFile = SignalLogStore.shared.exportFile()
    }
}
