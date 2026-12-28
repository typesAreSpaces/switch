import AppKit

@main
struct Regressions {
    @MainActor static func main() {
        checkConfigurationPersistence()
        runFunctionalChecks()
        HotkeyRegressions.run()
        PerformanceRegressions.run()
        print("Switch regression checks passed")
    }

    private static func checkConfigurationPersistence() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = directory.appendingPathComponent("switch/preferences.plist")
        let suites = [UUID().uuidString, UUID().uuidString]
        let original = UserDefaults(suiteName: suites[0])!
        let rebuilt = UserDefaults(suiteName: suites[1])!
        defer {
            try? FileManager.default.removeItem(at: directory)
            original.removePersistentDomain(forName: suites[0])
            rebuilt.removePersistentDomain(forName: suites[1])
        }

        let shortcut = try! JSONEncoder().encode(HotkeyBinding.defaultCurrentApp)
        let bindingKey = "switch.hotkey.allWindows"
        original.set(shortcut, forKey: bindingKey)
        original.set(true, forKey: "unrelated")
        let first = ConfigurationFile(url: file, defaults: original)
        first.load()
        let migrated = NSDictionary(contentsOf: file)!
        assert(migrated[bindingKey] as? Data == shortcut && migrated["unrelated"] == nil)
        first.set(["com.apple.Terminal"], forKey: "switch.appOrder")

