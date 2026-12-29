import AppKit
import DuneCore

/// `Dune --snapshots DIR`: plays every action through the real windows and saves pictures of them,
/// without needing the Screen Recording permission. Only this app's own windows are ever drawn.
enum Snapshots {
    static func run(_ c: Companion, into dir: URL, panel: NSWindow) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        c.brain.autonomous = false
        var now = 1000.0
        func advance(_ s: Double) { for _ in 0..<Int(s * 60) { now += 1.0 / 60; c.step(1.0 / 60, now: now) } }
        for (i, a) in CatAction.allCases.enumerated() where a != .come {
            c.perform(a)
            if a == .jump {
                for (j, t) in [0.3, 0.3, 0.25, 0.25, 0.8].enumerated() { advance(t); try save(c, dir, "\(i)-jump-\(j)") }
                c.perform(.jump); advance(2.5)
                try save(c, dir, "\(i)-jump-off")
            } else {
                advance(a == .sleep ? 2.2 : a == .run ? 0.3 : 0.7)
                try save(c, dir, "\(i)-\(a.rawValue)")
            }
        }
        c.brain.grab(); c.brain.drag(to: CGPoint(x: c.brain.position.x, y: 90)); advance(0.3)
        try save(c, dir, "held")
        c.brain.drop(); advance(1); c.onTick()
        try png(image(of: panel.contentView!.superview ?? panel.contentView!), dir.appendingPathComponent("panel.png"))
    }

    private static func image(of v: NSView) -> NSImage {
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        let i = NSImage(size: v.bounds.size)
        i.addRepresentation(rep)
        return i
    }

    /// The bottom strip of the screen, with a plain backdrop instead of the desktop.
    private static func save(_ c: Companion, _ dir: URL, _ name: String) throws {
        let f = Desktop.screen(at: c.brain.position)!.frame
        let strip = NSImage(size: CGSize(width: f.width, height: 260), flipped: false) { r in
            NSGradient(starting: NSColor(srgbRed: 0.27, green: 0.4, blue: 0.55, alpha: 1), ending: NSColor(srgbRed: 0.6, green: 0.72, blue: 0.78, alpha: 1))!.draw(in: r, angle: -90)
            for w in [c.practiceDock, c.window] as [NSWindow] where w.isVisible {
                image(of: w.contentView!).draw(in: w.frame.offsetBy(dx: -f.minX, dy: -f.minY))
            }
            return true
        }
        try png(strip, dir.appendingPathComponent(name + ".png"))
        print(name.padding(toLength: 14, withPad: " ", startingAt: 0), c.statusText.replacingOccurrences(of: "\n", with: " | "))
    }

    private static func png(_ i: NSImage, _ url: URL) throws {
        guard let t = i.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try d.write(to: url)
    }
}
