import Foundation
import simd

struct Anim {
    var name: String, fps: Double, loop: Bool
    var stride: Double = 0        // ground covered per cycle, in sprite pixels
    var frames: [Pose]
}

private func wave(_ i: Int, _ n: Int, _ phase: Float = 0) -> Float { sin((Float(i) / Float(n) + phase) * 2 * .pi) }

private func standing(_ sway: Float = 0) -> Pose {
    var p = Pose()
    p.tail = [V3(-9, 0, 0), V3(-22, 14, 0), V3(-10 + sway * 5, 34, sway * 5)]
    return p
}

private func sitting(_ sway: Float = 0) -> Pose {
    var p = Pose()
    p.sitting = true
    p.viewYaw = 24
    p.hips = V3(-9, 12, 0); p.chest = V3(4, 26, 0); p.hipR = 11; p.chestR = 9
    p.head = V3(12, 42, 0)
    p.frontN = V3(9, 2, 4.4); p.frontF = V3(9, 2, -4.4)
    p.rearN = V3(4, 2, 9); p.rearF = V3(4, 2, -9)
    p.tail = [V3(-14, -5, 2), V3(-26, 0, 4), V3(-25 + sway * 3, 15 + sway * 2, 2)]
    return p
}

/// Sitting, turned to face the user.
private func facing(_ sway: Float = 0) -> Pose {
    var p = sitting(sway)
    p.viewYaw = 58
    p.yaw = 30; p.pitch = 2
    p.head = V3(11, 42, 2)
    p.tail = [V3(-8, -5, -14), V3(-10, -4, -34), V3(-2, 13 + sway * 2, -37)]
    return p
}

/// One paw along the walk cycle: on the ground for `duty`, then swung forward.
private func step(_ ph: Float, duty: Float, reach: Float, lift: Float) -> (x: Float, y: Float, toe: Float) {
    let t = ph - ph.rounded(.down)
    if t < duty { return (mix(reach, -reach, t / duty), 0, 0) }
    let u = (t - duty) / (1 - duty)
    return (mix(-reach, reach, u * u * (3 - 2 * u)), sin(u * .pi) * lift, mix(-55, 20, u) * sin(u * .pi))
}

