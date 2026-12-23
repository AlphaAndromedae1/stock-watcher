import Foundation

/// Whether "Log now" or "Upload now" is running. Shared, so leaving the screen and coming back can't start a second run
/// or upload half of one.
@MainActor
final class SignalLogActivity: ObservableObject {
    static let shared = SignalLogActivity()
    @Published var busy = false
}

/// One signal-log run followed by the upload. Used by the background task and by "Log now".
///
/// The upload runs after the logging and never affects it. If no token is saved, the run just logs.
enum SignalLogJob {
    static func run() async -> SignalLogRunner.Summary {
        let summary = await SignalLogRunner.run()
        if let token = SignalUploadToken.load(), !token.isEmpty {
            _ = await SignalUploader.run(directory: SignalLogStore.shared.directory, token: token)
        }
        return summary
    }

    /// Uploads whatever has changed, without logging first. Nil when no token is saved.
    static func uploadNow() async -> UploadStatus? {
        guard let token = SignalUploadToken.load(), !token.isEmpty else { return nil }
        return await SignalUploader.run(directory: SignalLogStore.shared.directory, token: token)
    }
}
