import SwiftUI

/// The error log: failed requests, bad replies and crashes recorded on this device. It's available in every build,
/// so a problem can be looked at and shared without a debug build.
struct DebugLogView: View {
    @State private var entries: [DebugLog.Entry] = []
    @State private var confirmingClear = false

    var body: some View {
        List {
            if entries.isEmpty {
                Text("No problems recorded.")
                    .foregroundStyle(.soft)
                    .cardRow(first: true, last: true)
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.level.rawValue.uppercased())
                            .font(.caption2.bold())
                            .foregroundStyle(color(for: entry.level))
                        Text(entry.category)
                            .font(.caption2)
                            .foregroundStyle(.soft)
                        Spacer()
                        if let date = entry.date {
                            Text(date, format: .dateTime.month().day().hour().minute().second())
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.soft)
                        }
                    }
                    Text(entry.message)
                        .font(.caption)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
                .cardRow(first: entry.id == entries.first?.id, last: entry.id == entries.last?.id)
            }
        }
        .navigationTitle("Error log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Clear", role: .destructive) { confirmingClear = true }
                    .disabled(entries.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: DebugLog.shared.exportText()) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog("Clear the error log?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                DebugLog.shared.clear()
                reload()
            }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear { reload() }
        .refreshable { reload() }
    }

    private func reload() {
        entries = DebugLog.shared.entries()
    }

    private func color(for level: DebugLog.Level) -> Color {
        switch level {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        case .crash: return .purple
        }
    }
}
