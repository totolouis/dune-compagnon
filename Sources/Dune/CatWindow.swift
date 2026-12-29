import AppKit
import DuneCore

/// Small see-through window that follows the cat. Clicks outside the fur go to whatever is behind.
final class CatWindow: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class CatView: NSView {
    struct Particle { var glyph: Glyph, x, y, age, life: Double }
    enum Glyph { case heart, zed }

    var image: CGImage? { didSet { if image !== oldValue { needsDisplay = true } } }
    var pixel: CGFloat = 1.5
    var particles: [Particle] = [] { didSet { if !particles.isEmpty || !oldValue.isEmpty { needsDisplay = true } } }
    var onClick: () -> Void = {}, onGrab: () -> Void = {}, onDrop: () -> Void = {}
    var onDrag: (CGPoint) -> Void = { _ in }
    var contextMenu: () -> NSMenu? = { nil }
    private var pressed: CGPoint?, dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let image else { return }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: bounds)
        ctx.setShouldAntialias(false)
        for p in particles {
            let rows = p.glyph == .heart ? Self.heart : Self.zed
            let fade = min(1, (p.life - p.age) / 0.5)
            for (j, row) in rows.enumerated() { for (i, ch) in row.enumerated() where ch != "." {
                let c: NSColor
                switch (p.glyph, ch) {
                case (.heart, "o"): c = NSColor(srgbRed: 1, green: 0.72, blue: 0.75, alpha: fade)
                case (.heart, "#"): c = NSColor(srgbRed: 0.91, green: 0.24, blue: 0.33, alpha: fade)
                case (.zed, "#"): c = NSColor(srgbRed: 0.86, green: 0.93, blue: 1, alpha: fade)
                default: c = NSColor(srgbRed: 0.15, green: 0.12, blue: 0.2, alpha: fade * 0.9)
                }
                ctx.setFillColor(c.cgColor)
                let x = (p.x.rounded() + Double(i)) * pixel, y = (p.y.rounded() - Double(j)) * pixel
                ctx.fill(CGRect(x: x, y: y, width: pixel, height: pixel))
            } }
        }
    }
    static let heart = [
        ".xx...xx.",
        "x##x.x##x",
        "x#o#x###x",
        "x#######x",
        ".x#####x.",
        "..x###x..",
        "...x#x...",
        "....x....",
    ]
    static let zed = [
        "xxxxxxx",
        "x#####x",
        "xxxx##x",
        ".xx##x.",
        "xx##xx.",
        "x##xxxx",
        "x#####x",
        "xxxxxxx",
    ]

    override func mouseDown(with event: NSEvent) { pressed = NSEvent.mouseLocation; dragging = false }
    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        if !dragging, let s = pressed, hypot(p.x - s.x, p.y - s.y) > 4 { dragging = true; onGrab() }
        if dragging { onDrag(p) }
    }
    override func mouseUp(with event: NSEvent) {
        if dragging { onDrop() } else { onClick() }
        dragging = false; pressed = nil
    }
    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }
}
