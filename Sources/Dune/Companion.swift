import AppKit
import DuneCore

/// Ties the brain, the window and the desktop together.
final class Companion {
    let sprites: Sprites, brain: CatBrain, desktop = Desktop()
    let window = CatWindow(), view = CatView(frame: .zero)
    let practiceDock = PracticeDock()
    private(set) var world: World
    private var timer: Timer?, rate = 0.0
    private var last = CACurrentMediaTime(), nextParticle = 0.0
    private var grabOffset = CGPoint.zero
    var onTick: () -> Void = {}

    init(sprites: Sprites, scale: CGFloat) {
        self.sprites = sprites
        let f = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let start = CGPoint(x: f.minX + f.width * 0.25, y: f.minY)
        brain = CatBrain(sheet: sprites.sheet, position: start, scale: scale)
        world = desktop.world(at: start, now: 0)
        view.pixel = scale
        window.contentView = view
        view.onClick = { [unowned self] in brain.perform(.pet, in: world); burst(.heart, 3) }
        view.onGrab = { [unowned self] in
            let m = NSEvent.mouseLocation
            brain.grab()
            // Held by the scruff: the pointer ends up at the back of the neck.
            grabOffset = CGPoint(x: (brain.facingRight ? 3 : -3) * brain.scale, y: 58 * brain.scale)
            brain.drag(to: CGPoint(x: m.x - grabOffset.x, y: m.y - grabOffset.y))
        }
        view.onDrag = { [unowned self] m in brain.drag(to: CGPoint(x: m.x - grabOffset.x, y: m.y - grabOffset.y)); render() }
        view.onDrop = { [unowned self] in brain.drop() }
        render()
        window.orderFrontRegardless()
        schedule()
    }

    func setScale(_ s: CGFloat) { brain.scale = s; view.pixel = s; view.needsDisplay = true; render() }

    func perform(_ a: CatAction) {
        brain.pointer = NSEvent.mouseLocation
        brain.perform(a, in: world)
        if a == .pet { burst(.heart, 3) }
        schedule()
    }

    // Only as many ticks as the current movement needs, to stay light on the battery.
    private func schedule() {
        let want: Double = brain.animationName == "walk" ? 30 : brain.isMoving ? 60 : 12
        if want == rate { return }
        rate = want
        timer?.invalidate()
        let t = Timer(timeInterval: 1 / want, repeats: true) { [unowned self] _ in tick() }
        t.tolerance = want > 30 ? 0 : 0.2 / want
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.1)
        last = now
        step(dt, now: now)
        schedule()
        onTick()
    }

    /// One simulation step. Split in small slices so slow frames do not tunnel through the Dock.
    func step(_ dt: Double, now: Double) {
        brain.pointer = NSEvent.mouseLocation
        world = desktop.world(at: brain.position, now: now)
        let n = max(1, Int((dt * 60).rounded(.up)))
        for _ in 0..<n { brain.update(dt / Double(n), world: world) }
        updateParticles(dt, now: now)
        render()
        updatePracticeDock()
        updateClickThrough()
    }

    func render() {
        let s = brain.scale, sh = sprites.sheet
        let ox = brain.facingRight ? CGFloat(sh.originX) : CGFloat(sh.cellWidth - sh.originX)
        let k = window.screen?.backingScaleFactor ?? 2
        func snap(_ v: CGFloat) -> CGFloat { (v * k).rounded() / k }
        let f = CGRect(x: snap(brain.position.x - ox * s), y: snap(brain.position.y - CGFloat(sh.groundY) * s),
                       width: CGFloat(sh.cellWidth) * s, height: CGFloat(sh.cellHeight) * s)
        if f != window.frame { window.setFrame(f, display: false) }
        view.image = sprites.image(brain.frame, facingRight: brain.facingRight)
    }

    private func updatePracticeDock() {
        guard desktop.usingPracticeDock, let d = world.dock else { practiceDock.orderOut(nil); return }
        let f = CGRect(x: d.minX, y: world.floor + 6, width: d.maxX - d.minX, height: d.y - world.floor - 6)
        if practiceDock.frame != f { practiceDock.setFrame(f, display: true) }
        if !practiceDock.isVisible { practiceDock.orderFrontRegardless() }
    }

    private func updateClickThrough() {
        if brain.state == .held { window.ignoresMouseEvents = false; return }
        let m = NSEvent.mouseLocation, f = window.frame, s = brain.scale
        let hit = f.contains(m) && sprites.isOpaque(brain.frame, x: Int((m.x - f.minX) / s), y: Int((m.y - f.minY) / s), facingRight: brain.facingRight)
        // Do not cut off a click that is still going on.
        if (hit || NSEvent.pressedMouseButtons == 0), window.ignoresMouseEvents == hit { window.ignoresMouseEvents = !hit }
    }

    private func burst(_ g: CatView.Glyph, _ n: Int) {
        let w = Double(sprites.sheet.cellWidth)
        let head = Double(sprites.sheet.originX) + 6
        for i in 0..<n {
            let x = (brain.facingRight ? head : w - head) - 4 + Double(i - n / 2) * 12
            view.particles.append(.init(glyph: g, x: x, y: 74 + Double(i % 2) * 6, age: -Double(i) * 0.15, life: 1.5))
        }
    }

    private func updateParticles(_ dt: Double, now: Double) {
        if case .acting(.sleep, _) = brain.state, now > nextParticle {
            nextParticle = now + 1.6
            let x = Double(sprites.sheet.originX) + 26
            view.particles.append(.init(glyph: .zed, x: brain.facingRight ? x : Double(sprites.sheet.cellWidth) - x - 7, y: 46, age: 0, life: 2.6))
        }
        guard !view.particles.isEmpty else { return }
        // No snoring once awake, no hearts when picked up.
        let animation = brain.animationName
        view.particles.removeAll { $0.glyph == .zed ? animation != "sleep" : animation != "pet" }
        view.particles = view.particles.compactMap { p in
            var q = p
            q.age += dt
            q.y += dt * 14
            if p.glyph == .zed { q.x += dt * 4 * sin(q.age * 3) }
            return q.age < q.life ? q : nil
        }
    }

    var statusText: String {
        let p = brain.position
        let place = brain.onDock ? "Dock" : p.y > world.floor + 1 ? "air" : "floor"
        let dock = desktop.usingPracticeDock ? "practice" : world.dock == nil ? "hidden" : "visible"
        return "animation  \(brain.animationName)\nposition   \(Int(p.x)), \(Int(p.y)) (\(place))\nDock       \(dock)"
    }
}
