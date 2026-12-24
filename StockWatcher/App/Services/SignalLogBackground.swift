import Foundation
import BackgroundTasks

/// Runs the signal log in the background, once a day after the TSX close. iOS decides when a run happens, most likely
/// overnight while the phone charges. It can be skipped after a force-quit or in Low Power Mode.
enum SignalLogBackground {
    static let identifier = "com.stockwatcher.signallog"

    // The last run iOS started by itself, for the Signal log screen. "Log now" never writes these.
    static let lastStartKey = "signalLog.automaticRun.start"
    static let lastResultKey = "signalLog.automaticRun.result"

    /// Call once, from the app's init. Registering the same identifier twice is an error.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            run(processing)
        }
    }

    /// Queues a run if none is waiting. Called at launch and when the app goes to the background. Submitting again would
    /// replace the waiting run, so opening the app in the evening would push that night's run to the next day.
    static func scheduleIfNeeded() {
        BGTaskScheduler.shared.getPendingTaskRequests { requests in
            guard !requests.contains(where: { $0.identifier == identifier }) else { return }
            schedule()
        }
    }

    private static func schedule() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = SessionGuard.nextRunStart(after: Date())
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            DebugLog.shared.record(.warning, category: "signal log", "The automatic run could not be queued: \(error.localizedDescription)")
        }
    }

    private static func run(_ task: BGProcessingTask) {
        // Written first, so a run iOS kills still leaves a mark.
        UserDefaults.standard.set(Date(), forKey: lastStartKey)
        record("Started, didn't finish")
        // Queue the next run before this one starts, so a crash or an expiry can't leave none queued.
        schedule()
        let work = Task(priority: .utility) { @MainActor in
            // A "Log now" run that iOS suspended resumes in this same time, so wait for it rather than exit.
            while !SignalLogActivity.shared.claim() {
                do {
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                } catch {
                    record("Ran out of time waiting for Log now")
                    task.setTaskCompleted(success: false)
                    return
                }
            }
            let summary = await SignalLogJob.run()
            SignalLogActivity.shared.release()
            record((Task.isCancelled ? "Cut off by iOS: " : "")
                   + "\(summary.logged) logged, \(summary.upToDate) up to date, \(summary.failed) failed")
            task.setTaskCompleted(success: !summary.stoppedOnRateLimit && !summary.stoppedOffline && !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    private static func record(_ result: String) {
        UserDefaults.standard.set(result, forKey: lastResultKey)
        DebugLog.shared.record(.info, category: "signal log", "Automatic run: \(result)")
    }
}
