import SwiftUI

@main
struct StockWatcherApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var restores = 0

    init() {
        // Starts the error log: launch record, crash handlers, and any crash from the last session.
        DebugLog.shared.start()
        // Registered once, here, for the signal log's background run.
        SignalLogBackground.register()
        // UI tests launch with fixed sample market data, so screenshots don't depend on the network or market hours.
        if ProcessInfo.processInfo.arguments.contains(SampleDataProtocol.launchArgument) {
            SampleDataProtocol.enable()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(restores) // a restored backup rebuilds every screen, since they keep copies of what was saved
                .onReceive(NotificationCenter.default.publisher(for: .backupRestored)) { _ in restores += 1 }
                .tint(Color.appAccent)
                .preferredColorScheme(forceClassicCards ? (forceLight ? .light : .dark) : nil)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        AppBackground.schedule()
                        SignalLogBackground.scheduleIfNeeded()
                    }
                }
                .task {
                    SignalLogBackground.scheduleIfNeeded()
                    // Keep the on-device cache from growing: drop anything untouched for a week.
                    await Task.detached(priority: .utility) {
                        _ = DataCache.shared.purge(olderThan: 7 * 24 * 60 * 60)
                    }.value
                }
        }
        .backgroundTask(.appRefresh(AppBackground.refreshID)) {
            AppBackground.schedule() // first, so a check iOS cuts off still has another queued
            await NotificationManager.shared.checkAndNotify()
        }
    }
}
