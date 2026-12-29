import CoreGraphics
import Foundation

/// Things you can ask the cat to do.
public enum CatAction: String, CaseIterable {
    case look, sit, stand, walk, run, jump, sleep, groom, stretch, play, pet, come

    public var title: String {
        switch self {
        case .look: return "Look at me"
        case .sit: return "Sit"
        case .stand: return "Stand"
        case .walk: return "Walk"
        case .run: return "Run"
        case .jump: return "Jump on / off the Dock"
        case .sleep: return "Sleep"
        case .groom: return "Groom"
        case .stretch: return "Stretch"
        case .play: return "Play with butterfly"
        case .pet: return "Pet"
        case .come: return "Come to the pointer"
        }
    }
}

/// The part of the desktop the cat can stand on. Screen points, y up.
public struct World: Equatable {
    public struct Ledge: Equatable {
        public var minX, maxX, y: CGFloat
        public init(minX: CGFloat, maxX: CGFloat, y: CGFloat) { self.minX = minX; self.maxX = maxX; self.y = y }
        func contains(_ x: CGFloat) -> Bool { x >= minX && x <= maxX }
    }
    public var minX, maxX, floor: CGFloat
    public var dock: Ledge?
    public init(minX: CGFloat, maxX: CGFloat, floor: CGFloat, dock: Ledge? = nil) {
        self.minX = minX; self.maxX = maxX; self.floor = floor; self.dock = dock
    }
}

/// Behaviour and physics. Knows nothing about windows, so it can be unit tested.
public final class CatBrain {
    public enum State: Equatable {
        case acting(CatAction, remaining: Double)
        case crouching(remaining: Double, toDock: Bool, x: CGFloat)
        case airborne
        case landing(remaining: Double)
        case held
    }

    public private(set) var state: State = .acting(.sit, remaining: 2)
    public private(set) var position: CGPoint
    public private(set) var facingRight = true
    public private(set) var onDock = false
    /// Seconds since the current animation started.
    public private(set) var clock: Double = 0
    /// When false the cat only does what it is told, then sits.
    public var autonomous = true
    /// Screen points per sprite pixel.
    public var scale: CGFloat
    /// Screen points per modelling unit (the standing cat is about 25 units tall at the shoulder).
    public var unit: CGFloat { scale / CGFloat(sheet.unitsPerPixel) }
    public var pointer: CGPoint = .zero

    public let sheet: SpriteSheet
    private var velocity = CGVector.zero
    private var aimsForDock: Bool?         // nil = just falling, lands on whatever comes first
    private var random: () -> Double
    private var animation = "sit"

    static let gravity: CGFloat = 1900

    public init(sheet: SpriteSheet, position: CGPoint, scale: CGFloat, random: @escaping () -> Double = { .random(in: 0..<1) }) {
        self.sheet = sheet; self.position = position; self.scale = scale; self.random = random
    }

    // MARK: output

    public var animationName: String {
        switch state {
        case .acting(.come, _): return "run"
        case .acting(let a, _): return a == .jump ? "stand" : a.rawValue
        case .crouching: return "crouch"
        case .landing: return "land"
        case .held: return "held"
        case .airborne: return velocity.dy > 180 ? "rise" : velocity.dy < -180 ? "fall" : "apex"
        }
    }
    public var frame: Int { sheet.animation(animationName).frame(at: clock) }
    public var isMoving: Bool {
        switch state {
        case .acting(let a, _): return a == .walk || a == .run || a == .come
        default: return true
        }
    }

    // MARK: input

    public func perform(_ action: CatAction, in world: World) {
        guard state != .held, state != .airborne else { return }
        switch action {
        case .jump: startJump(in: world)
        case .come:
            facingRight = pointer.x >= position.x
            enter(.acting(.come, remaining: 8))
        case .walk, .run:
            // Head for the roomier side when close to an edge.
            let b = bounds(in: world), mid = (b.lowerBound + b.upperBound) / 2
            if ahead(in: world) < 160 { facingRight = position.x < mid }
            enter(.acting(action, remaining: action == .walk ? 4 + random() * 5 : 2 + random() * 2))
        default: enter(.acting(action, remaining: duration(of: action)))
        }
    }

