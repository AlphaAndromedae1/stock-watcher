import Foundation
import Combine

/// Lists the saved ranking cohorts and measures one when the user asks. Nothing is fetched until then.
@MainActor
final class TrackingViewModel: ObservableObject {
    @Published private(set) var cohorts: [RankingSnapshot] = []
    @Published private(set) var reports: [String: CohortReport] = [:]
    @Published private(set) var measuring: String?

    /// Reloads the saved cohorts, newest first. Cheap, since it only reads small files.
    func reload() {
        let store = RankingHistoryStore.shared
        cohorts = (store.snapshots(source: "magic") + store.snapshots(source: "factor"))
            .sorted { $0.takenAt > $1.takenAt }
    }

    func measure(_ snapshot: RankingSnapshot) async {
        guard measuring == nil else { return }
        measuring = snapshot.id
        defer { measuring = nil }
        reports[snapshot.id] = await TrackingRunner.evaluate(snapshot)
    }
}
