import Foundation
import Combine

/// Looks for a newer build once a day, and when asked in Settings. Each new build is offered in an alert only once.
@MainActor
final class AppUpdateModel: ObservableObject {
    static let shared = AppUpdateModel()

    @Published private(set) var available: Int?
    @Published private(set) var status: String?
    @Published private(set) var isChecking = false
    @Published var showsOffer = false

    private static let checkedKey = "update.checkedAt"
    private static let offeredKey = "update.offered"

    func checkDaily() async {
        let last = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date ?? .distantPast
        guard AppRelease.installed != nil, abs(last.timeIntervalSinceNow) > 24 * 60 * 60 else { return }
        await check()
        if let available, UserDefaults.standard.integer(forKey: Self.offeredKey) < available {
            UserDefaults.standard.set(available, forKey: Self.offeredKey)
            showsOffer = true
        }
    }

    func check() async {
        guard !isChecking else { return }
        guard let installed = AppRelease.installed else {
            status = "This copy can't check for updates."
            return
        }
        isChecking = true
        defer { isChecking = false }
        guard let newest = await AppRelease.fetchNewest() else {
            status = "Couldn't check just now. Try again later."
            return
        }
        UserDefaults.standard.set(Date(), forKey: Self.checkedKey)
        available = newest > installed ? newest : nil
        status = available == nil ? "You have the newest version." : "A new version is ready."
    }
}
