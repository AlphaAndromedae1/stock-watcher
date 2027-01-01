import Foundation

/// One name's rating on one completed session, as the signal log records it.
public struct SignalRow: Equatable, Sendable {
    public let date: String        // yyyy-MM-dd of the session the rating is for
    public let symbol: String
    public let votes: Int          // indicators that voted
    public let avg: Double         // summary average, -1...1
    public let rec: String         // Strong Buy ... Strong Sell
    public let flow: String
    public let setups: String      // setup names, joined with "|"
    public let close: Double
    public let fetchedAt: String   // when the bars were downloaded, ISO 8601 UTC

    public init(date: String, symbol: String, votes: Int, avg: Double, rec: String, flow: String,
                setups: String, close: Double, fetchedAt: String) {
        self.date = date
        self.symbol = symbol
        self.votes = votes
        self.avg = avg
        self.rec = rec
        self.flow = flow
        self.setups = setups
        self.close = close
        self.fetchedAt = fetchedAt
    }
}

/// One name's daily prices for one completed session, as the price log records them, adjusted for dividends and splits.
public struct PriceRow: Equatable, Sendable {
    public let date: String   // yyyy-MM-dd
    public let symbol: String
    public let open: Double
    public let close: Double

    public init(date: String, symbol: String, open: Double, close: Double) {
        self.date = date
        self.symbol = symbol
        self.open = open
        self.close = close
    }
}

/// The last run of the signal log, shown on its screen.
public struct SignalLogStatus: Codable, Equatable, Sendable {
    public let finishedAt: Date
    public let logged: Int
    public let skipped: Int
    public let stoppedOnRateLimit: Bool
    public let cancelled: Bool
    // Optional so a status saved by an earlier build still reads.
    public let failed: Int?
    public let upToDate: Int?
    public let stoppedOffline: Bool?
    public let filledIn: Int?

    public init(finishedAt: Date, logged: Int, skipped: Int, stoppedOnRateLimit: Bool, cancelled: Bool,
                failed: Int? = nil, upToDate: Int? = nil, stoppedOffline: Bool? = nil,
                filledIn: Int? = nil) {
        self.finishedAt = finishedAt
        self.logged = logged
        self.skipped = skipped
        self.stoppedOnRateLimit = stoppedOnRateLimit
        self.cancelled = cancelled
        self.failed = failed
        self.upToDate = upToDate
        self.stoppedOffline = stoppedOffline
        self.filledIn = filledIn
    }
}

/// The signal log: one CSV file per month, one row per name per completed session.
///
/// The folder sits beside the rating-history folder, not in the cache. `DataCache.purge` and `clearAll` never touch it,
/// and it is included in backups. It is lost if the app is deleted, so the export is the user's copy.
public final class SignalLogStore: @unchecked Sendable {
    public static let shared = SignalLogStore()

    /// Column names. `date`, `symbol` and `rec` match the replay and scoring scripts.
    public static let header = "date,symbol,votes,avg,rec,flow,setups,close,fetched_at"
    public static let priceHeader = "date,symbol,open,close"

    public let directory: URL
    private let lock = NSLock()

