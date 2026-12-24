import Foundation
import CryptoKit

/// Where the phone's signal files go. The token the user creates can write only to this repository.
public enum UploadTarget {
    public static let owner = "AlphaAndromedae1"
    public static let repo = "stockwatcher-signal-data"
    public static let folder = "phone"
}

/// The network call, behind a protocol so the tests can stand in for GitHub.
public protocol UploadTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: UploadTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// What happened to one file.
public enum UploadOutcome: Equatable, Sendable {
    case uploaded(file: String)
    /// 401 or 403: the token has expired, is wrong, or lacks Contents write. Nothing else is tried in this run.
    case tokenRejected
    /// Anything else. The next run tries this file again.
    case failed(file: String, status: Int?)
}

/// The summary of the last upload run, shown on the Signal log screen.
public struct UploadStatus: Codable, Equatable, Sendable {
    public let finishedAt: Date
    public let uploaded: [String]
    public let failed: [String]
    public let unchangedCount: Int
    public let tokenRejected: Bool

    public init(finishedAt: Date, uploaded: [String], failed: [String], unchangedCount: Int, tokenRejected: Bool) {
        self.finishedAt = finishedAt
        self.uploaded = uploaded
        self.failed = failed
        self.unchangedCount = unchangedCount
        self.tokenRejected = tokenRejected
    }
}

/// Talks to GitHub's contents API, one file at a time.
public struct GitHubContents: Sendable {
    let token: String
    let transport: UploadTransport
    let owner: String
    let repo: String

    public init(token: String, transport: UploadTransport = URLSessionTransport(),
                owner: String = UploadTarget.owner, repo: String = UploadTarget.repo) {
        self.token = token
        self.transport = transport
        self.owner = owner
        self.repo = repo
    }

    enum Lookup: Equatable { case found(sha: String, content: Data?), missing, rejected, failed(Int?) }
    enum Put: Equatable { case ok, conflict, rejected, failed(Int?) }

    func url(for path: String) -> URL? {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(path)")
    }

    func request(_ method: String, _ url: URL, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        // GitHub lets a reply be cached for a minute, and a cached sha or file would be out of date.
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("StockWatcher", forHTTPHeaderField: "User-Agent")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    /// The file's current sha on GitHub, or that it doesn't exist yet.
    func lookup(_ path: String) async -> Lookup {
        guard let url = url(for: path) else { return .failed(nil) }
        do {
            let (data, http) = try await transport.send(request("GET", url))
            switch http.statusCode {
            case 200:
                guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let sha = object["sha"] as? String else { return .failed(200) }
                let content = (object["content"] as? String)
                    .flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
                return .found(sha: sha, content: content)
            case 404: return .missing
            case 401, 403: return .rejected
            default: return .failed(http.statusCode)
            }
        } catch {
            return .failed(nil)
        }
    }

    /// Creates or replaces the file. `sha` is required to replace an existing file.
    func put(_ path: String, content: Data, sha: String?, message: String) async -> Put {
        guard let url = url(for: path), let body = Self.body(content: content, sha: sha, message: message) else {
            return .failed(nil)
        }
        do {
            let (_, http) = try await transport.send(request("PUT", url, body: body))
            switch http.statusCode {
            case 200, 201: return .ok
            case 409, 422: return .conflict
            // GitHub answers 404 to a write when the token can't see the repository.
            case 401, 403, 404: return .rejected
            default: return .failed(http.statusCode)
            }
        } catch {
            return .failed(nil)
        }
    }

    /// GitHub's rows, then the phone's rows for names and days GitHub doesn't have, so a reinstalled or restored app
    /// can't remove history. The row uploaded first wins. Nil when GitHub's copy can't be read as the same kind of file.
    static func merged(remote: Data, local: Data) -> Data? {
        func lines(_ data: Data) -> [Substring] {
            String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        }
        func key(_ line: Substring) -> String {
            line.split(separator: ",", maxSplits: 2).prefix(2).joined(separator: ",")
        }
        let old = lines(remote), new = lines(local)
        guard let header = new.first, old.first == header else { return nil }
        let kept = Set(old.dropFirst().map(key))
        let added = new.dropFirst().filter { !kept.contains(key($0)) }
        return Data(((old + added).joined(separator: "\n") + "\n").utf8)
    }

    static func body(content: Data, sha: String?, message: String) -> Data? {
        var object: [String: String] = ["message": message, "content": content.base64EncodedString()]
        if let sha { object["sha"] = sha }
        return try? JSONSerialization.data(withJSONObject: object)
    }
}

extension GitHubContents {
    /// Creates or updates one file in the phone folder. A conflict means the file changed after the lookup, so the sha is
    /// fetched once more and the update is tried again, once.
    func upload(file: String, content: Data) async -> UploadOutcome {
        let path = "\(UploadTarget.folder)/\(file)"
        let message = "Phone upload: \(file)"
        // A second attempt only after a conflict, with the file looked up again.
        for _ in 1...2 {
            var sha: String?
            var body = content
            switch await lookup(path) {
            case .found(let found, let remote):
                sha = found
                // Price files are replaced whole: mixing two runs' rows would mix their dividend adjustments.
                if file.hasPrefix("signals-") {
                    guard let remote, let merged = Self.merged(remote: remote, local: content) else {
                        return .failed(file: file, status: 200)
                    }
                    body = merged
                }
            case .missing: sha = nil
            case .rejected: return .tokenRejected
            case .failed(let code): return .failed(file: file, status: code)
            }
            switch await put(path, content: body, sha: sha, message: message) {
            case .ok: return .uploaded(file: file)
            case .rejected: return .tokenRejected
            case .failed(let code): return .failed(file: file, status: code)
            case .conflict: continue
            }
        }
        return .failed(file: file, status: 409)
    }
}

/// Uploads the phone's signal and price files after a run. Only files whose content changed since their last successful
/// upload are sent, so an unchanged month costs no request at all.
public enum SignalUploader {
    static let stateName = "uploads.json"          // hash of each file as GitHub last accepted it
    static let statusName = "upload-status.json"   // the last run, for the Signal log screen

