import AppKit

enum WindowDisplayFilter {
    @MainActor static func currentDisplayBounds() -> CGRect? {
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } ?? NSScreen.main
        guard let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        // CG display bounds use the same coordinates as CGWindowList, including
        // displays above/left of the primary display and Retina scaling.
        return CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
    }

    static func filter(_ windows: [WindowInfo], to displayBounds: CGRect?) -> [WindowInfo] {
        guard let displayBounds else { return windows }
        return windows.filter {
            let overlap = $0.bounds.intersection(displayBounds)
            return !overlap.isNull && overlap.width > 0 && overlap.height > 0
        }
    }
}
