import Foundation

/// Picks the first result that has data: the primary when it has any, otherwise the fallback. Used where a live request
/// can come back empty, such as gold futures on a weekend.
public enum FirstWithData {
    public static func pick<T>(_ primary: T?, hasData: (T) -> Bool, fallback: () async -> T?) async -> T? {
        if let primary, hasData(primary) { return primary }
        return await fallback()
    }
}
