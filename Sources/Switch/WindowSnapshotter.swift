import AppKit
import ScreenCaptureKit

@available(macOS 14.0, *)
actor WindowSnapshotter {
    static let shared = WindowSnapshotter()

    private let cache: NSCache<NSNumber, NSImage> = {
        let cache = NSCache<NSNumber, NSImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 128
        return cache
    }()
    private var cachedIDs: Set<CGWindowID> = []
    private var inFlight: Set<CGWindowID> = []
    private var shareableContent: SCShareableContent?
    private var shareableContentAt: Date = .distantPast
    private var shareableContentTask: Task<SCShareableContent?, Never>?

    /// One SCShareableContent enumeration per second, shared across every
    /// concurrent snapshot call. Per-window fetches were N full enumerations
    /// per refresh tick.
    private func currentShareableContent() async -> SCShareableContent? {
        if let c = shareableContent, Date().timeIntervalSince(shareableContentAt) < 1.0 { return c }
        if let task = shareableContentTask { return await task.value }
        let task = Task<SCShareableContent?, Never> {
            try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        shareableContentTask = task
        let c = await task.value
        shareableContentTask = nil
        if let c {
            shareableContent = c
            shareableContentAt = Date()
        }
        return c
    }

    func snapshot(for id: CGWindowID, force: Bool = false) async -> NSImage? {
        guard !Task.isCancelled else { return nil }
        if !force, let img = cache.object(forKey: NSNumber(value: id)) { return img }
        if inFlight.contains(id) { return nil }
        inFlight.insert(id)
        defer { inFlight.remove(id) }

        if let img = captureViaCG(id: id) {
            store(img, for: id)
            return img
        }

        guard !Task.isCancelled else { return nil }
        if let img = await captureViaSCK(id: id), !Task.isCancelled {
            store(img, for: id)
            return img
        }
        return nil
    }

    private func captureViaSCK(id: CGWindowID) async -> NSImage? {
        if !isShareable(id) { return nil }
        do {
            guard let content = await currentShareableContent(),
                  !Task.isCancelled,
                  let scWindow = content.windows.first(where: { $0.windowID == id }) else { return nil }
            var filter: SCContentFilter?
            var reason: NSString?
            _ = switch_try({ filter = SCContentFilter(desktopIndependentWindow: scWindow) }, &reason)
            guard let filter else { return nil }
            let cfg = SCStreamConfiguration()
            let size = ThumbnailSizing.size(for: scWindow.frame.size)
            cfg.width = Int(size.width)
            cfg.height = Int(size.height)
            cfg.showsCursor = false
            let cg = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        } catch {
            return nil
        }
    }

    private nonisolated func isShareable(_ id: CGWindowID) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let sharing = list.first?["kCGWindowSharingType"] as? Int else {
            return true
        }
        return sharing != 0
    }

    private nonisolated func captureViaCG(id: CGWindowID) -> NSImage? {
        // CGWindowListCreateImage is deprecated in 14+ but the only path for off-Space windows.
        let opts: CGWindowImageOption = [.boundsIgnoreFraming, .nominalResolution]
        guard let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, id, opts) else {
            return nil
        }
        guard cg.width > 0, cg.height > 0 else { return nil }
        let size = ThumbnailSizing.size(for: CGSize(width: cg.width, height: cg.height))
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(origin: .zero, size: size))
        guard let thumbnail = context.makeImage() else { return nil }
        return NSImage(cgImage: thumbnail, size: size)
    }

    private func store(_ image: NSImage, for id: CGWindowID) {
        let cost = Int(image.size.width) * Int(image.size.height) * 4
        cache.setObject(image, forKey: NSNumber(value: id), cost: cost)
        cachedIDs.insert(id)
    }

    func purge() {
        cache.removeAllObjects()
        cachedIDs.removeAll()
    }

    /// Drop cached entries for windows no longer in `keep`. Used by the pre-warm path
    /// so live thumbs survive between panel opens but dead window IDs don't accumulate.
    func purge(keeping keep: Set<CGWindowID>) {
        for id in cachedIDs.subtracting(keep) {
            cache.removeObject(forKey: NSNumber(value: id))
        }
        cachedIDs.formIntersection(keep)
    }
}
