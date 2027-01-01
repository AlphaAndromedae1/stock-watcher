import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

extension Notification.Name {
    static let backupRestored = Notification.Name("backupRestored")
}

/// The backup as a file the system's save screen can write.
private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Saves everything the user entered to one file, and loads it back.
struct BackupSection: View {
    @State private var document: BackupDocument?
    @State private var choosing = false
    /// The chosen file, waiting for the user to confirm. Shown as rows, because a dialog can fail to open while the
    /// file picker is still closing.
    @State private var pending: AppBackup?
    @State private var message: String?
    @State private var restored = false

    var body: some View {
        Section {
            Button("Save a backup") { save() }
                .fileExporter(isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
                              document: document, contentType: .json, defaultFilename: Self.fileName) { result in
                    switch result {
                    case .success: message = "Backup saved."
                    case .failure(let error): message = "The backup wasn't saved. \(error.localizedDescription)"
                    }
                }
                .cardRow(first: true)
            Button("Restore from a backup") { message = nil; choosing = true }
                .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { load($0) }
                .alert("Backup restored", isPresented: $restored) {
                    Button("OK") { NotificationCenter.default.post(name: .backupRestored, object: nil) }
                }
                .cardRow(last: pending == nil && message == nil)
            if let pending {
                Text("Backup from \(pending.savedAt.formatted(date: .abbreviated, time: .shortened)): \(pending.contents). "
                     + "Restoring replaces the watchlist, holdings, trades, plans, alerts and settings on this phone. Saved rankings are only added to.")
                    .font(.footnote)
                    .cardRow()
                Button("Replace with this backup", role: .destructive) { restore(pending) }
                    .cardRow()
                Button("Cancel") { self.pending = nil }
                    .cardRow(last: message == nil)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.soft)
                    .cardRow(last: true)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("One file with your watchlist, holdings, trades, plans, alerts, settings and saved rankings. Keep it somewhere off this phone, such as iCloud Drive. It isn't encrypted, so anyone who opens it can read your holdings and trades. Your GitHub token and the signal log aren't in it.")
        }
    }

    private static var fileName: String {
        let day = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return "StockWatcher-backup-\(day)"
    }

    private func save() {
        message = nil
        do {
            document = BackupDocument(data: try AppBackup.make().encoded())
        } catch {
            message = error.localizedDescription
        }
    }

    private func load(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            pending = try AppBackup.read(Data(contentsOf: url))
        } catch {
            pending = nil
            message = error.localizedDescription
        }
    }

    private func restore(_ backup: AppBackup) {
        do {
            try backup.restore()
        } catch {
            message = "The backup wasn't restored. \(error.localizedDescription)"
            return
        }
        pending = nil
        WidgetCenter.shared.reloadAllTimelines()
        Task { @MainActor in
            // A reinstalled app has to ask again before its alerts can show.
            if SettingsStore.shared.alertsEnabled {
                let granted = await NotificationManager.shared.requestAuthorization()
                SettingsStore.shared.alertsEnabled = granted
                if granted { AppBackground.schedule() }
            }
            restored = true
        }
    }
}
