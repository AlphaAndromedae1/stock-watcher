import XCTest

final class AppReleaseTests: XCTestCase {
    private func release(_ tag: String, draft: Bool = false, file: String = "StockWatcher-unsigned.ipa") -> String {
        "{\"tag_name\": \"\(tag)\", \"draft\": \(draft), \"prerelease\": true, \"assets\": [{\"name\": \"\(file)\"}]}"
    }

    private func newest(_ releases: String...) -> Int? {
        AppRelease.newest(in: Data("[\(releases.joined(separator: ","))]".utf8))
    }

    func testTheHighestPublishedBuildWinsInAnyOrder() {
        XCTAssertEqual(newest(release("ipa-run-53203383219"), release("ipa-run-53213355564"), release("ipa-run-9")), 53213355564)
    }

    func testDraftsOtherTagsAndReleasesWithoutTheAppAreSkipped() {
        XCTAssertEqual(newest(release("ipa-run-5", draft: true), release("v6"), release("ipa-run-7x"),
                              release("ipa-run-8", file: "StockWatcher-dSYMs.zip"), release("ipa-run-4")), 4)
        XCTAssertNil(newest())
        XCTAssertNil(AppRelease.newest(in: Data("{\"message\": \"rate limit\"}".utf8)))
    }

    /// TrollStore reads the address from the link's `url` part.
    func testTheInstallLinkCarriesTheWholeAddress() {
        let parts = URLComponents(url: AppRelease.installLink(42), resolvingAgainstBaseURL: false)
        XCTAssertEqual(parts?.scheme, "apple-magnifier")
        XCTAssertEqual(parts?.host, "install")
        XCTAssertEqual(parts?.queryItems?.first { $0.name == "url" }?.value,
                       "https://github.com/AlphaAndromedae1/stock-watcher/releases/download/ipa-run-42/StockWatcher-unsigned.ipa")
    }
}