    public func grab() { velocity = .zero; onDock = false; enter(.held) }
    public func drag(to p: CGPoint) { if state == .held { position = p } }
    public func drop() {
        guard state == .held else { return }
        fall()
    }

    // MARK: simulation

    public func update(_ dt: Double, world: World) {
        clock += dt
        defer {
            if animationName != animation { animation = animationName; clock = 0 }
        }
        switch state {
        case .held: return
        case .airborne: fly(dt, world); return
        default: break
        }

        guard checkFooting(world) else { return }

        switch state {
        case .crouching(let r, let toDock, let x):
            if r - dt > 0 { state = .crouching(remaining: r - dt, toDock: toDock, x: x) } else { leap(toDock: toDock, x: x, world) }
        case .landing(let r):
            if r - dt > 0 { state = .landing(remaining: r - dt) } else { next(after: nil, in: world) }
        case .acting(let a, let r):
            if a == .walk || a == .run || a == .come { move(a, dt, world) }
            guard case .acting(a, _) = state else { return }
            if r - dt > 0 { state = .acting(a, remaining: r - dt) } else { next(after: a, in: world) }
        default: break
        }
    }

    // MARK: private

    private func enter(_ s: State) {
        state = s
        clock = 0
        animation = animationName
    }

    private func duration(of a: CatAction) -> Double {
        switch a {
        case .sleep: return 25 + random() * 35
        case .stretch: return sheet.animation("stretch").duration
        case .pet: return 2.5
        case .look: return 4 + random() * 4
        default: return 3 + random() * 4
        }
    }

    private func next(after done: CatAction?, in world: World) {
        if done == .sleep { return enter(.acting(.stretch, remaining: duration(of: .stretch))) }
        if done == .come { return enter(.acting(.look, remaining: 4)) }
        guard autonomous else { return enter(.acting(.sit, remaining: 5)) }
        var choices: [(CatAction, Double)] = [
            (.sit, 3), (.stand, 2), (.look, 3), (.walk, 5), (.run, 1.2), (.groom, 2), (.stretch, 0.8), (.sleep, 1.3), (.play, 1.2),
        ]
        if world.dock != nil { choices.append((.jump, onDock ? 1 : 3)) }
        choices.removeAll { $0.0 == done }
        var r = random() * choices.reduce(0) { $0 + $1.1 }
        let pick = choices.first { r -= $0.1; return r < 0 } ?? choices[0]
        if pick.0 == .walk || pick.0 == .run { facingRight = random() < 0.5 }
        perform(pick.0, in: world)
    }

    private var margin: CGFloat { 34 * unit }

    private func bounds(in w: World) -> ClosedRange<CGFloat> {
        var lo = w.minX + margin, hi = w.maxX - margin
        if onDock, let d = w.dock { lo = max(lo, d.minX + 14 * unit); hi = min(hi, d.maxX - 14 * unit) }
        return lo <= hi ? lo...hi : (lo + hi) / 2...(lo + hi) / 2
    }

    private func ahead(in w: World) -> CGFloat {
        let b = bounds(in: w)
        return facingRight ? b.upperBound - position.x : position.x - b.lowerBound
    }

    /// Keeps the cat on its surface. Returns false when it just lost it.
    private func checkFooting(_ w: World) -> Bool {
        if onDock {
            guard let d = w.dock, d.contains(position.x) else { fall(); return false }
            position.y = d.y
        } else {
            if position.y > w.floor + 1 { fall(); return false }
            position.y = w.floor
            position.x = min(max(position.x, w.minX + margin), w.maxX - margin)
            // The Dock is solid: a cat in its way hops on top.
            if let d = w.dock, position.x > d.minX - 20 * unit, position.x < d.maxX + 20 * unit {
                switch state {
                case .crouching: break
                default: enter(.crouching(remaining: 0.25, toDock: true, x: landingSpot(on: d, w)))
                }
            }
        }
        return true
    }

