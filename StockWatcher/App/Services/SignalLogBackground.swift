import Foundation
import BackgroundTasks

/// Runs the signal log in the background, once a day after the TSX close. iOS decides when a run happens, most likely
/// overnight while the phone charges. It can be skipped after a force-quit or in Low Power Mode.
enum SignalLogBackground {
    static let identifier = "com.stockwatcher.signallog"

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
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func run(_ task: BGProcessingTask) {
        // Queue the next run before this one starts, so a crash or an expiry can't leave none queued.
        schedule()
        let work = Task(priority: .utility) { @MainActor in
            // A "Log now" run that iOS suspended resumes in this same time, so wait for it rather than exit.
            while !SignalLogActivity.shared.claim() {
                do {
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                } catch {
                    task.setTaskCompleted(success: false)
                    return
                }
            }
            let summary = await SignalLogJob.run()
            SignalLogActivity.shared.release()
            task.setTaskCompleted(success: !summary.stoppedOnRateLimit && !summary.stoppedOffline && !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }
}
