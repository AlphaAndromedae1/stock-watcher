import Foundation

/// Finds newer published builds of this app. iOS doesn't let an app replace itself, so installing is handed to TrollStore
/// through the link it registers. A build's number is the ID of the GitHub run that made it, which only goes up.
public enum AppRelease {
    private static let repository = "AlphaAndromedae1/stock-watcher"
    private static let fileName = "StockWatcher-unsigned.ipa"

    /// This copy's build number. Nil in builds that GitHub didn't make for installing, which never look for updates.
    public static var installed: Int? {
        (Bundle.main.infoDictionary?["BuildRunID"] as? String).flatMap(Int.init)
    }

    public static let page = URL(string: "https://github.com/\(repository)/releases")!

    /// TrollStore and TrollStore Lite both answer this scheme. The address is built here, never read from the download.
    public static func installLink(_ build: Int) -> URL {
        URL(string: "apple-magnifier://install?url=https://github.com/\(repository)/releases/download/ipa-run-\(build)/\(fileName)")!
    }

    /// The newest published build in GitHub's release list. Nil when the list can't be read or holds no build.
    public static func newest(in data: Data) -> Int? {
        struct Release: Decodable {
            struct Asset: Decodable { let name: String }
            let tag_name: String
            let draft: Bool
            let assets: [Asset]
        }
        return (try? JSONDecoder().decode([Release].self, from: data))?
            .filter { release in !release.draft && release.assets.contains { $0.name == fileName } }
            .compactMap { $0.tag_name.hasPrefix("ipa-run-") ? Int($0.tag_name.dropFirst("ipa-run-".count)) : nil }
            .max()
    }

    /// Every release is a pre-release, which GitHub's "latest" address leaves out, so this reads the list.
    public static func fetchNewest() async -> Int? {
        let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=10")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return newest(in: data)
    }
}