    private func move(_ a: CatAction, _ dt: Double, _ w: World) {
        let gait = a == .walk ? "walk" : "run"
        let step = CGFloat(sheet.animation(gait).speed * dt) * scale
        if a == .come {
            let dx = pointer.x - position.x
            if abs(dx) <= max(step, 4) { return next(after: .come, in: w) }
            facingRight = dx > 0
        }
        let b = bounds(in: w)
        position.x += facingRight ? step : -step
        if !b.contains(position.x) {
            position.x = min(max(position.x, b.lowerBound), b.upperBound)
            if a == .come { return next(after: .come, in: w) }
            facingRight.toggle()
        }
    }

    private func landingSpot(on d: World.Ledge, _ w: World) -> CGFloat {
        let inset = min(45 * unit, (d.maxX - d.minX) / 2)
        return min(max(position.x, d.minX + inset), d.maxX - inset)
    }

    private func startJump(in w: World) {
        if onDock, let d = w.dock {
            // Hop off at the nearest side that has floor next to it.
            let left = d.minX - 60 * unit, right = d.maxX + 60 * unit
            let canLeft = left > w.minX + margin, canRight = right < w.maxX - margin
            let goRight = canRight && (!canLeft || d.maxX - position.x < position.x - d.minX)
            guard canLeft || canRight else { return enter(.crouching(remaining: 0.45, toDock: true, x: position.x)) }
            enter(.crouching(remaining: 0.45, toDock: false, x: goRight ? right : left))
        } else if let d = w.dock {
            enter(.crouching(remaining: 0.45, toDock: true, x: landingSpot(on: d, w)))
        } else {
            // No Dock in sight: a jump for the joy of it.
            if ahead(in: w) < 130 * unit { facingRight.toggle() }
            enter(.crouching(remaining: 0.45, toDock: false, x: position.x + (facingRight ? 110 : -110) * unit))
        }
        if case .crouching(_, _, let x) = state, abs(x - position.x) > 1 { facingRight = x > position.x }
    }

    private func leap(toDock: Bool, x: CGFloat, _ w: World) {
        let targetY = toDock ? (w.dock?.y ?? w.floor) : w.floor
        // Long jumps arc higher.
        let clearance = 55 * unit + min(abs(x - position.x) * 0.18, 120)
        let top = max(position.y, targetY) + clearance
        let vy = sqrt(2 * Self.gravity * (top - position.y))
        let time = vy / Self.gravity + sqrt(2 * (top - targetY) / Self.gravity)
        velocity = CGVector(dx: (x - position.x) / time, dy: vy)
        if abs(x - position.x) > 1 { facingRight = x > position.x }
        aimsForDock = toDock && w.dock != nil
        onDock = false
        enter(.airborne)
    }

    private func fall() {
        velocity = .zero; aimsForDock = nil; onDock = false
        enter(.airborne)
    }

    private func fly(_ dt: Double, _ w: World) {
        let before = position.y
        velocity.dy -= Self.gravity * CGFloat(dt)
        position.x += velocity.dx * CGFloat(dt)
        position.y += velocity.dy * CGFloat(dt)
        position.x = min(max(position.x, w.minX + margin), w.maxX - margin)
        guard velocity.dy < 0 else { return }
        if aimsForDock != false, let d = w.dock, d.contains(position.x), before >= d.y - 1, position.y <= d.y {
            land(y: d.y, dock: true)
        } else if position.y <= w.floor {
            land(y: w.floor, dock: false)
        }
    }

    private func land(y: CGFloat, dock: Bool) {
        position.y = y; velocity = .zero; onDock = dock
        enter(.landing(remaining: 0.28))
    }
}
