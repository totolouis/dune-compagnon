import AppKit
import DuneCore

/// The sprite sheet cut into frames, plus mirrored copies for walking left.
final class Sprites {
    let sheet: SpriteSheet
    private var right: [CGImage] = [], left: [CGImage] = []
    private var alpha: [[UInt8]] = []

    init(directory: URL) throws {
        sheet = try JSONDecoder().decode(SpriteSheet.self, from: Data(contentsOf: directory.appendingPathComponent("cat.json")))
        guard let src = CGImageSourceCreateWithURL(directory.appendingPathComponent("cat.png") as CFURL, nil),
              let atlas = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        let w = sheet.cellWidth, h = sheet.cellHeight
        for i in 0..<(sheet.animations.map { $0.start + $0.count }.max() ?? 0) {
            let cell = atlas.cropping(to: CGRect(x: i % sheet.columns * w, y: i / sheet.columns * h, width: w, height: h))!
            let (r, a) = Self.copy(cell, w, h, mirrored: false)
            right.append(r); alpha.append(a)
            left.append(Self.copy(cell, w, h, mirrored: true).0)
        }
    }

    private static func copy(_ img: CGImage, _ w: Int, _ h: Int, mirrored: Bool) -> (CGImage, [UInt8]) {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        if mirrored { ctx.translateBy(x: CGFloat(w), y: 0); ctx.scaleBy(x: -1, y: 1) }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (ctx.makeImage()!, (0..<w * h).map { bytes[$0 * 4 + 3] })
    }

    func image(_ frame: Int, facingRight: Bool) -> CGImage { facingRight ? right[frame] : left[frame] }

    /// Is there cat at this cell pixel (origin bottom left)? Slightly forgiving, fur is hard to aim at.
    func isOpaque(_ frame: Int, x: Int, y: Int, facingRight: Bool) -> Bool {
        let w = sheet.cellWidth, h = sheet.cellHeight
        let cx = facingRight ? x : w - 1 - x, cy = h - 1 - y
        for dy in -1...1 { for dx in -1...1 {
            let px = cx + dx, py = cy + dy
            if px >= 0, py >= 0, px < w, py < h, alpha[frame][py * w + px] > 200 { return true }
        } }
        return false
    }

    static func locate() -> URL? {
        let candidates = [
            Bundle.main.resourceURL,
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources"),
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("cat.json").path) }
    }
}
