import Foundation

/// Saves each ranking's cohort, one file per source per calendar month, so results can be followed forward.
///
/// The files live in their own folder, next to the cache rather than inside it. `DataCache.purge` deletes
/// anything in the cache folder after a week, and `clearAll` empties it. Neither touches this folder, so
/// snapshots survive. They live only on this phone, so a backup file is the only copy if the app is deleted.
public final class RankingHistoryStore: @unchecked Sendable {
    public static let shared = RankingHistoryStore()

    private let directory: URL

    /// - Parameter directory: where the snapshots are kept. The default is the App Group container's
    ///   `tracking` folder, or Application Support when the group isn't available.
    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let fm = FileManager.default
            let base = fm.containerURL(forSecurityApplicationGroupIdentifier: WatchlistStore.appGroupID)
                ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.directory = base.appendingPathComponent("tracking", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Records the cohort for `source` in the calendar month of `takenAt`, unless one is already saved for that
    /// month. The first run of a month is the cohort, so repeated runs don't add more. Returns the saved snapshot,
    /// or nil when nothing was saved.
    @discardableResult
    public func recordIfNeeded(source: String, names: [TrackedName], takenAt: Date = Date()) -> RankingSnapshot? {
        guard !names.isEmpty else { return nil }
        let month = RankingTracking.month(of: takenAt)
        let url = fileURL(source: source, month: month)
        guard !FileManager.default.fileExists(atPath: url.path) else { return nil }

        let snapshot = RankingSnapshot(source: source, month: month, takenAt: takenAt,
                                       methodologyVersion: RankingTracking.methodologyVersion, names: names)
        guard let data = try? JSONEncoder().encode(snapshot) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return snapshot
        } catch {
            return nil
        }
    }

    /// Every saved cohort for a source, oldest first. Unreadable files are skipped.
    public func snapshots(source: String) -> [RankingSnapshot] {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return items
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("\(source)-") }
            .compactMap { url -> RankingSnapshot? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(RankingSnapshot.self, from: data)
            }
            .filter { $0.source == source }
            .sorted { $0.month < $1.month }
    }

    /// The rankings with no cohort yet in the month of `now`.
    public func missingSources(now: Date = Date()) -> [String] {
        let month = RankingTracking.month(of: now)
        return RankingTracking.sources.filter { source in !snapshots(source: source).contains { $0.month == month } }
    }

    /// Adds a cohort from a backup. If that month is already saved, the earlier run stays, since the first run of a
    /// month is the cohort.
    func restore(_ snapshot: RankingSnapshot) throws {
        let url = fileURL(source: snapshot.source, month: snapshot.month)
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode(RankingSnapshot.self, from: data),
           saved.takenAt <= snapshot.takenAt { return }
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }

    /// Removes one saved cohort. Used by tests to clean up after themselves.
    public func remove(_ snapshot: RankingSnapshot) {
        try? FileManager.default.removeItem(at: fileURL(source: snapshot.source, month: snapshot.month))
    }

    private func fileURL(source: String, month: String) -> URL {
        directory.appendingPathComponent("\(source)-\(month).json")
    }
}
