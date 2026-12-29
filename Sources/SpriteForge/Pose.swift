import Foundation
import simd

/// Everything that can move between two frames.
struct Pose {
    var viewYaw: Float = 18           // turns the whole cat towards the viewer
    var hips = V3(-15, 25, 0), chest = V3(13, 25.5, 0)
    var hipR: Float = 10, chestR: Float = 10
    var arch: Float = 0               // back bent up (+) or down (-)
    var bodyPitch: Float = 0          // whole body rotation, for jumps
    var pivot = V3(0, 25, 0)
    var lift: Float = 0

    var head = V3(27, 37, 0)
    var yaw: Float = 12, pitch: Float = -4, roll: Float = 0
    var eye: Float = 1                // 0 closed, 1 open
    var happy = false                 // closed eyes curve upwards
    var gaze: Float = 0
    var mouth: Float = 0
    var ears: Float = 0               // + = folded back

    // Paws on the ground: near / far
    var frontN = V3(14, 2, 5), frontF = V3(12, 2, -5)
    var rearN = V3(-17, 2, 5.5), rearF = V3(-19, 2, -5.5)
    var frontToeN: Float = 0, frontToeF: Float = 0, rearToeN: Float = 0, rearToeF: Float = 0

    var sitting = false
    var curled = false
    var breath: Float = 0
    // Tail: Bezier offsets from the rump
    var tail: [V3] = [V3(-10, 1, 0), V3(-20, 12, 0), V3(-14, 32, 0)]
    var toy: V3? = nil, flap: Float = 0
}

struct Model {
    var prims: [Prim] = []
    var headC = V3.zero, headB = Basis()
    var pose: Pose
}

let headScale: Float = 1.2
private let headR = V3(10.2, 9.4, 10.6)

