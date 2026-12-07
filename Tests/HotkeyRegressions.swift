import AppKit

@MainActor
enum HotkeyRegressions {
    static func run() {
        let defaults = UserDefaults.standard
        let originalArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain) }

        func configure(sticky: Bool, filtering: Bool = true) {
            var arguments = originalArguments
            arguments[SwitchPreferences.stickyModeKey] = sticky
            arguments[SwitchPreferences.typeToFilterKey] = filtering
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }

        func send(_ manager: HotkeyManager, _ type: CGEventType, key: CGKeyCode, flags: CGEventFlags, text: String? = nil) {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type == .keyDown)!
            event.flags = flags
            if let text {
                let utf16 = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            }
            _ = manager.handle(type: type, event: event)
        }

        func drainCallbacks() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }

        // Decoding is cached, but settings changes must be visible immediately.
        var bindingArguments = originalArguments
        bindingArguments["switch.hotkey.allWindows"] = try! JSONEncoder().encode(HotkeyBinding.defaultCurrentApp)
        defaults.setVolatileDomain(bindingArguments, forName: UserDefaults.argumentDomain)
        assert(HotkeyConfig.shared.allWindows == .defaultCurrentApp)
        assert(HotkeyConfig.shared.allWindows == .defaultCurrentApp)
        bindingArguments["switch.hotkey.allWindows"] = try! JSONEncoder().encode(HotkeyBinding.defaultGlobalAllWindows)
        defaults.setVolatileDomain(bindingArguments, forName: UserDefaults.argumentDomain)
        assert(HotkeyConfig.shared.allWindows == .defaultGlobalAllWindows)
        defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)

        for binding in [HotkeyBinding.defaultAllWindows, .defaultCurrentApp, .defaultGlobalAllWindows] {
            configure(sticky: false)
            let manager = HotkeyManager()
            var commits = 0
            var cancels = 0
            var filter = ""
            manager.onCommit = { commits += 1 }
            manager.onCancel = { cancels += 1 }
            manager.onFilterAppend = { filter.append($0) }
            manager.onFilterBackspace = { if !filter.isEmpty { filter.removeLast() } }

            func arm() {
                send(manager, .keyDown, key: binding.keyCode, flags: binding.cgFlags)
                drainCallbacks()
                assert(manager.isArmed)
            }

            func releaseModifiers() {
                send(manager, .flagsChanged, key: 55, flags: [])
                drainCallbacks()
            }

            arm()
            // Do not drain between typing and release: the latch must be set
            // before the queued onFilterAppend callback gets a chance to run.
            send(manager, .keyDown, key: 0, flags: binding.cgFlags, text: "a")
            releaseModifiers()
            assert(manager.isArmed && commits == 0 && filter == "a",
                   "Typing must keep every picker mode open after modifier release")
            assert(!defaults.bool(forKey: SwitchPreferences.stickyModeKey),
                   "Typing must not change the persistent sticky preference")

            send(manager, .keyDown, key: 51, flags: [])
            releaseModifiers()
            assert(filter.isEmpty && manager.isArmed && commits == 0,
                   "Erasing the filter must not end the sticky session")
            send(manager, .keyDown, key: 36, flags: [])
            drainCallbacks()
            assert(commits == 1 && !manager.isArmed, "Return must commit")

            arm()
            releaseModifiers()
            assert(commits == 2 && !manager.isArmed, "Typing stickiness must reset after commit")

            arm()
            send(manager, .keyDown, key: 0, flags: binding.cgFlags, text: "a")
            releaseModifiers()
            send(manager, .keyDown, key: 53, flags: [])
            drainCallbacks()
            assert(cancels == 1 && !manager.isArmed, "Escape must cancel")
            arm()
            releaseModifiers()
            assert(commits == 3 && !manager.isArmed, "Typing stickiness must reset after cancel")

            configure(sticky: true)
            arm()
            send(manager, .keyDown, key: 0, flags: binding.cgFlags, text: "a")
            releaseModifiers()
            assert(manager.isArmed && commits == 3,
                   "Typing must override the quick-tap commit in configured sticky mode too")
            manager.clearArmed()

            configure(sticky: false, filtering: false)
            let previousFilter = filter
            arm()
            send(manager, .keyDown, key: 0, flags: binding.cgFlags, text: "a")
            releaseModifiers()
            assert(commits == 4 && !manager.isArmed && filter == previousFilter,
                   "Disabled filtering must preserve modifier-release switching")
        }

        for binding in [HotkeyBinding.defaultAllWindows, .defaultGlobalAllWindows] {
            configure(sticky: false)
            let manager = HotkeyManager()
            var advances: [Bool] = []
            manager.onAdvance = { advances.append($0) }
            send(manager, .keyDown, key: binding.keyCode, flags: binding.cgFlags)
            drainCallbacks()
            assert(manager.isArmed)

            let shifted = binding.cgFlags.union(.maskShift)
            send(manager, .flagsChanged, key: 60, flags: shifted)
            drainCallbacks()
            assert(advances == [true], "Pressing Right Shift alone must cycle backward")
            send(manager, .flagsChanged, key: 60, flags: binding.cgFlags)
            drainCallbacks()
            assert(advances == [true], "Releasing Right Shift must not advance")
            send(manager, .flagsChanged, key: 60, flags: shifted)
            drainCallbacks()
            assert(advances == [true, true], "Each Right Shift press must cycle once")
            send(manager, .keyDown, key: binding.keyCode, flags: shifted)
            drainCallbacks()
            assert(advances == [true, true, true], "Shift+Tab must continue cycling backward")
            send(manager, .flagsChanged, key: 60, flags: binding.cgFlags)
            send(manager, .flagsChanged, key: 56, flags: shifted)
            drainCallbacks()
            assert(advances.count == 3, "Left Shift alone must not trigger the Right Shift shortcut")
            send(manager, .flagsChanged, key: 60, flags: shifted)
            drainCallbacks()
            assert(advances.count == 4 && advances.allSatisfy { $0 },
                   "Right Shift must work even while Left Shift is held")
            send(manager, .flagsChanged, key: 60, flags: shifted)
            send(manager, .flagsChanged, key: 56, flags: binding.cgFlags)

            send(manager, .keyDown, key: 0, flags: binding.cgFlags, text: "a")
            send(manager, .flagsChanged, key: 55, flags: [])
            drainCallbacks()
            assert(manager.isArmed, "Typing must keep the picker armed")
            send(manager, .flagsChanged, key: 60, flags: .maskShift)
            drainCallbacks()
            assert(advances.count == 5 && advances.allSatisfy { $0 },
                   "Right Shift must also work after typing makes the picker sticky")
            manager.clearArmed()
        }
    }
}
