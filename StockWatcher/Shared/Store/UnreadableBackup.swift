import Foundation

extension UserDefaults {
    /// Keeps saved bytes a store couldn't decode, so the next save doesn't erase them. Only the first copy is kept,
    /// and it's logged once, so Settings › Error log shows where it went.
    func keepUnreadable(_ bytes: Data, forKey key: String) {
        let backupKey = key + ".unreadable"
        guard data(forKey: backupKey) == nil else { return }
        set(bytes, forKey: backupKey)
        DebugLog.shared.record(.error, category: "store",
                               "Saved data under \(key) could not be read. A copy is kept under \(backupKey).")
    }
}
