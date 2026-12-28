import AppKit
import SwiftUI

@MainActor
final class SwitchModel: ObservableObject {
    @Published var windows: [WindowInfo] = [] {
        didSet { cachedFilter = nil }
    }
    @Published var selected: Int = 0
    @Published var mode: HotkeyManager.Mode = .allWindows
    @Published var visible: Bool = false
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var filterText: String = "" {
        didSet { cachedFilter = nil }
    }
    @Published var panelSize = CGSize(width: 880, height: 560)

    /// Set by AppDelegate so the view can request a commit + window dismiss from a mouse click.
    var commitAndDismiss: (() -> Void)?
    /// Set by AppDelegate so the model can request a dismiss when no windows remain after a close.
    var cancelAndDismiss: (() -> Void)?

    private var refreshTimer: Timer?
    private var prewarmTimer: Timer?
    private var hasArmedOnce = false
    private var cachedFilter: [WindowInfo]?
    private var thumbnailTask: Task<Void, Never>?
    private var thumbnailGeneration = 0
    private var isPrewarming = false
    private var displayedThumbnailIDs: Set<CGWindowID> = []
    private var pendingThumbnailIDs: Set<CGWindowID> = []
    private var panelPresented = false

    func beginThumbnailPresentation() {
        guard visible else { return }
        panelPresented = true
        requestThumbnails(for: thumbnailTargets, force: false)
    }

    private var thumbnailTargets: [WindowInfo] {
        let list = filteredWindows.filter { !$0.isWindowless }
        if !displayedThumbnailIDs.isEmpty {
            return list.filter { displayedThumbnailIDs.contains($0.id) }
        }
        var initial = Array(list.prefix(12))
        let filtered = filteredWindows
        if filtered.indices.contains(selected), !filtered[selected].isWindowless,
           !initial.contains(where: { $0.id == filtered[selected].id }) {
            if initial.count == 12 { initial.removeLast() }
            initial.insert(filtered[selected], at: 0)
        }
        return initial
    }

    func thumbnailAppeared(_ id: CGWindowID) {
        displayedThumbnailIDs.insert(id)
        guard visible, thumbnails[id] == nil,
              let window = windows.first(where: { $0.id == id }), !window.isWindowless else { return }
        if thumbnailTask != nil {
            pendingThumbnailIDs.insert(id)
        } else {
            requestThumbnails(for: [window], force: false)
        }
    }

    func thumbnailDisappeared(_ id: CGWindowID) {
        displayedThumbnailIDs.remove(id)
        pendingThumbnailIDs.remove(id)
        if thumbnails[id] != nil { thumbnails[id] = nil }
    }

    var filteredWindows: [WindowInfo] {
        let q = filterText.lowercased()
        if q.isEmpty { return windows }
        if let cachedFilter { return cachedFilter }
        let pattern = Array(q)
        let scored: [(WindowInfo, Int)] = windows.compactMap { w in
            let a = Self.fuzzyScore(pattern: pattern, target: w.appName.lowercased())
            let t = Self.fuzzyScore(pattern: pattern, target: w.title.lowercased())
            guard let s = [a, t].compactMap({ $0 }).max() else { return nil }
            return (w, s)
        }
        let result = scored.sorted { $0.1 > $1.1 }.map { $0.0 }
        cachedFilter = result
        return result
    }

    private static func fuzzyScore(pattern pat: [Character], target: String) -> Int? {
        let tgt = Array(target)
        var score = 0
        var patIdx = 0
        var lastMatch = -1
        for (i, c) in tgt.enumerated() {
            guard patIdx < pat.count else { break }
            if c == pat[patIdx] {
                score += 1
                if lastMatch == i - 1 { score += 5 }
                if i == 0 || !tgt[i - 1].isLetter { score += 3 }
                lastMatch = i
                patIdx += 1
            }
        }
        return patIdx == pat.count ? score : nil
    }