func build(_ pose: Pose) -> Model {
    var m = Model(pose: pose)
    let p = pose
    var out: [Prim] = []

    // Rigid transform used while airborne.
    let c = cos(rad(p.bodyPitch)), s = sin(rad(p.bodyPitch))
    func T(_ v: V3) -> V3 {
        let d = v - p.pivot
        return p.pivot + V3(d.x * c - d.y * s, d.x * s + d.y * c, d.z) + V3(0, p.lift, 0)
    }
    func ik(_ a: V3, _ b: V3, _ l1: Float, _ l2: Float, bend: Float) -> V3 {
        let d = b - a, len = min(max(length(d), 0.1), l1 + l2 - 0.05)
        let dir = normalize(d)
        let x = (l1 * l1 - l2 * l2 + len * len) / (2 * len)
        let h = sqrt(max(0, l1 * l1 - x * x))
        let perp = normalize(V3(-dir.y, dir.x, 0)) * bend
        return a + dir * x + perp * h
    }

    let headB = Basis.euler(yaw: p.yaw, pitch: p.pitch + p.bodyPitch * 0.5, roll: p.roll)

    if p.curled {
        let b = p.breath
        out.append(.ell(V3(-3, 11 + b * 0.5, -2), V3(23, 11.5 + b, 15), .body, basis: .euler(yaw: 0, pitch: 3), k: 5, fluff: 1.8))
        out.append(.ell(V3(-15, 10 + b * 0.4, 5), V3(11, 10 + b * 0.6, 9), .body, k: 5, fluff: 1.8))
        out.append(.ell(V3(11, 10, 3), V3(11, 9, 9), .chest, k: 5, fluff: 2))
        out.append(.cap(V3(6, 4, 11), V3(17, 2.6, 16), 3.4, 2.8, .leg, k: 2, u: (0.5, 0.95)))
        out.append(.cap(V3(-8, 4, 13), V3(1, 2.8, 16), 3.4, 2.8, .leg, k: 2, u: (0.5, 0.95)))
    } else {
        let hips = T(p.hips), chest = T(p.chest)
        let mid = T((p.hips + p.chest) / 2 + V3(0, p.arch, 0))
        let along = Basis.along(hips - chest)
        // Torso
        out.append(.cap(hips, mid, p.hipR, (p.hipR + p.chestR) / 2, .body, k: 5, fluff: 1.5))
        out.append(.cap(mid, chest, (p.hipR + p.chestR) / 2, p.chestR, .body, k: 5, fluff: 1.5))
        out.append(.ell((hips + chest) / 2 - along.y * (along.y.y > 0 ? 3.5 : -3.5), V3(15, 9, 8.5), .body, basis: along, k: 5, fluff: 2))
        // Neck and the big white ruff
        let neck = T(p.head) - headB.x * 4 - headB.y * 4
        out.append(.cap(chest + V3(1, 2, 0), neck, 9.5, 7.5, .chest, k: 5, fluff: 1.6))
        let ruffDir = normalize(chest - neck + V3(0, -7, 0))
        out.append(.ell(mix(neck, chest, 0.55) + V3(3.5, -1.5, 0), V3(12.5, 9.5, 11), .chest, basis: .along(ruffDir), k: 5, fluff: 3.2))

        // Legs
        func front(_ foot: V3, _ toe: Float, _ side: Float) {
            let sh = chest + V3(1, -2, 5 * side)
            let f = T(foot)
            let el = ik(sh, f + V3(0, 1.5, 0), 11.5, 12.5, bend: -1)
            out.append(.cap(sh, el, 5.6, 4.1, .leg, k: 4, fluff: 1.2, u: (0, 0.42)))
            out.append(.cap(el, f + V3(0, 1.2, 0), 4.0, 2.9, .leg, k: 2, fluff: 0.5, u: (0.42, 0.93)))
            let t = rad(toe + p.bodyPitch)
            out.append(.cap(f + V3(0, 0.9, 0), f + V3(3.2 * cos(t), 0.6 + 3.2 * sin(t), 0), 3.1, 2.8, .paw, k: 1.5, fluff: 0.2))
        }
        func rear(_ foot: V3, _ toe: Float, _ side: Float) {
            let f = T(foot)
            let t = rad(toe + p.bodyPitch)
            if p.sitting {
                out.append(.ell(hips + V3(4, -1.5, 6.5 * side), V3(10.5, 9.5, 6), .body, basis: .euler(yaw: 0, pitch: 28), k: 4, fluff: 1.6))
                out.append(.cap(f + V3(-7, 0.8, 0), f + V3(2, 0.6, 0), 3.2, 2.9, .paw, k: 2, fluff: 0.3))
                return
            }
            let hip = hips + V3(0, -1, 5.5 * side)
            let hock = f + V3(-4.2 * cos(t) - 7.5 * sin(t), 7.5 * cos(t) - 4.2 * sin(t) + 0.5, 0)
            let knee = ik(hip, hock, 11, 9.5, bend: 1)
            out.append(.cap(hip, knee, 8.2, 5.2, .body, k: 4, fluff: 1.9))
            out.append(.cap(knee, hock, 5, 3, .leg, k: 3, fluff: 1, u: (0.1, 0.55)))
            out.append(.cap(hock, f + V3(0, 1, 0), 2.8, 2.7, .leg, k: 1.5, fluff: 0.4, u: (0.55, 0.95)))
            out.append(.cap(f + V3(0, 0.9, 0), f + V3(3.4 * cos(t), 0.6 + 3.4 * sin(t), 0), 3.1, 2.8, .paw, k: 1.5, fluff: 0.2))
        }
        front(p.frontF, p.frontToeF, -1); front(p.frontN, p.frontToeN, 1)
        rear(p.rearF, p.rearToeF, -1); rear(p.rearN, p.rearToeN, 1)
    }

    // Tail: a plume, thin at the root and widest near the end.
    do {
        let root: V3 = p.curled ? V3(-23, 6, 4) : T(p.hips) + V3(-p.hipR * 0.7 * c, p.sitting ? -5 : 3, 0)
        let q = p.curled ? p.tail.map { root + $0 } : p.tail.map { o in
            root + V3(o.x * c - o.y * s, o.x * s + o.y * c, o.z) }
        let n = 9
        func bez(_ t: Float) -> V3 {
            let u = 1 - t
            return root * (u * u * u) + q[0] * (3 * u * u * t) + q[1] * (3 * u * t * t) + q[2] * (t * t * t)
        }
        func r(_ t: Float) -> Float { 2.2 + 3.2 * sin(.pi * pow(t, 1.1) * 0.86) }
        for i in 0..<n {
            let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
            out.append(.cap(bez(t0), bez(t1), r(t0), r(t1), .tail, k: 2, fluff: 0.5, u: (t0, t1)))
        }
        // Long locks fanning out of the core towards the tip, like a feather. They are attached
        // to fixed places on the tail, so the fur moves with it instead of flickering.
        let grounded = p.bodyPitch == 0
        func lock(_ t: Float, _ side: V3, _ len: Float, _ lean: Float, _ w: Float, _ shade: Float) {
            let d = normalize(bez(min(1, t + 0.04)) - bez(max(0, t - 0.04)))
            let across = normalize(side - d * dot(side, d))
            let from = bez(t) + across * r(t) * 0.35
            var to = from + normalize(across + d * lean) * (len + r(t) * 0.65)
            if grounded { to.y = max(to.y, 1.5) }
            out.append(.cap(from, to, w, 1.1, .lock, k: 0.6, fluff: 0, u: (t, shade)))
        }
        let sideways = V3(-0.71, 0.71, 0)
        for i in 0..<7 {
            if p.curled, i < 2 { continue }      // the root is tucked under the body
            let t = 0.08 + 0.135 * Float(i)
            let full = 0.36 + 0.64 * sin(.pi * min(1, t * 0.98 + 0.02))   // fullest in the middle
            let sweep = 0.85 + 1.9 * t                                     // hair lies flatter towards the tip
            let d = normalize(bez(min(1, t + 0.04)) - bez(max(0, t - 0.04)))
            let n = abs(d.z) > 0.9 ? sideways : normalize(V3(-d.y, d.x, 0))
            let long: Float = i % 2 == 0 ? 1 : 0.82
            lock(t, n, 18 * full * long, sweep, 4.2 * full + 0.5, i % 2 == 0 ? 0 : 1)
            lock(t + 0.065, -n, 15 * full * (1.82 - long), sweep * 0.55, 3.9 * full + 0.5, i % 2 == 0 ? 1 : 0)
            // Strands lying on top, towards the viewer, leaning left and right in turn.
            lock(t + 0.03, normalize(V3(0, 0, 1) + n * (i % 2 == 0 ? 1.1 : -1.1)), 14 * full, sweep + 0.3, 2.7, i % 2 == 0 ? 1 : 0)
        }
        // The tip splits into a few strands.
        let e = normalize(bez(1) - bez(0.93)), en = normalize(V3(-e.y, e.x, 0.001))
        for (a, len) in [(Float(0.05), Float(11)), (0.45, 7.5), (-0.4, 8)] {
            var to = bez(1) + normalize(e + en * a) * len
            if grounded { to.y = max(to.y, 1.5) }
            out.append(.cap(bez(0.96), to, 3.8, 0.9, .lock, k: 0.6, fluff: 0, u: (1, a > 0.5 ? 1 : 0)))
        }
    }

    // Head
    let hc = p.curled ? p.head : T(p.head)
    m.headC = hc; m.headB = headB
    func H(_ x: Float, _ y: Float, _ z: Float) -> V3 { hc + headB.world(V3(x, y, z) * headScale) }
    out.append(.ell(hc, headR * headScale, .head, basis: headB, k: 2.5, fluff: 0.35))
    for sd: Float in [-1, 1] {
        out.append(.ell(H(-0.5, -3.4, 8.0 * sd), V3(5.6, 5.4, 5.0) * headScale, .head, basis: .along(headB.world(V3(-0.6, -0.7, 0.5 * sd))), k: 3, fluff: 1.9))   // cheeks
        out.append(.ell(H(8.6, -3.6, 2.1 * sd), V3(3.3, 2.5, 2.9) * headScale, .head, basis: headB, k: 1.6, fluff: 0)) // muzzle
        // Ears: flattened cones, open to the front
        let back = p.ears
        let base = H(-0.8, 5.8, 6.4 * sd), tip = H(-1.5 - 5 * back, 14.6 - 4 * back, 10.8 * sd + 2 * back * sd)
        var e = Prim.cap(base, tip, 6.0, 0.7, .ear, k: 1.2, fluff: 0.5)
        let ax = normalize(tip - base)
        let ez = normalize(headB.x - ax * dot(headB.x, ax))
        e.basis = Basis(x: ax, y: cross(ez, ax), z: ez)
        e.flat = 2.1
        out.append(e)
    }
    out.append(.ell(H(8.2, -6.0, 0), V3(2.6, 2, 2.6) * headScale, .head, basis: headB, k: 1.6, fluff: 0))    // chin
    out.append(.ell(H(8.2, 0.0, 0), V3(3.6, 2.6, 2.4) * headScale, .head, basis: headB, k: 2.5, fluff: 0))   // bridge
    out.append(.ell(H(11.6, -1.7, 0), V3(1.1, 1.15, 1.7) * headScale, .nose, basis: headB, k: 0.3, fluff: 0))

    // The red butterfly toy from the photos: two wings per side, facing the viewer.
    if let t = p.toy {
        out.append(.cap(t + V3(0, -2.5, 0), t + V3(0, 2.5, 0), 1.3, 1.3, .toyBlack, k: 0.1, fluff: 0))
        for sd: Float in [-1, 1] {
            let spread = mix(1.0, 0.45, p.flap)
            for (dir, len, r) in [(V3(sd * spread, 0.75, -0.2), Float(6.2), Float(3.3)), (V3(sd * spread * 0.8, -0.7, -0.2), 4, 2.3)] {
                let d = normalize(dir)
                var w = Prim.cap(t + d * 1.2, t + d * (len + 1), 0.9, r, .toyRed, k: 0.1, fluff: 0)
                let n = normalize(V3(0, 0, 1) - d * d.z)
                w.basis = Basis(x: d, y: cross(n, d), z: n); w.flat = 3
                out.append(w)
            }
        }
    }
    m.prims = out
    return m
}
