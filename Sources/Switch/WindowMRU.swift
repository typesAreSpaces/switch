import CoreGraphics
import Foundation

/// In-memory most-recently-used tracking for windows focused via Switch.
/// Touched on every focus + close. Sorted output puts most recent first.
enum WindowMRU {
    private static let lock = NSLock()
    private static var stamps: [CGWindowID: Date] = [:]

    static func touch(_ id: CGWindowID) {
        lock.lock(); defer { lock.unlock() }
        stamps[id] = Date()
    }

    /// Returns `windows` sorted by MRU descending. If `frontmost` is provided, it is pinned to position 0.
    /// Windows with no MRU stamp fall back to their original enumeration order.
    static func sorted(_ windows: [WindowInfo], frontmost: WindowInfo?) -> [WindowInfo] {
        lock.lock()
        let snapshot = stamps
        lock.unlock()

        let rest = windows.filter { $0.id != frontmost?.id }
        let originalIndex = Dictionary(uniqueKeysWithValues: windows.enumerated().map { ($1.id, $0) })
        let sorted = rest.sorted { (a, b) in
            let ta = snapshot[a.id]
            let tb = snapshot[b.id]
            switch (ta, tb) {
            case let (a?, b?): return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil):
                return (originalIndex[a.id] ?? 0) < (originalIndex[b.id] ?? 0)
            }
        }
        if let front = frontmost {
            return [front] + sorted
        }
        return sorted
    }

    static func purge(keeping ids: Set<CGWindowID>) {
        lock.lock(); defer { lock.unlock() }
        stamps = stamps.filter { ids.contains($0.key) }
    }

    /// Picker scope and exclusions do not determine whether a window still exists.
    static func purgeDead() {
        guard let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let liveIDs = Set(raw.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        purge(keeping: liveIDs)
    }
}
