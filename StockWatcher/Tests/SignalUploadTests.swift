import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// A stand-in for GitHub: it hands out scripted replies in order and records every request.
final class FakeTransport: UploadTransport, @unchecked Sendable {
    struct Sent {
        let method: String
        let path: String
        let body: Data?
    }

    private let lock = NSLock()
    private var script: [(status: Int, body: Data)]
    private(set) var sent: [Sent] = []

    init(_ replies: [(Int, Data)]) {
        script = replies.map { (status: $0.0, body: $0.1) }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        defer { lock.unlock() }
        sent.append(Sent(method: request.httpMethod ?? "", path: request.url?.path ?? "", body: request.httpBody))
        guard !script.isEmpty else { throw URLError(.notConnectedToInternet) }
        let next = script.removeFirst()
        let http = HTTPURLResponse(url: request.url!, statusCode: next.status, httpVersion: nil, headerFields: nil)!
        return (next.body, http)
    }
}

final class SignalUploadTests: XCTestCase {

    private var dir: URL!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func reply(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    private func bodyObject(_ sent: FakeTransport.Sent) -> [String: Any] {
        guard let body = sent.body else { return [:] }
        return (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }

    /// GitHub's reply to a lookup of an existing file.
    private func existing(_ sha: String, _ text: String = "date,symbol\n") -> Data {
        reply(["sha": sha, "content": Data(text.utf8).base64EncodedString(options: .lineLength64Characters)])
    }

    private func sentText(_ sent: FakeTransport.Sent) -> String {
        let base64 = bodyObject(sent)["content"] as? String ?? ""
        return String(decoding: Data(base64Encoded: base64) ?? Data(), as: UTF8.self)
    }

    private let file = "signals-2026-12.csv"
    private let fileContent = Data("date,symbol\n2026-12-01,RY.TO\n".utf8)

    private func client(_ transport: UploadTransport) -> GitHubContents {
        GitHubContents(token: "test-token", transport: transport)
    }

    // MARK: - One file

    func testNewFileIsCreatedWithoutAShaAndPathIsInThePhoneFolder() async {
        let transport = FakeTransport([(404, reply([:])), (201, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .uploaded(file: file))
        XCTAssertEqual(transport.sent.count, 2)
        XCTAssertEqual(transport.sent[1].method, "PUT")
        XCTAssertEqual(transport.sent[1].path, "/repos/AlphaAndromedae1/stockwatcher-signal-data/contents/phone/\(file)")
        XCTAssertNil(bodyObject(transport.sent[1])["sha"])
        XCTAssertEqual(bodyObject(transport.sent[1])["content"] as? String, fileContent.base64EncodedString())
    }

    func testExistingFileIsReplacedUsingItsSha() async {
        let transport = FakeTransport([(200, existing("abc")), (200, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .uploaded(file: file))
        XCTAssertEqual(bodyObject(transport.sent[1])["sha"] as? String, "abc")
    }

    func testAConflictFetchesTheShaOnceMoreAndRetriesOnce() async {
        let transport = FakeTransport([(200, existing("sha1")), (409, reply([:])),
                                       (200, existing("sha2")), (200, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .uploaded(file: file))
        XCTAssertEqual(transport.sent.count, 4)
        XCTAssertEqual(bodyObject(transport.sent[3])["sha"] as? String, "sha2")
    }

    func testTwoConflictsInARowFailTheFile() async {
        let transport = FakeTransport([(200, existing("sha1")), (409, reply([:])),
                                       (200, existing("sha2")), (409, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .failed(file: file, status: 409))
    }

    func testUnauthorizedLookupIsATokenProblemAndNothingElseIsSent() async {
        let transport = FakeTransport([(401, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .tokenRejected)
        XCTAssertEqual(transport.sent.count, 1)
    }

    func testForbiddenWriteIsATokenProblem() async {
        let transport = FakeTransport([(404, reply([:])), (403, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .tokenRejected)
    }

    func testServerErrorFailsOnlyThatFile() async {
        let transport = FakeTransport([(404, reply([:])), (500, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .failed(file: file, status: 500))
    }

    func testRowsOnlyOnGitHubSurviveAndItsRowWinsAClash() async {
        let remote = "date,symbol,rec\n2026-12-01,RY.TO,Buy\n2026-12-01,TD.TO,Sell\n"
        let local = Data("date,symbol,rec\n2026-12-01,RY.TO,Neutral\n2026-12-02,RY.TO,Buy\n".utf8)
        let transport = FakeTransport([(200, existing("a", remote)), (200, reply([:]))])
        _ = await client(transport).upload(file: file, content: local)
        XCTAssertEqual(sentText(transport.sent[1]), remote + "2026-12-02,RY.TO,Buy\n")
    }

    func testASignalFileThatCannotBeReadIsNotOverwritten() async {
        let transport = FakeTransport([(200, reply(["sha": "a", "content": ""]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .failed(file: file, status: 200))
        XCTAssertEqual(transport.sent.count, 1)
    }

    func testAWriteThatAnswersNotFoundIsATokenProblem() async {
        let transport = FakeTransport([(404, reply([:])), (404, reply([:]))])
        let outcome = await client(transport).upload(file: file, content: fileContent)
        XCTAssertEqual(outcome, .tokenRejected)
    }

    // MARK: - A whole run

    private func writeLogFile(_ name: String, _ text: String) {
        try? Data(text.utf8).write(to: dir.appendingPathComponent(name))
    }

    func testARunSkipsFilesThatHaveNotChangedSinceTheLastUpload() async {
        writeLogFile(file, "date,symbol\n2026-12-01,RY.TO\n")
        let first = FakeTransport([(404, reply([:])), (201, reply([:]))])
        let firstStatus = await SignalUploader.run(directory: dir, token: "t", transport: first)
        XCTAssertEqual(firstStatus.uploaded, [file])

        let second = FakeTransport([])
        let secondStatus = await SignalUploader.run(directory: dir, token: "t", transport: second)
        XCTAssertEqual(secondStatus.uploaded, [])
        XCTAssertEqual(secondStatus.unchangedCount, 1)
        XCTAssertTrue(second.sent.isEmpty, "an unchanged file must not cost a request")
    }

    func testAChangedFileIsUploadedAgain() async {
        writeLogFile(file, "date,symbol\n2026-12-01,RY.TO\n")
        _ = await SignalUploader.run(directory: dir, token: "t",
                                     transport: FakeTransport([(404, reply([:])), (201, reply([:]))]))
        writeLogFile(file, "date,symbol\n2026-12-01,RY.TO\n2026-12-02,RY.TO\n")
        let transport = FakeTransport([(200, existing("old")), (200, reply([:]))])
        let status = await SignalUploader.run(directory: dir, token: "t", transport: transport)
        XCTAssertEqual(status.uploaded, [file])
        XCTAssertEqual(bodyObject(transport.sent[1])["sha"] as? String, "old")
    }

    func testATokenProblemStopsTheRunAtOnce() async {
        writeLogFile("signals-2026-11.csv", "a\n")
        writeLogFile("signals-2026-12.csv", "b\n")
        let transport = FakeTransport([(401, reply([:]))])
        let status = await SignalUploader.run(directory: dir, token: "t", transport: transport)
        XCTAssertTrue(status.tokenRejected)
        XCTAssertEqual(transport.sent.count, 1, "the second file must not be tried with a rejected token")
        XCTAssertEqual(status.uploaded, [])
    }

    func testWithNoConnectionOnlyOneFileIsTried() async {
        writeLogFile("signals-2026-11.csv", "a\n")
        writeLogFile("signals-2026-12.csv", "b\n")
        let transport = FakeTransport([])
        let status = await SignalUploader.run(directory: dir, token: "t", transport: transport)
        XCTAssertEqual(transport.sent.count, 1)
        XCTAssertEqual(status.failed, ["signals-2026-11.csv", "signals-2026-12.csv"])
    }

    func testOnlySignalAndPriceFilesAreUploaded() async {
        writeLogFile("signals-2026-12.csv", "a\n")
        writeLogFile("prices-2026-12.csv", "b\n")
        writeLogFile("uploads.json", "{}")
        writeLogFile("notes.csv", "c\n")
        let names = SignalUploader.localFiles(in: dir).map(\.lastPathComponent)
        XCTAssertEqual(names, ["signals-2026-12.csv", "prices-2026-12.csv"])
    }

    func testTheLastStatusIsSaved() async {
        writeLogFile(file, "a\n")
        let status = await SignalUploader.run(directory: dir, token: "t",
                                              transport: FakeTransport([(404, reply([:])), (201, reply([:]))]))
        XCTAssertEqual(SignalUploader.lastStatus(directory: dir), status)
    }
}
