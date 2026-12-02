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

    /// Queues the next run. Called at launch, when the app goes to the background, and after each run, so one is always queued.
    static func schedule() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = SessionGuard.nextRunStart(after: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func run(_ task: BGProcessingTask) {
        // Queue the next run before this one starts, so a crash or an expiry can't leave none queued.
        schedule()
        let work = Task.detached(priority: .utility) {
            let summary = await SignalLogRunner.run()
            task.setTaskCompleted(success: !summary.stoppedOnRateLimit)
        }
        task.expirationHandler = { work.cancel() }
    }
}
