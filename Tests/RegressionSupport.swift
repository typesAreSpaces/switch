import AppKit

// Keep the model deterministic without activating, closing, or capturing real windows.
struct WindowInfo: Identifiable, Hashable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let bounds: CGRect
    var spaceID: Int?
    var isCrossSpace = false
    var isMinimized = false
    var isHidden = false
    var spaceLabel: String?
    var isFullscreenSpace = false
    var isWindowless = false
    var bundleID: String?
}

enum WindowEnumerator {
    struct Enumeration {
        var activeSpace: [WindowInfo]
        var crossSpace: [WindowInfo]
        var windowOwningPIDs: Set<pid_t> { Set((activeSpace + crossSpace).map { $0.pid }) }
    }
    static var fixture = Enumeration(activeSpace: [], crossSpace: [])
    static func onScreenWindows() -> [WindowInfo] { fixture.activeSpace }
    static func liveWindowIDs() -> Set<CGWindowID>? { Set((fixture.activeSpace + fixture.crossSpace).map(\.id)) }
    static func enumerate(scope: HotkeyManager.Mode, frontmostPID: pid_t?, forceGlobal: Bool) -> Enumeration { fixture }
    static func currentWindows(scope: HotkeyManager.Mode, frontmostPID: pid_t?) -> [WindowInfo] { fixture.activeSpace + fixture.crossSpace }
    static func spaceRepresentatives(frontmostPID: pid_t?) -> [WindowInfo] { currentWindows(scope: .spaces, frontmostPID: frontmostPID) }
    static func windowOwningPIDs(scope: HotkeyManager.Mode, frontmostPID: pid_t?) -> Set<pid_t> { Set(currentWindows(scope: scope, frontmostPID: frontmostPID).map(\.pid)) }
}

@MainActor final class SwitchPreferences {
    static let shared = SwitchPreferences()
    nonisolated static let stickyModeKey = "switch.stickyMode"
    nonisolated static let typeToFilterKey = "switch.typeToFilter"
    var staticOrder = false
    var currentDisplayOnly = false
    var appOrder: [String] = []
    var mruMixSpaces = true
    var includeWindowlessApps = false
    var blacklist: Set<String> = []
    var pinnedBundleIDs: Set<String> = []
    var stickyMode = false
    var showThumbnails = false
    var verticalList = false
    var gridColumns = 4
}

enum AXWindowCache {
    static func capture(pids: Set<pid_t>) {}
    static func purgeDead() {}
    static func purge(keeping: Set<CGWindowID>) {}
}

actor WindowSnapshotter {
    static let shared = WindowSnapshotter()
    private var active = 0
    private var maximumActive = 0
    private var requests: [CGWindowID] = []
    private var returnsImages = false
    func configureForTesting() {
        maximumActive = 0
        requests = []
        returnsImages = true
    }
    func statistics() -> (active: Int, maximum: Int, requests: [CGWindowID]) {
        (active, maximumActive, requests)
    }
    func purge(keeping: Set<CGWindowID>) {}
    func snapshot(for id: CGWindowID, force: Bool) async -> NSImage? {
        guard returnsImages else { return nil }
        active += 1
        maximumActive = max(maximumActive, active)
        requests.append(id)
        defer { active -= 1 }
        // Model an asynchronous screenshot so cancellation and overlap are exercised.
        do { try await Task.sleep(nanoseconds: 20_000_000) } catch { return nil }
        return NSImage(size: NSSize(width: 10, height: 10))
    }
}

enum WindowFocuser { static func focus(_ window: WindowInfo) {} }
enum WindowCloser {
    static var succeeds = true
    static func close(_ window: WindowInfo) -> Bool { succeeds }
}
enum AppCloser { static func close(_ window: WindowInfo) {} }
