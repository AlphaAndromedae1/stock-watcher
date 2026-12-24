import Foundation

/// Whether a log run or an upload is going, from the screen or the background task. Shared, so two can't overlap.
@MainActor
final class SignalLogActivity: ObservableObject {
    static let shared = SignalLogActivity()
    @Published private(set) var busy = false
    /// What the run in progress is doing, for the "Log now" button.
    @Published var status: String?

    /// False when something is already running.
    func claim() -> Bool {
        guard !busy else { return false }
        busy = true
        return true
    }

    func release() {
        status = nil
        busy = false
    }
}

/// One signal-log run followed by the upload. Used by the background task and by "Log now".
///
/// It also uploads before logging, to send what a run iOS cut off left behind. If no token is saved, the run just logs.
enum SignalLogJob {
    static func run(onStatus: (@MainActor @Sendable (String) -> Void)? = nil) async -> SignalLogRunner.Summary {
        await onStatus?("Uploading…")
        _ = await uploadNow()
        let summary = await SignalLogRunner.run { done, total in
            await onStatus?("Working… \(done) of \(total)")
        }
        await onStatus?("Uploading…")
        _ = await uploadNow()
        return summary
    }

    /// Uploads whatever has changed, without logging first. Nil when no token is saved, or the task is cancelled.
    static func uploadNow() async -> UploadStatus? {
        guard !Task.isCancelled, let token = SignalUploadToken.load(), !token.isEmpty else { return nil }
        return await SignalUploader.run(directory: SignalLogStore.shared.directory, token: token)
    }
}
