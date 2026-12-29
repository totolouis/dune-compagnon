import CoreGraphics
import Foundation
import ImageIO
import simd
import UniformTypeIdentifiers

// SpriteForge palette            Photos/*.jpg -> Resources/palette.json
// SpriteForge sprites [name...]  palette.json -> Resources/cat.png + cat.json (names: preview only)

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let res = root.appendingPathComponent("Resources")
let paletteURL = res.appendingPathComponent("palette.json")
let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

func write(_ b: Bitmap, scale: Int = 1, background: SIMD4<Float>? = nil, to url: URL) throws {
    let w = b.w * scale, h = b.h * scale
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h { for x in 0..<w {
        var c = b.px[(y / scale) * b.w + x / scale]
        if let g = background { c = SIMD4(mix(V3(g.x, g.y, g.z), V3(c.x, c.y, c.z), c.w), 1) }
        let i = (y * w + x) * 4
        for k in 0..<3 { bytes[i + k] = UInt8(sat(c[k] * c.w) * 255 + 0.5) }
        bytes[i + 3] = UInt8(sat(c.w) * 255 + 0.5)
    } }
    let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dst) else { throw CocoaError(.fileWriteUnknown) }
}

struct SheetAnim: Codable { var name: String, start: Int, count: Int, fps: Double, loop: Bool, stride: Double }
struct Sheet: Codable { var cellWidth, cellHeight, columns, originX, groundY: Int; var animations: [SheetAnim] }

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "palette":
    let p = try extractPalette(photoDir: root.appendingPathComponent("Photos"))
    try encoder.encode(p).write(to: paletteURL)
    for (k, v) in p.colors.sorted(by: { $0.key < $1.key }) { print(k, v.map { Int($0 * 255) }) }
case "sprites":
    let pal = try JSONDecoder().decode(Palette.self, from: Data(contentsOf: paletteURL))
    let renderer = Renderer(pal)
    let only = Set(args.dropFirst())
    let anims = allAnimations().filter { only.isEmpty || only.contains($0.name) }
    let cols = only.isEmpty ? 8 : 4, total = anims.reduce(0) { $0 + $1.frames.count }
    var atlas = Bitmap(cols * cellW, (total + cols - 1) / cols * cellH)
    var n = 0, meta: [SheetAnim] = []
    for a in anims {
        meta.append(SheetAnim(name: a.name, start: n, count: a.frames.count, fps: a.fps, loop: a.loop, stride: a.stride))
        let frames = a.frames.map(renderer.render)
        // Paws nearer to the viewer land lower on screen: put the lowest one exactly on the ground line.
        let airborne: Set = ["rise", "apex", "fall", "held"]
        let bottom = frames.map { b in (0..<cellH).last { y in (0..<cellW).contains { b[$0, y].w == 1 } } ?? 0 }.max()!
        let dy = airborne.contains(a.name) ? 0 : (cellH - groundY - 1) - bottom
        for b in frames {
            for y in 0..<cellH { for x in 0..<cellW { atlas[n % cols * cellW + x, n / cols * cellH + y] = b[x, y - dy] } }
            n += 1
        }
    }
    if only.isEmpty {
        try write(atlas, to: res.appendingPathComponent("cat.png"))
        try encoder.encode(Sheet(cellWidth: cellW, cellHeight: cellH, columns: cols, originX: originX, groundY: groundY, animations: meta))
            .write(to: res.appendingPathComponent("cat.json"))
    }
    let preview = root.appendingPathComponent(".build/preview.png")
    try write(atlas, scale: only.isEmpty ? 2 : 3, background: SIMD4(0.45, 0.55, 0.62, 1), to: preview)
    print("\(n) frames, preview: \(preview.path)")
case "icon":
    let pal = try JSONDecoder().decode(Palette.self, from: Data(contentsOf: paletteURL))
    var pose = allAnimations().first { $0.name == "look" }!.frames[0]
    pose.viewYaw = 52
    let cat = Renderer(pal).render(pose)
    // 64x64 pixel art: the bust of the cat on a dusty pink tile, like the rug in the photos.
    let n = 64
    var icon = Bitmap(n, n)
    for y in 0..<n { for x in 0..<n {
        let d = simd_max(abs(V3(Float(x) - 31.5, Float(y) - 31.5, 0)) - V3(16, 16, 0), V3.zero)
        guard length(d) < 12 else { continue }
        let bg = mix(V3(0.93, 0.62, 0.57), V3(0.68, 0.33, 0.34), Float(y) / Float(n))
        let c = cat[x + 41, y + 25]
        icon[x, y] = SIMD4(mix(bg, V3(c.x, c.y, c.z), c.w), 1)
    } }
    let set = root.appendingPathComponent(".build/AppIcon.iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    var small = Bitmap(32, 32), tiny = Bitmap(16, 16)
    for (b, f) in [(32, 2), (16, 4)] { for y in 0..<b { for x in 0..<b {
        var s = SIMD4<Float>.zero
        for j in 0..<f { for i in 0..<f { let c = icon[x * f + i, y * f + j]; s += SIMD4(c.x * c.w, c.y * c.w, c.z * c.w, c.w) } }
        let v = s.w > 0 ? SIMD4(s.x / s.w, s.y / s.w, s.z / s.w, s.w / Float(f * f)) : .zero
        if b == 32 { small[x, y] = v } else { tiny[x, y] = v }
    } } }
    for (name, b, k) in [("16x16", tiny, 1), ("16x16@2x", small, 1), ("32x32", small, 1), ("32x32@2x", icon, 1), ("128x128", icon, 2),
                         ("128x128@2x", icon, 4), ("256x256", icon, 4), ("256x256@2x", icon, 8), ("512x512", icon, 8), ("512x512@2x", icon, 16)] {
        try write(b, scale: k, to: set.appendingPathComponent("icon_\(name).png"))
    }
default:
    print("usage: SpriteForge palette | icon | sprites [animation...]")
}