    func arm(_ mode: HotkeyManager.Mode, reverse: Bool = false) {
        cancelThumbnailFetch()
        self.mode = mode
        filterText = ""
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if mode == .spaces {
            let final = WindowEnumerator.spaceRepresentatives(frontmostPID: frontmostPID)
            windows = final
            if let current = final.firstIndex(where: { !$0.isCrossSpace }), final.count > 1 {
                selected = (current + (reverse ? final.count - 1 : 1)) % final.count
            } else {
                selected = 0
            }
            visible = true
            requestThumbnails(for: thumbnailTargets, force: false)
            startRefreshTimer()
            if !hasArmedOnce {
                hasArmedOnce = true
                startPrewarmTimer()
            }
            return
        }
        // FocusTracker keeps WindowMRU current across all focus events (Switch-driven
        // and external clicks). MRU-sort active-Space too so that when an Arc window
        // is raised, all OTHER Arc windows don't cluster ahead of the previously-focused
        // window from a different app. CGWindowList z-order groups windows by app
        // when any one is raised, which is the wrong signal for a window switcher.
        let includeWindowless = mode == .globalWindows && SwitchPreferences.shared.includeWindowlessApps
        let allDisplays = WindowEnumerator.enumerate(scope: mode, frontmostPID: frontmostPID, forceGlobal: includeWindowless)
        let restrictDisplay = mode == .allWindows
            || (mode == .currentApp && SwitchPreferences.shared.currentDisplayOnly)
        let displayBounds = restrictDisplay ? WindowDisplayFilter.currentDisplayBounds() : nil
        let enumeration = WindowEnumerator.Enumeration(
            activeSpace: WindowDisplayFilter.filter(allDisplays.activeSpace, to: displayBounds),
            crossSpace: mode == .allWindows ? [] : WindowDisplayFilter.filter(allDisplays.crossSpace, to: displayBounds)
        )
        let activeFront = enumeration.activeSpace.first
        let ws: [WindowInfo]
        if SwitchPreferences.shared.staticOrder {
            let order = SwitchPreferences.shared.appOrder
            let rank: (String) -> Int = { order.firstIndex(of: $0) ?? Int.max }
            let stable: (WindowInfo, WindowInfo) -> Bool = {
                let ra = rank($0.appName), rb = rank($1.appName)
                if ra != rb { return ra < rb }
                if $0.appName.lowercased() != $1.appName.lowercased() {
                    return $0.appName.lowercased() < $1.appName.lowercased()
                }
                return $0.id < $1.id
            }
            ws = enumeration.activeSpace.sorted(by: stable) + enumeration.crossSpace.sorted(by: stable)
        } else if SwitchPreferences.shared.mruMixSpaces {
            let merged = enumeration.activeSpace + enumeration.crossSpace
            ws = WindowMRU.sorted(merged, frontmost: activeFront)
        } else {
            let activeSorted = WindowMRU.sorted(enumeration.activeSpace, frontmost: activeFront)
            let crossSorted = WindowMRU.sorted(enumeration.crossSpace, frontmost: nil)
            ws = activeSorted + crossSorted
        }
        var final = ws
        // Windowless apps have no desktop/display assignment, so they belong
        // only in the global picker when explicitly enabled.
        if includeWindowless {
            let switchablePIDs = allDisplays.windowOwningPIDs
            let ownBundle = Bundle.main.bundleIdentifier
            let blacklist = SwitchPreferences.shared.blacklist
            let extras = NSWorkspace.shared.runningApplications
                .filter {
                    $0.activationPolicy == .regular
                        && !switchablePIDs.contains($0.processIdentifier)
                        && $0.bundleIdentifier != ownBundle
                        && !($0.bundleIdentifier.map { blacklist.contains($0) } ?? false)
                }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                .map { app in
                    WindowInfo(
                        id: CGWindowID(0xF0000000) | CGWindowID(UInt32(bitPattern: Int32(app.processIdentifier))),
                        pid: app.processIdentifier,
                        appName: app.localizedName ?? "",
                        title: "",
                        bounds: .zero,
                        isWindowless: true,
                        bundleID: app.bundleIdentifier
                    )
                }
            final += extras
        }
        let pinned = SwitchPreferences.shared.pinnedBundleIDs
        if !pinned.isEmpty {
            final.sort { (a, b) in
                let aP = a.bundleID.map { pinned.contains($0) } ?? false
                let bP = b.bundleID.map { pinned.contains($0) } ?? false
                return aP && !bP
            }
        }
        windows = final
        let currentWindowWasFiltered = displayBounds != nil && allDisplays.activeSpace.first.map { current in
            !final.contains { $0.id == current.id }
        } == true
        if SwitchPreferences.shared.stickyMode || final.count < 2 {
            selected = 0
        } else {
            selected = reverse ? final.count - 1 : (currentWindowWasFiltered ? 0 : 1)
        }
        visible = true
        let thumbTargets = final.filter { !$0.isWindowless }
        let capturePIDs = Set(thumbTargets.map { $0.pid })
        Task.detached(priority: .utility) {
            AXWindowCache.capture(pids: capturePIDs)
        }
        requestThumbnails(for: thumbnailTargets, force: false)
        startRefreshTimer()
        if !hasArmedOnce {
            hasArmedOnce = true
            startPrewarmTimer()
        }
    }

