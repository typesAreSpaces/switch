import CoreGraphics

enum ThumbnailSizing {
    // Enough pixels for the picker at normal Retina sizes, without retaining
    // full-resolution images of every 4K/5K window.
    static let maximum = CGSize(width: 640, height: 400)

    static func size(for source: CGSize) -> CGSize {
        guard source.width.isFinite, source.height.isFinite,
              source.width > 0, source.height > 0 else { return CGSize(width: 1, height: 1) }
        let scale = min(1, min(maximum.width / source.width, maximum.height / source.height))
        return CGSize(width: max(1, floor(source.width * scale)), height: max(1, floor(source.height * scale)))
    }
}