        let second = ConfigurationFile(url: file, defaults: rebuilt)
        second.load()
        assert(rebuilt.data(forKey: bindingKey) == shortcut)
        assert(rebuilt.stringArray(forKey: "switch.appOrder") == ["com.apple.Terminal"])
        second.remove([bindingKey])
        first.load()
        assert(original.data(forKey: bindingKey) == nil && original.bool(forKey: "unrelated"))
    }

    // Release this model before the other suites pump the run loop. Its idle
    // timer must not prewarm the performance suite's shared screenshot fixture.
    @MainActor private static func runFunctionalChecks() {
        let prefs = SwitchPreferences.shared
        let fixtureOrigin = WindowDisplayFilter.currentDisplayBounds()?.origin ?? .zero
        let windows = (1...12).map {
            WindowInfo(id: CGWindowID($0), pid: 0, appName: "App", title: "Window \($0)", bounds: CGRect(origin: fixtureOrigin, size: CGSize(width: 400, height: 300)))
        }
        WindowEnumerator.fixture = .init(activeSpace: windows, crossSpace: [])
        let model = SwitchModel()

        model.arm(.allWindows)
        assert(model.selected == 1, "Forward summon must skip the current window")
        model.cancel()
        model.arm(.allWindows, reverse: true)
        assert(model.selected == 11, "Reverse summon must select the last window")
        model.cancel()
        model.arm(.currentApp, reverse: true)
        assert(model.selected == 11, "Current-app reverse summon must also go backward")
        model.cancel()
        model.arm(.globalWindows, reverse: true)
        assert(model.selected == 11, "Global reverse summon must also go backward")

        // Exercise the global picker even when the test process has no display.
        WindowEnumerator.fixture = .init(activeSpace: Array(windows.prefix(2)), crossSpace: Array(windows.dropFirst(2)))
        for reverse in [false, true] {
            model.arm(.globalWindows, reverse: reverse)
            assert(Set(model.windows.map(\.id)) == Set(windows.prefix(2).map(\.id)),
                   "Global cycling must exclude every offscreen candidate")
            model.cancel()
        }
        WindowEnumerator.fixture = .init(activeSpace: windows, crossSpace: [])
        model.arm(.allWindows)

        for columns in 3...6 {
            prefs.gridColumns = columns
            model.selected = 0
            model.navigate(direction: .down)
            assert(model.selected == columns, "Down must follow the visible column count")
            model.navigate(direction: .up)
            assert(model.selected == 0, "Up must return to the same column")
        }
        prefs.verticalList = true
        model.navigate(direction: .down)
        assert(model.selected == 1, "List navigation must move one row")

        WindowCloser.succeeds = false
        model.closeSelected()
        assert(model.windows.count == 12, "Failed close must keep the tile")
        WindowCloser.succeeds = true
        model.closeSelected()
        assert(model.windows.count == 11, "Successful close must remove the tile")
        model.cancel()

        // A scoped picker must not erase timestamps belonging to other apps.
        WindowMRU.touch(windows[1].id)
        WindowEnumerator.fixture = .init(activeSpace: [windows[0]], crossSpace: [])
        model.arm(.currentApp)
        assert(WindowMRU.sorted([windows[0], windows[1]], frontmost: nil).first?.id == windows[1].id,
               "Current-app switching must preserve other windows' MRU history")
        model.cancel()

        prefs.includeWindowlessApps = true
        prefs.blacklist = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        WindowEnumerator.fixture = .init(activeSpace: [], crossSpace: [])
        model.arm(.globalWindows)
        assert(model.windows.allSatisfy { $0.bundleID.map { !prefs.blacklist.contains($0) } ?? true },
               "Windowless extras must respect exclusions")
        model.cancel()

        let all = HotkeyBinding.defaultAllWindows
        let global = HotkeyBinding.defaultGlobalAllWindows
        assert(!all.matchesTrigger(keyCode: global.keyCode, flags: global.cgFlags, activeSidedModifiers: []),
               "The global default must not be intercepted by ordinary switching")
        assert(global.matchesTrigger(keyCode: global.keyCode, flags: global.cgFlags, activeSidedModifiers: []))
        assert(HotkeyValidator.reject(keyCode: global.keyCode, flags: global.cgFlags) == nil)

        func positioned(_ id: CGWindowID, _ bounds: CGRect) -> WindowInfo {
            WindowInfo(id: id, pid: 0, appName: "App", title: "Window", bounds: bounds)
        }
        let primary = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let left = CGRect(x: -1280, y: 0, width: 1280, height: 1024)
        let above = CGRect(x: 0, y: -900, width: 1440, height: 900)
        let arranged = [
            positioned(101, CGRect(x: 100, y: 100, width: 500, height: 400)),
            positioned(102, CGRect(x: -1000, y: 100, width: 500, height: 400)),
            positioned(103, CGRect(x: 100, y: -800, width: 500, height: 400)),
            positioned(104, CGRect(x: -100, y: 100, width: 500, height: 400))
        ]
        assert(WindowDisplayFilter.filter(arranged, to: primary).map(\.id) == [101, 104])
        assert(WindowDisplayFilter.filter(arranged, to: left).map(\.id) == [102, 104])
        assert(WindowDisplayFilter.filter(arranged, to: above).map(\.id) == [103])
        assert(WindowDisplayFilter.filter(arranged, to: nil) == arranged,
               "Disabled filtering or a missing display must preserve the list")
        let touchingEdge = positioned(105, CGRect(x: 1920, y: 0, width: 500, height: 400))
        assert(WindowDisplayFilter.filter([touchingEdge], to: primary).isEmpty,
               "Touching a display edge is not a visible overlap")

        if let display = WindowDisplayFilter.currentDisplayBounds() {
            prefs.currentDisplayOnly = true
            prefs.blacklist = []
            let elsewhere = positioned(201, CGRect(x: display.maxX + 100, y: display.minY, width: 400, height: 300))
            let here = positioned(202, CGRect(x: display.minX + 10, y: display.minY + 10, width: 400, height: 300))
            var crossSpace = positioned(203, here.bounds)
            crossSpace.isCrossSpace = true
            var hiddenElsewhere = positioned(204, here.bounds)
            hiddenElsewhere.isHidden = true
            // Annotation used to clear isCrossSpace for hidden/minimized windows.
            // They still must not leak into the strict current-desktop picker.
            for listLayout in [false, true] {
                prefs.verticalList = listLayout
                for displayPreference in [false, true] {
                    prefs.currentDisplayOnly = displayPreference
                    WindowEnumerator.fixture = .init(activeSpace: [elsewhere, here], crossSpace: [crossSpace, hiddenElsewhere])
                    model.arm(.allWindows)
                    assert(model.windows.map(\.id) == [202], "All Windows must show only the current display and desktop")
                    assert(model.selected == 0, "Do not skip the first tile when the front window is on another display")
                    assert(model.windows.allSatisfy { !$0.isWindowless }, "Windowless apps have no display assignment")
                    model.cancel()
                    prefs.includeWindowlessApps = false
                    model.arm(.globalWindows)
                    assert(Set(model.windows.map(\.id)) == [201, 202], "Global must include onscreen windows on both displays regardless of display preference")
                    model.cancel()
                }
            }
        }

    }
}