func allAnimations() -> [Anim] {
    var out: [Anim] = []

    out.append(Anim(name: "stand", fps: 6, loop: true, frames: (0..<8).map { i in
        var p = standing(wave(i, 8))
        p.chest.y += 0.4 * wave(i, 8, 0.2)
        if i == 6 { p.eye = 0 }
        return p
    }))

    out.append(Anim(name: "sit", fps: 5, loop: true, frames: (0..<8).map { i in
        var p = sitting(wave(i, 8))
        p.head.y += 0.4 * wave(i, 8, 0.2)
        if i == 5 { p.eye = 0 }
        if i == 2 || i == 3 { p.yaw = 26 }
        return p
    }))

    out.append(Anim(name: "look", fps: 5, loop: true, frames: (0..<10).map { i in
        var p = facing(wave(i, 10))
        p.head.y += 0.4 * wave(i, 10, 0.2)
        if i == 4 { p.eye = 0 }
        if (6...8).contains(i) { p.roll = i == 7 ? 13 : 8 }
        return p
    }))

    out.append(Anim(name: "pet", fps: 6, loop: true, frames: (0..<6).map { i in
        var p = facing(wave(i, 6))
        p.eye = 0; p.happy = true; p.pitch = 10
        p.roll = 7 * wave(i, 6); p.head.y += 0.8 * wave(i, 6, 0.25)
        return p
    }))

    let reach: Float = 7.5, duty: Float = 0.62
    out.append(Anim(name: "walk", fps: 11, loop: true, stride: Double(2 * reach / duty), frames: (0..<8).map { i in
        let t = Float(i) / 8
        var p = standing(wave(i, 8) * 0.6)
        func put(_ base: V3, _ off: Float) -> (V3, Float) {
            let s = step(t + off, duty: duty, reach: reach, lift: 4.5)
            return (base + V3(s.x, s.y, 0), s.toe)
        }
        (p.rearN, p.rearToeN) = put(V3(-17, 2, 5.5), 0)
        (p.frontN, p.frontToeN) = put(V3(13, 2, 5), 0.75)
        (p.rearF, p.rearToeF) = put(V3(-17, 2, -5.5), 0.5)
        (p.frontF, p.frontToeF) = put(V3(13, 2, -5), 0.25)
        let bob = 0.6 * wave(i * 2, 8)
        p.hips.y += bob; p.chest.y -= bob; p.head.y -= bob * 0.8; p.head.x += 0.6 * wave(i * 2, 8, 0.25)
        return p
    }))

    // Gallop: rear pair drives, front pair catches, spine flexes in between.
    out.append(Anim(name: "run", fps: 16, loop: true, stride: 78, frames: (0..<8).map { i in
        let t = Float(i) / 8
        var p = Pose()
        let flex = cos(t * 2 * .pi)                    // +1 stretched, -1 gathered
        p.hips = V3(-15 - 2.5 * flex, 23 + 2 * sin(t * 2 * .pi), 0)
        p.chest = V3(12 + 3 * flex, 23.5 - 2 * sin(t * 2 * .pi), 0)
        p.arch = -2.2 * flex + 1.5
        p.lift = 2.4 * abs(flex)
        p.head = V3(27 + 3 * flex, 32 - 1.6 * sin(t * 2 * .pi), 0); p.pitch = -4; p.ears = 0.45
        func paw(_ x: Float, _ ph: Float, _ z: Float) -> (V3, Float) {
            let a = (t + ph) * 2 * .pi
            return (V3(x + 15 * cos(a), 2 + max(0, 7 * sin(a)), z), 40 * sin(a) - 25 * max(0, -cos(a)))
        }
        // Front paws reach forward while the rear paws push back.
        (p.frontN, p.frontToeN) = paw(16, 0, 4.5); (p.frontF, p.frontToeF) = paw(16, 0.09, -4.5)
        (p.rearN, p.rearToeN) = paw(-18, 0.5, 5); (p.rearF, p.rearToeF) = paw(-18, 0.41, -5)
        p.tail = [V3(-12, 3, 0), V3(-22, 5 + 3 * flex, 0), V3(-29, 9 + 5 * sin(t * 2 * .pi), 0)]
        return p
    }))

    // Jump phases are picked by vertical speed in the app, not by time.
    var crouch = standing()
    crouch.hips.y = 17; crouch.chest.y = 16; crouch.chest.x = 11; crouch.arch = 2
    crouch.head = V3(25, 27, 0); crouch.pitch = 14
    crouch.tail = [V3(-10, -3, 0), V3(-22, -2, 0), V3(-30, 8, 0)]
    var wiggle = crouch; wiggle.hips.y += 1.5; wiggle.hips.z = 1.5; wiggle.tail[2] = V3(-28, 12, 4)
    out.append(Anim(name: "crouch", fps: 9, loop: true, frames: [crouch, wiggle]))

    func air(_ pitch: Float, front: V3, rear: V3, toes: Float, tail: [V3]) -> Pose {
        var p = Pose()
        p.bodyPitch = pitch; p.lift = 4; p.head = V3(28, 34, 0); p.pitch = 4
        p.frontN = V3(front.x, front.y, 4.5); p.frontF = V3(front.x - 3, front.y + 1, -4.5)
        p.rearN = V3(rear.x, rear.y, 5); p.rearF = V3(rear.x - 3, rear.y + 1, -5)
        p.rearToeN = toes; p.rearToeF = toes; p.frontToeN = toes * 0.5; p.frontToeF = toes * 0.5
        p.tail = tail
        return p
    }
    out.append(Anim(name: "rise", fps: 8, loop: false, frames: [
        air(34, front: V3(29, 12, 0), rear: V3(-30, 6, 0), toes: -60, tail: [V3(-12, -2, 0), V3(-22, 0, 0), V3(-30, 8, 0)]),
        air(22, front: V3(27, 14, 0), rear: V3(-26, 7, 0), toes: -40, tail: [V3(-12, 0, 0), V3(-22, 4, 0), V3(-28, 14, 0)]),
    ]))
    out.append(Anim(name: "apex", fps: 8, loop: false, frames: [
        air(0, front: V3(23, 12, 0), rear: V3(-12, 10, 0), toes: -10, tail: [V3(-10, 4, 0), V3(-20, 12, 0), V3(-20, 28, 0)]),
    ]))
    out.append(Anim(name: "fall", fps: 8, loop: false, frames: [
        air(-24, front: V3(25, 5, 0), rear: V3(-20, 9, 0), toes: -20, tail: [V3(-9, 6, 0), V3(-14, 18, 0), V3(-10, 32, 0)]),
    ]))
    var land = crouch; land.tail = [V3(-9, 4, 0), V3(-18, 16, 0), V3(-14, 30, 0)]; land.pitch = -8
    var land2 = standing(); land2.hips.y = 21; land2.chest.y = 20; land2.head.y = 32
    out.append(Anim(name: "land", fps: 10, loop: false, frames: [land, land2]))

    out.append(Anim(name: "sleep", fps: 3, loop: true, frames: (0..<6).map { i in
        var p = Pose()
        p.curled = true; p.viewYaw = 8
        p.breath = 0.8 * wave(i, 6)
        p.head = V3(16, 11.5 + 0.3 * wave(i, 6), 10); p.yaw = 48; p.pitch = -14; p.roll = -8
        p.eye = 0
        p.tail = [V3(-9, 0, 12), V3(6, 1, 19), V3(24, 1, 17)]
        return p
    }))

    // Grooming: licking a raised front paw.
    out.append(Anim(name: "groom", fps: 7, loop: true, frames: (0..<6).map { i in
        var p = sitting(0.5 * wave(i, 6))
        p.viewYaw = 34
        let l = wave(i, 6)
        p.head = V3(11, 41 + l * 1.2, 0); p.pitch = -20 + 7 * l; p.yaw = 16; p.eye = 0
        p.frontN = V3(23, 25 + l * 1.5, 9); p.frontToeN = 75
        p.mouth = l > 0 ? 0.7 : 0
        return p
    }))

    // Play bow: front down, rump up.
    out.append(Anim(name: "stretch", fps: 5, loop: false, frames: [0.3, 0.75, 1, 1, 1, 0.8, 0.35].map { (k: Float) in
        var p = standing()
        p.hips.y += 1.5 * k; p.chest = V3(13 + 3 * k, 25.5 - 12 * k, 0); p.arch = -2.5 * k
        p.head = V3(27 + 3 * k, 37 - 13 * k, 0); p.pitch = 10 * k; p.ears = 0.5 * k
        p.frontN = V3(14 + 16 * k, 2, 5); p.frontF = V3(12 + 16 * k, 2, -5)
        p.eye = k > 0.7 ? 0 : 1; p.mouth = k > 0.95 ? 1 : 0
        return p
    }))

    // Batting at the butterfly.
    out.append(Anim(name: "play", fps: 9, loop: true, frames: (0..<8).map { i in
        var p = sitting(wave(i, 8))
        let a = Float(i) / 8 * 2 * .pi
        p.toy = V3(42 + 3 * cos(a), 38 + 7 * sin(a), 6); p.flap = i % 2 == 0 ? 0.15 : 0.9
        p.head = V3(13, 41, 1); p.pitch = 8 * sin(a); p.yaw = 14
        let hit = max(0, sin(a + 0.6))
        p.frontN = V3(12 + 15 * hit, 10 + 17 * hit, 4.4 + 5 * hit); p.frontToeN = 50 * hit
        return p
    }))

    // Picked up by the mouse: hanging from the scruff.
    out.append(Anim(name: "held", fps: 5, loop: true, frames: (0..<4).map { i in
        var p = Pose()
        let s = wave(i, 4)
        p.viewYaw = 30; p.bodyPitch = 62; p.pivot = V3(4, 34, 0); p.lift = 10
        p.head = V3(25, 34, 0); p.pitch = -36; p.yaw = 22; p.ears = 0.4
        p.frontN = V3(9, 11, 4.5); p.frontF = V3(8, 12, -4.5); p.frontToeN = -60; p.frontToeF = -60
        p.rearN = V3(-21 + s * 2, 9, 5); p.rearF = V3(-21 - s * 2, 10, -5); p.rearToeN = -40; p.rearToeF = -40
        p.tail = [V3(-8, -2, 0), V3(-16, 2 + 3 * s, 0), V3(-20, 10 + 4 * s, 3 * s)]
        return p
    }))
    return out
}