    func closeSelected() {
        let list = filteredWindows
        guard list.indices.contains(selected) else { return }
        close(list[selected])
    }

    func close(_ target: WindowInfo) {
        guard mode != .spaces else { return }
        guard WindowCloser.close(target) else { return }
        windows.removeAll { $0.id == target.id }
        thumbnails[target.id] = nil
        let remaining = filteredWindows
        if remaining.isEmpty {
            cancelAndDismiss?()
            return
        }
        if selected >= remaining.count {
            selected = remaining.count - 1
        }
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard SwitchPreferences.shared.showThumbnails else { return }
                let ws = self.thumbnailTargets
                guard !ws.isEmpty, self.visible else { return }
                self.requestThumbnails(for: ws, force: self.mode != .spaces)
            }
        }
        refreshTimer?.tolerance = 0.3
    }

    private func stopRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func startPrewarmTimer() {
        prewarmTimer?.invalidate()
        prewarmTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.visible { return } // arm-driven refresh handles the visible case
                await self.prewarmCache()
            }
        }
        prewarmTimer?.tolerance = 1.0
    }

    private func prewarmCache() async {
        guard !isPrewarming else { return }
        isPrewarming = true
        defer { isPrewarming = false }
        // Keep AX elements for every visible window on hand: once a window goes
        // fullscreen on its own Space, Chromium apps stop enumerating it via AX
        // and this cached element is the only way to focus it.
        let (ws, liveIDs) = await Task.detached(priority: .utility) {
            let ws = WindowEnumerator.onScreenWindows()
            let liveIDs = WindowEnumerator.liveWindowIDs()
            if let liveIDs {
                WindowMRU.purge(keeping: liveIDs)
                AXWindowCache.purge(keeping: liveIDs)
            }
            AXWindowCache.capture(pids: Set(ws.map { $0.pid }))
            return (ws, liveIDs)
        }.value
        guard !visible else { return }
        guard SwitchPreferences.shared.showThumbnails, #available(macOS 14.0, *) else { return }
        if let liveIDs { await WindowSnapshotter.shared.purge(keeping: liveIDs) }
        // Warm a small recent working set, with one capture at a time while idle.
        for window in WindowMRU.sorted(ws, frontmost: ws.first).prefix(12) {
            guard !visible else { break }
            _ = await WindowSnapshotter.shared.snapshot(for: window.id, force: false)
        }
    }

    func advance(reverse: Bool) {
        let list = filteredWindows
        guard !list.isEmpty else { return }
        let n = list.count
        selected = reverse ? (selected - 1 + n) % n : (selected + 1) % n
    }

    func navigate(direction: HotkeyManager.Direction) {
        let list = filteredWindows
        guard !list.isEmpty else { return }
        let n = list.count
        let cols = SwitchPreferences.shared.verticalList ? 1 : max(1, SwitchPreferences.shared.gridColumns)
        let delta: Int
        switch direction {
        case .left:  delta = -1
        case .right: delta = 1
        case .up:    delta = -cols
        case .down:  delta = cols
        }
        selected = ((selected + delta) % n + n) % n
    }

    func pickIndex(_ index: Int) {
        let list = filteredWindows
        guard list.indices.contains(index) else { return }
        selected = index
        commitAndDismiss?()
    }

    func selectIndex(_ index: Int) {
        let list = filteredWindows
        guard list.indices.contains(index) else { return }
        selected = index
    }

    func closeSelectedApp() {
        guard mode != .spaces else { return }
        let list = filteredWindows
        guard list.indices.contains(selected) else { return }
        AppCloser.close(list[selected])
        cancelAndDismiss?()
    }

    func hideSelected() {
        guard mode != .spaces else { return }
        let list = filteredWindows
        guard list.indices.contains(selected) else { return }
        let target = list[selected]
        if let app = NSRunningApplication(processIdentifier: target.pid) {
            app.hide()
        }
        cancelAndDismiss?()
    }

    func appendFilter(_ char: Character) {
        filterText.append(char)
        selected = 0
    }

    func backspaceFilter() {
        guard !filterText.isEmpty else { return }
        filterText.removeLast()
        selected = 0
    }

    func commit() {
        let list = filteredWindows
        if list.indices.contains(selected) {
            WindowFocuser.focus(list[selected])
        }
        teardown()
    }

    func cancel() {
        teardown()
    }

    private func teardown() {
        cancelThumbnailFetch()
        visible = false
        windows = []
        thumbnails = [:]
        filterText = ""
        stopRefreshTimer()
    }

    private func cancelThumbnailFetch() {
        thumbnailGeneration &+= 1
        thumbnailTask?.cancel()
        thumbnailTask = nil
        displayedThumbnailIDs.removeAll()
        pendingThumbnailIDs.removeAll()
        panelPresented = false
    }

    private func requestThumbnails(for windows: [WindowInfo], force: Bool) {
        guard thumbnailTask == nil, !windows.isEmpty, visible, panelPresented,
              SwitchPreferences.shared.showThumbnails else { return }
        let generation = thumbnailGeneration
        thumbnailTask = Task { [weak self] in
            guard let self else { return }
            await self.fetchThumbnails(for: windows.filter { !$0.isWindowless }, force: force, generation: generation)
            if self.thumbnailGeneration == generation {
                self.thumbnailTask = nil
                let pending = self.windows.filter {
                    self.pendingThumbnailIDs.contains($0.id) && self.displayedThumbnailIDs.contains($0.id)
                }
                self.pendingThumbnailIDs.removeAll()
                self.requestThumbnails(for: pending, force: false)
            }
        }
    }

    private func fetchThumbnails(for windows: [WindowInfo], force: Bool, generation: Int) async {
        guard SwitchPreferences.shared.showThumbnails else {
            thumbnails = [:]
            return
        }
        if #available(macOS 14.0, *) {
            await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                var pending = windows.makeIterator()
                func enqueue(_ w: WindowInfo) {
                    group.addTask {
                        guard !Task.isCancelled else { return (w.id, nil) }
                        let img = await WindowSnapshotter.shared.snapshot(for: w.id, force: force)
                        return (w.id, img)
                    }
                }
                // Bound capture requests instead of launching one task per window.
                for _ in 0..<4 {
                    if let w = pending.next() { enqueue(w) }
                }
                for await (id, img) in group {
                    guard !Task.isCancelled, visible, thumbnailGeneration == generation,
                          SwitchPreferences.shared.showThumbnails else {
                        group.cancelAll()
                        break
                    }
                    if let img, thumbnails[id] !== img,
                       (displayedThumbnailIDs.isEmpty || displayedThumbnailIDs.contains(id)),
                       self.windows.contains(where: { $0.id == id }) { thumbnails[id] = img }
                    if let w = pending.next() { enqueue(w) }
                }
            }
        }
    }
}
