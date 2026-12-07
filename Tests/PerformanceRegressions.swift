import AppKit

@MainActor
enum PerformanceRegressions {
    private static func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        assert(condition(), "Timed out waiting for asynchronous regression check")
    }

    static func run() {
        assert(ThumbnailSizing.size(for: CGSize(width: 3840, height: 2160)) == CGSize(width: 640, height: 360))
        assert(ThumbnailSizing.size(for: CGSize(width: 2160, height: 3840)) == CGSize(width: 225, height: 400))
        assert(ThumbnailSizing.size(for: CGSize(width: 200, height: 100)) == CGSize(width: 200, height: 100))
        assert(ThumbnailSizing.size(for: .zero) == CGSize(width: 1, height: 1))

        let prefs = SwitchPreferences.shared
        prefs.currentDisplayOnly = false
        prefs.includeWindowlessApps = false
        prefs.showThumbnails = false
        let model = SwitchModel()
        let fixtureOrigin = WindowDisplayFilter.currentDisplayBounds()?.origin ?? .zero
        let windows = (1000..<1100).map {
            WindowInfo(id: CGWindowID($0), pid: 0, appName: "Editor", title: "Project \($0)", bounds: CGRect(origin: fixtureOrigin, size: CGSize(width: 400, height: 300)))
        }
        model.windows = windows
        model.filterText = "proj"
        assert(model.filteredWindows.count == 100)
        model.selected = 5
        model.thumbnails[1000] = NSImage(size: NSSize(width: 10, height: 10))
        assert(model.filteredWindows.count == 100, "Unrelated UI changes must preserve search results")
        model.windows.removeFirst()
        assert(model.filteredWindows.count == 99, "Closing a window must invalidate cached results")
        model.filterText = "missing"
        assert(model.filteredWindows.isEmpty, "Changing the query must invalidate cached results")
        model.filterText = "proj"
        assert(model.filteredWindows.count == 99)
        model.windows = []
        assert(model.filteredWindows.isEmpty, "Replacing windows must invalidate cached results")
        model.cancel()

        var ready = false
        Task {
            await WindowSnapshotter.shared.configureForTesting()
            ready = true
        }
        waitUntil { ready }
        prefs.showThumbnails = true
        WindowEnumerator.fixture = .init(activeSpace: windows, crossSpace: [])
        model.arm(.allWindows)
        var quickFlipRequests: [CGWindowID]?
        Task { quickFlipRequests = await WindowSnapshotter.shared.statistics().requests }
        waitUntil { quickFlipRequests != nil }
        assert(quickFlipRequests!.isEmpty, "Quick flips must not start screenshots before the picker is presented")
        model.beginThumbnailPresentation()
        model.thumbnailAppeared(1099)
        waitUntil { model.thumbnails[1099] != nil }

        var statistics: (active: Int, maximum: Int, requests: [CGWindowID])?
        Task { statistics = await WindowSnapshotter.shared.statistics() }
        waitUntil { statistics != nil }
        assert(statistics!.maximum <= 4, "Thumbnail requests must have bounded concurrency")
        assert(statistics!.requests.count <= 13, "Opening a picker must not capture all 100 windows")
        assert(model.thumbnails.keys.allSatisfy { $0 == 1099 }, "Offscreen capture results must not accumulate in the model")

        // Scrolling to an uncached tile should schedule it immediately, without
        // waiting for the periodic refresh. Cancel while it is in flight.
        model.thumbnailAppeared(1098)
        var captureStarted = false
        Task {
            while !captureStarted {
                if await WindowSnapshotter.shared.statistics().active > 0 { captureStarted = true }
                else { try? await Task.sleep(nanoseconds: 1_000_000) }
            }
        }
        waitUntil { captureStarted }
        model.cancel()
        model.arm(.currentApp)
        model.beginThumbnailPresentation()
        model.thumbnailAppeared(1097)
        waitUntil { model.thumbnails[1097] != nil }
        assert(model.thumbnails[1098] == nil, "Cancelled sessions must not publish late thumbnails")
        model.thumbnailDisappeared(1097)
        assert(model.thumbnails[1097] == nil, "Offscreen tiles must release their model-held image")
        model.cancel()
        prefs.showThumbnails = false

        if CommandLine.arguments.contains("--benchmark") {
            model.windows = windows
            model.filterText = "proj"
            _ = model.filteredWindows
            var count = 0
            let cachedStart = Date()
            for _ in 0..<1000 { count += model.filteredWindows.count }
            let cachedMS = Date().timeIntervalSince(cachedStart) * 1000
            let rebuildStart = Date()
            for _ in 0..<1000 {
                model.filterText = "proj"
                count += model.filteredWindows.count
            }
            let rebuildMS = Date().timeIntervalSince(rebuildStart) * 1000
            assert(count == 200_000)
            print(String(format: "Filter benchmark (100 windows, 1000 reads): cached %.2f ms; rebuilding %.2f ms", cachedMS, rebuildMS))
            model.cancel()
        }
    }
}
