import Foundation
import Darwin

/// An on-device error log: failed requests, bad replies, and crashes. It's a plain text file in the app-group container
/// (or the caches folder when the group isn't set up), so failures from the widget land in the same log. Nothing is
/// sent anywhere. The file is kept to a fixed size, dropping the oldest entries first.
public final class DebugLog: @unchecked Sendable {

    public static let shared = DebugLog()

    public enum Level: String, Sendable {
        case info, warning, error, crash
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: Int
        /// When the entry was written. For a crash that happened while the app was stopped, the time it was noticed
        /// at the next launch. Nil only if the stored time can't be read.
        public let date: Date?
        public let level: Level
        public let category: String
        public let message: String
    }

    private let queue = DispatchQueue(label: "stockwatcher.debuglog")
    private let fileURL: URL
    private let maxBytes = 200_000

    /// A C copy of the log's path, for the signal handler. Set once at start, and never changed after that.
    private static var crashPath: UnsafeMutablePointer<CChar>?

    private static let stampFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    public init() {
        let fm = FileManager.default
        let base = fm.containerURL(forSecurityApplicationGroupIdentifier: WatchlistStore.appGroupID)
            ?? fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let folder = base.appendingPathComponent("logs", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("debug-log.txt")
    }

    // MARK: Writing

    /// Adds an entry. Safe to call from any thread, and returns straight away.
    public func record(_ level: Level, category: String, _ message: String) {
        let line = Self.line(level: level, category: category, message: message, date: Date())
        queue.async { self.append(line) }
    }

    /// Call once at launch. Dates any crash lines left by the last session, records the launch, and installs the
    /// handlers that write uncaught exceptions and fatal signals to the log.
    public func start() {
        queue.sync { self.datePendingCrashLines() }
        record(.info, category: "app", "Launched version \(Self.appVersion)")
        installCrashHandlers()
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    private static func line(level: Level, category: String, message: String, date: Date?) -> String {
        let stamp = date.map { stampFormat.string(from: $0) } ?? "-"
        let flat = message.replacingOccurrences(of: "\n", with: " / ")
        return "\(stamp) | \(level.rawValue) | \(category) | \(flat)\n"
    }

    private func append(_ line: String) {
        guard let data = line.data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        }
        trimIfNeeded()
    }

    /// Keeps the file near `maxBytes` by dropping the oldest lines.
    private func trimIfNeeded() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? Int,
              size > maxBytes, let data = try? Data(contentsOf: fileURL) else { return }
        var tail = data.suffix(maxBytes / 2)
        if let newline = tail.firstIndex(of: 0x0A) {
            tail = tail[(newline + 1)...]
        }
        try? Data(tail).write(to: fileURL, options: .atomic)
    }

    // MARK: Reading

    /// Every entry, newest first.
    public func entries() -> [Entry] {
        queue.sync {
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
            var out: [Entry] = []
            for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
                if let entry = Self.parse(String(raw), id: index) { out.append(entry) }
            }
            return Array(out.reversed())
        }
    }

    /// The whole log as plain text, oldest first, for sharing.
    public func exportText() -> String {
        let lines = entries().reversed().map { entry -> String in
            let when = entry.date.map { Self.stampFormat.string(from: $0) } ?? "-"
            return "\(when) | \(entry.level.rawValue) | \(entry.category) | \(entry.message)"
        }
        return lines.isEmpty ? "The error log is empty." : lines.joined(separator: "\n")
    }

    /// Empties the log. Synchronous, so a reload straight after sees the empty file.
    public func clear() {
        queue.sync { try? FileManager.default.removeItem(at: self.fileURL) }
    }

    private static func parse(_ line: String, id: Int) -> Entry? {
        let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4, let level = Level(rawValue: parts[1]) else { return nil }
        let date = parts[0] == "-" ? nil : stampFormat.date(from: parts[0])
        return Entry(id: id, date: date, level: level, category: parts[2], message: parts[3])
    }

    // MARK: Crashes

    /// A crash line written while the app was stopped has no time. At the next launch, those lines get the time they
    /// were noticed, so they sort with the rest of the log.
    private func datePendingCrashLines() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8), text.contains("- | crash |") else { return }
        let now = Self.stampFormat.string(from: Date())
        let fixed = text.components(separatedBy: "\n").map { line -> String in
            line.hasPrefix("- | ") ? now + String(line.dropFirst(1)) : line
        }
        try? fixed.joined(separator: "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private func installCrashHandlers() {
        Self.crashPath = strdup(fileURL.path)

        NSSetUncaughtExceptionHandler { exception in
            let reason = exception.reason ?? "no reason given"
            let stack = exception.callStackSymbols.prefix(12).joined(separator: " / ")
            let line = DebugLog.line(level: .crash, category: "exception", message: "\(exception.name.rawValue): \(reason) at \(stack)", date: Date())
            DebugLog.shared.append(line)
        }

        for sig in [SIGABRT, SIGILL, SIGSEGV, SIGBUS, SIGTRAP, SIGFPE] {
            signal(sig) { received in DebugLog.writeSignalAndStop(received) }
        }
    }

    /// Runs inside a fatal signal, so it only makes system calls and uses no Swift allocations. It writes a line for the
    /// signal, then passes the signal on so the system's own crash handling still runs.
    private static func writeSignalAndStop(_ sig: Int32) {
        let name: StaticString
        switch sig {
        case SIGABRT: name = "SIGABRT"
        case SIGILL: name = "SIGILL"
        case SIGSEGV: name = "SIGSEGV"
        case SIGBUS: name = "SIGBUS"
        case SIGTRAP: name = "SIGTRAP"
        case SIGFPE: name = "SIGFPE"
        default: name = "a fatal signal"
        }
        if let path = crashPath {
            let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
            if fd >= 0 {
                let prefix: StaticString = "- | crash | signal: the app stopped with "
                let suffix: StaticString = " (time shown is when it was noticed)\n"
                _ = write(fd, prefix.utf8Start, prefix.utf8CodeUnitCount)
                _ = write(fd, name.utf8Start, name.utf8CodeUnitCount)
                _ = write(fd, suffix.utf8Start, suffix.utf8CodeUnitCount)
                _ = close(fd)
            }
        }
        signal(sig, SIG_DFL)
        raise(sig)
    }
}