    public static func run(directory: URL, token: String, transport: UploadTransport = URLSessionTransport(),
                           now: Date = Date()) async -> UploadStatus {
        let client = GitHubContents(token: token, transport: transport)
        var state = loadState(directory)
        var uploaded: [String] = []
        var failed: [String] = []
        var unchanged = 0
        var rejected = false
        var offline = false

        for file in localFiles(in: directory) {
            guard let data = try? Data(contentsOf: file), !data.isEmpty else { continue }
            let name = file.lastPathComponent
            let hash = sha256Hex(data)
            if state[name] == hash {
                unchanged += 1
                continue
            }
            // With no connection every other file would only wait for its own timeout.
            if offline {
                failed.append(name)
                continue
            }
            if Task.isCancelled { break }
            switch await client.upload(file: name, content: data) {
            case .uploaded:
                uploaded.append(name)
                state[name] = hash
                saveState(state, directory)
            case .tokenRejected:
                rejected = true
            case .failed(_, let code):
                failed.append(name)
                offline = code == nil
            }
            if rejected { break }
        }

        let status = UploadStatus(finishedAt: now, uploaded: uploaded, failed: failed,
                                  unchangedCount: unchanged, tokenRejected: rejected)
        // A run iOS cancelled says nothing about GitHub, so the last real result stays.
        if Task.isCancelled { return status }
        saveStatus(status, directory)
        var line = "Uploaded \(uploaded.count), unchanged \(unchanged), failed \(failed.count)"
        if rejected { line += ", token rejected" }
        DebugLog.shared.record(.info, category: "signal upload", line)
        return status
    }

    public static func lastStatus(directory: URL) -> UploadStatus? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(statusName)) else { return nil }
        return try? JSONDecoder().decode(UploadStatus.self, from: data)
    }

    /// The signal and price files in the log folder, oldest month first. Signals go first: prices can be fetched again,
    /// so signals are what an upload that is cut off must not miss.
    static func localFiles(in directory: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { url in
            let name = url.lastPathComponent
            return url.pathExtension == "csv" && (name.hasPrefix("signals-") || name.hasPrefix("prices-"))
        }
        .sorted {
            let (a, b) = ($0.lastPathComponent, $1.lastPathComponent)
            let (aIsSignals, bIsSignals) = (a.hasPrefix("signals-"), b.hasPrefix("signals-"))
            return aIsSignals == bIsSignals ? a < b : aIsSignals
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func loadState(_ directory: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(stateName)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func saveState(_ state: [String: String], _ directory: URL) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: directory.appendingPathComponent(stateName), options: .atomic)
    }

    static func saveStatus(_ status: UploadStatus, _ directory: URL) {
        guard let data = try? JSONEncoder().encode(status) else { return }
        try? data.write(to: directory.appendingPathComponent(statusName), options: .atomic)
    }
}