    /// - Parameter directory: where the files are kept. The default is the App Group container's `signal-log` folder,
    ///   or Application Support when the group isn't available.
    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let fm = FileManager.default
            let base = fm.containerURL(forSecurityApplicationGroupIdentifier: WatchlistStore.appGroupID)
                ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.directory = base.appendingPathComponent("signal-log", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// Adds the rows that aren't logged yet (same date and symbol). Each month's file is read, extended and written
    /// back in one step, so a run that is stopped can't leave a half-written line. Returns the number of rows added.
    @discardableResult
    public func append(_ rows: [SignalRow]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var added = 0
        let byMonth = Dictionary(grouping: rows) { String($0.date.prefix(7)) }
        for (month, group) in byMonth.sorted(by: { $0.key < $1.key }) {
            let url = fileURL(month: month)
            var lines = readLines(url)
            if lines.isEmpty { lines = [Self.header] }
            var logged = Set(lines.dropFirst().compactMap(Self.key))
            var fresh = 0
            for row in group.sorted(by: { $0.symbol < $1.symbol }) {
                let key = "\(row.date),\(row.symbol)"
                guard !logged.contains(key) else { continue }
                logged.insert(key)
                lines.append(Self.line(for: row))
                fresh += 1
            }
            guard fresh > 0 else { continue }
            if write(lines, to: url) { added += fresh }
        }
        return added
    }

    /// The newest logged session (yyyy-MM-dd) for each symbol.
    public func lastLoggedDates() -> [String: String] {
        loggedDates().compactMapValues { $0.max() }
    }

    /// Every logged session (yyyy-MM-dd) for each symbol.
    public func loggedDates() -> [String: Set<String>] {
        dates(prefix: "signals-")
    }

    /// The newest saved price session for each symbol.
    public func lastPriceDates() -> [String: String] {
        dates(prefix: "prices-").compactMapValues { $0.max() }
    }

    private func dates(prefix: String) -> [String: Set<String>] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String: Set<String>] = [:]
        for url in monthFiles(prefix) {
            for line in readLines(url).dropFirst() {
                let parts = line.split(separator: ",", maxSplits: 2)
                guard parts.count >= 2 else { continue }
                out[String(parts[1]), default: []].insert(String(parts[0]))
            }
        }
        return out
    }

    /// Days, rows and bytes on this phone.
    public struct Summary: Equatable, Sendable {
        public let days: Int
        public let rows: Int
        public let bytes: Int
    }

    public func summary() -> Summary {
        lock.lock()
        defer { lock.unlock() }
        var days = Set<String>()
        var rows = 0
        var bytes = 0
        for url in monthFiles() {
            bytes += (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            for line in readLines(url).dropFirst() {
                rows += 1
                days.insert(String(line.prefix { $0 != "," }))
            }
        }
        return Summary(days: days.count, rows: rows, bytes: bytes)
    }

    /// Every month in one CSV with one header, written to the temporary folder for sharing. Nil when nothing is logged.
    public func exportFile() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        var lines: [String] = [Self.header]
        for url in monthFiles() {
            lines.append(contentsOf: readLines(url).dropFirst())
        }
        guard lines.count > 1 else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("stockwatcher-signal-log.csv")
        return write(lines, to: out) ? out : nil
    }

    public func status() -> SignalLogStatus? {
        guard let data = try? Data(contentsOf: statusURL) else { return nil }
        return try? JSONDecoder().decode(SignalLogStatus.self, from: data)
    }

    public func save(status: SignalLogStatus) {
        guard let data = try? JSONEncoder().encode(status) else { return }
        try? data.write(to: statusURL, options: .atomic)
    }

    /// Sets the price rows, replacing any row already logged for the same date and symbol. Each run passes the whole year
    /// it fetched, so every row shares that run's adjustment for dividends and splits. A monthly file is only rewritten
    /// when one of its rows changes. Returns the number of rows that were added or changed.
    @discardableResult
    public func upsertPrices(_ rows: [PriceRow]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var changed = 0
        let byMonth = Dictionary(grouping: rows) { String($0.date.prefix(7)) }
        for (month, group) in byMonth.sorted(by: { $0.key < $1.key }) {
            let url = directory.appendingPathComponent("prices-\(month).csv")
            var table: [String: String] = [:]   // "date,symbol" -> the CSV line
            for line in readLines(url).dropFirst() {
                if let k = Self.key(line) { table[k] = line }
            }
            var edits = 0
            for row in group {
                let k = "\(row.date),\(row.symbol)"
                let line = [row.date, row.symbol, String(format: "%.4f", row.open), String(format: "%.4f", row.close)]
                    .joined(separator: ",")
                if table[k] != line {
                    table[k] = line
                    edits += 1
                }
            }
            guard edits > 0 else { continue }
            let lines = [Self.priceHeader] + table.keys.sorted().compactMap { table[$0] }
            if write(lines, to: url) { changed += edits }
        }
        return changed
    }

    // MARK: - Files

    private var statusURL: URL { directory.appendingPathComponent("status.json") }

    private func fileURL(month: String) -> URL {
        directory.appendingPathComponent("signals-\(month).csv")
    }

    private func monthFiles(_ prefix: String = "signals-") -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "csv" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func readLines(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    @discardableResult
    private func write(_ lines: [String], to url: URL) -> Bool {
        let text = lines.joined(separator: "\n") + "\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// `date,symbol` from a CSV line, used to spot rows already logged.
    private static func key(_ line: String) -> String? {
        let parts = line.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        return "\(parts[0]),\(parts[1])"
    }

    private static func line(for row: SignalRow) -> String {
        [row.date,
         row.symbol,
         String(row.votes),
         String(format: "%.6f", row.avg),
         row.rec,
         row.flow,
         row.setups.replacingOccurrences(of: ",", with: ";"),
         String(format: "%.4f", row.close),
         row.fetchedAt].joined(separator: ",")
    }
}
