import CoreGraphics
import Foundation
import ImageIO
import simd

typealias V3 = SIMD3<Float>

/// Coat colours (sRGB 0...1), measured from the reference photos.
struct Palette: Codable {
    var colors: [String: [Float]]
    subscript(_ n: String) -> V3 {
        guard let c = colors[n] else { fatalError("palette is missing '\(n)'") }
        return V3(c[0], c[1], c[2])
    }
}

/// Where to look for each colour. Rects are in 1500x2000 photo space;
/// `lo...hi` is the luminance percentile band averaged (stripes = dark band, eyes = bright band).
/// `gain` undoes the indoor under-exposure of that spot, since the renderer adds its own light.
private struct Sample {
    let name: String, photo: Int, rect: CGRect, lo: Float, hi: Float, gain: Float
    init(_ n: String, _ p: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ lo: Float, _ hi: Float, gain g: Float) {
        name = n; photo = p; gain = g; rect = CGRect(x: x, y: y, width: w, height: h); self.lo = lo; self.hi = hi
    }
}

private let samples: [Sample] = [
    Sample("cream", 5, 560, 1000, 160, 160, 0.5, 0.95, gain: 1.5),
    Sample("beige", 5, 960, 700, 160, 160, 0.4, 0.9, gain: 0.92),
    Sample("saddle", 6, 680, 1050, 200, 100, 0.1, 0.6, gain: 2.1),
    Sample("stripe", 5, 600, 520, 100, 80, 0.02, 0.2, gain: 3.2),
    Sample("mask", 5, 440, 690, 70, 60, 0.2, 0.7, gain: 1.45),
    Sample("face", 5, 440, 560, 80, 60, 0.4, 0.9, gain: 1.0),
    Sample("tan", 5, 610, 715, 40, 30, 0.3, 0.9, gain: 1.7),
    Sample("nose", 5, 612, 785, 30, 20, 0.3, 0.9, gain: 2.0),
    Sample("iris", 1, 410, 750, 34, 28, 0.35, 0.75, gain: 1.0),
    Sample("tail", 5, 1250, 350, 130, 60, 0.3, 0.8, gain: 3.7),
    Sample("ear", 5, 410, 450, 50, 50, 0.3, 0.8, gain: 1.05),
    Sample("paw", 5, 400, 1660, 70, 40, 0.3, 0.8, gain: 1.4),
    Sample("leg", 5, 480, 1480, 50, 60, 0.4, 0.9, gain: 1.75),
]

func extractPalette(photoDir: URL) throws -> Palette {
    var out: [String: [Float]] = [:]
    for s in samples {
        let url = photoDir.appendingPathComponent("\(s.photo).jpg")
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw NSError(domain: "SpriteForge", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "cannot read \(url.path)"])
        }
        let k = CGFloat(img.width) / 1500
        let r = CGRect(x: s.rect.minX * k, y: s.rect.minY * k, width: s.rect.width * k, height: s.rect.height * k)
        let crop = img.cropping(to: r.integral)!
        let w = crop.width, h = crop.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        var px = (0..<w * h).map { V3(Float(buf[$0 * 4]), Float(buf[$0 * 4 + 1]), Float(buf[$0 * 4 + 2])) / 255 }
        px.sort { ($0 * V3(0.3, 0.59, 0.11)).sum() < ($1 * V3(0.3, 0.59, 0.11)).sum() }
        let band = px[Int(Float(px.count) * s.lo)..<Int(Float(px.count) * s.hi)]
        var m = simd_min(band.reduce(V3.zero, +) / Float(band.count) * s.gain, V3(repeating: 1))
        // The room light is warm: pull the browns back to the coat's real taupe.
        let warm: Set = ["saddle", "tail", "leg", "cream", "beige", "stripe"]
        if warm.contains(s.name) {
            let g = (m * V3(0.3, 0.59, 0.11)).sum()
            m = m * 0.45 + V3(1.05, 1.0, 0.93) * g * 0.55
        }
        out[s.name] = [m.x, m.y, m.z].map { ($0 * 1000).rounded() / 1000 }
    }
    return Palette(colors: out)
}
