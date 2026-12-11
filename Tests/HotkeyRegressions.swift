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

        // Changing scope must win over navigation, including when both modes
        // share a key and the destination chord matches the old forward binding.
        for customKey in [false, true] {
            for sticky in [false, true] {
                for reverse in [false, true] {
                    let modes: [HotkeyManager.Mode] = [.allWindows, .globalWindows]
                    var bindings: [HotkeyBinding] = [.defaultAllWindows, .defaultGlobalAllWindows]
                    if customKey {
                        bindings = bindings.map { HotkeyBinding(keyCode: 0, modifiersRaw: $0.modifiersRaw) }
                    }
                    configure(sticky: sticky)
                    var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
                    let keys = ["allWindows", "globalAllWindows"]
                    for (key, binding) in zip(keys, bindings) {
                        arguments["switch.hotkey.\(key)"] = try! JSONEncoder().encode(binding)
                        arguments["switch.hotkey.\(key).forward"] = try! JSONEncoder().encode(
                            HotkeyBinding(keyCode: binding.keyCode, modifiersRaw: 0))
                        arguments["switch.hotkey.\(key).backward"] = try! JSONEncoder().encode(
                            HotkeyBinding(keyCode: binding.keyCode, modifiersRaw: CGEventFlags.maskShift.rawValue))
                    }
                    arguments["switch.hotkey.stickyToggle"] = try! JSONEncoder().encode(HotkeyBinding.empty)
                    defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

                    for source in modes.indices {
                        for destination in modes.indices where source != destination {
                            let manager = HotkeyManager()
                            var arms: [HotkeyManager.Mode] = []
                            var directions: [Bool] = []
                            var advances: [Bool] = []
                            var commits = 0
                            var cancels = 0
                            manager.onArm = { arms.append($0); directions.append($1) }
                            manager.onAdvance = { advances.append($0) }
                            manager.onCommit = { commits += 1 }
                            manager.onCancel = { cancels += 1 }

                            let initial = bindings[source]
                            send(manager, .keyDown, key: initial.keyCode, flags: initial.cgFlags)
                            drainCallbacks()
                            let target = bindings[destination]
                            let flags = reverse ? target.cgFlags.union(.maskShift) : target.cgFlags
                            send(manager, .keyDown, key: target.keyCode, flags: flags)
                            drainCallbacks()
                            assert(arms == [modes[source], modes[destination]] && directions == [false, reverse],
                                   "The other summon chord must change modes with the requested direction")
                            assert(advances.isEmpty && commits == 0 && cancels == 0 && manager.isArmed,
                                   "Changing modes must keep the session open without advancing the old picker")

                            send(manager, .keyDown, key: target.keyCode, flags: flags)
                            drainCallbacks()
                            assert(arms.count == 2 && advances == [reverse],
                                   "Repeating the destination shortcut must navigate the new picker")
                            if modes[source] == .globalWindows && modes[destination] == .allWindows {
                                send(manager, .flagsChanged, key: 58, flags: .maskCommand)
                                drainCallbacks()
                                assert(commits == 0 && manager.isArmed,
                                       "Releasing the old mode's extra modifier must not commit the new mode")
                            }
                            send(manager, .flagsChanged, key: 55, flags: [])
                            drainCallbacks()
                            assert(sticky ? (commits == 0 && manager.isArmed) : (commits == 1 && !manager.isArmed),
                                   "Modifier release must follow the destination mode and sticky preference")
                            manager.clearArmed()
                        }
                    }
                }
            }
        }
        defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)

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
