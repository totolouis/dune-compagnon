import Foundation
import simd

// Cat space: +x = where the cat walks, +y = up, +z = towards the viewer. 1 unit = 1 sprite pixel.

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
func sat(_ x: Float) -> Float { min(1, max(0, x)) }
func step01(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = sat((x - a) / (b - a)); return t * t * (3 - 2 * t) }
func rad(_ d: Float) -> Float { d * .pi / 180 }

/// Orthonormal frame. For fur, x runs along the hair.
struct Basis {
    var x = V3(1, 0, 0), y = V3(0, 1, 0), z = V3(0, 0, 1)
    func local(_ v: V3) -> V3 { V3(dot(v, x), dot(v, y), dot(v, z)) }
    func world(_ v: V3) -> V3 { x * v.x + y * v.y + z * v.z }

    static func along(_ d: V3, hint: V3 = V3(0, 0, 1)) -> Basis {
        let x = normalize(d)
        var h = hint
        if abs(dot(x, h)) > 0.95 { h = V3(0, 1, 0) }
        let y = normalize(cross(h, x))
        return Basis(x: x, y: y, z: cross(x, y))
    }
    /// yaw 0 faces +x, yaw 90 faces the viewer. x = forward, y = up, z = the cat's right.
    static func euler(yaw: Float, pitch: Float, roll: Float = 0) -> Basis {
        let cy = cos(rad(yaw)), sy = sin(rad(yaw)), cp = cos(rad(pitch)), sp = sin(rad(pitch))
        let f = V3(cy * cp, sp, sy * cp)
        let u0 = V3(-cy * sp, cp, -sy * sp)
        let s0 = cross(f, u0)
        let cr = cos(rad(roll)), sr = sin(rad(roll))
        return Basis(x: f, y: u0 * cr + s0 * sr, z: s0 * cr - u0 * sr)
    }
}

enum Mat { case body, chest, head, ear, leg, paw, tail, lock, nose, toyRed, toyBlack }

struct Prim {
    enum Shape { case capsule, ellipsoid }
    var shape: Shape
    var a: V3, b: V3          // capsule ends (ellipsoid: a = centre)
    var r1: Float, r2: Float
    var radii = V3(1, 1, 1)
    var basis = Basis()
    var k: Float              // blend softness
    var fluff: Float          // fur length
    var mat: Mat
    var u0: Float = 0, u1: Float = 1   // position along the limb, for stripes
    var flat: Float = 1       // squash along basis.z

    static func cap(_ a: V3, _ b: V3, _ r1: Float, _ r2: Float, _ mat: Mat, k: Float = 3, fluff: Float = 0.6,
                    u: (Float, Float) = (0, 1)) -> Prim {
        Prim(shape: .capsule, a: a, b: b, r1: r1, r2: r2,
             basis: .along(length(b - a) < 0.01 ? V3(1, 0, 0) : b - a), k: k, fluff: fluff, mat: mat, u0: u.0, u1: u.1)
    }
    static func ell(_ c: V3, _ radii: V3, _ mat: Mat, basis: Basis = Basis(), k: Float = 4, fluff: Float = 1) -> Prim {
        Prim(shape: .ellipsoid, a: c, b: c, r1: 0, r2: 0, radii: radii, basis: basis, k: k, fluff: fluff, mat: mat)
    }

    var centre: V3 { (a + b) / 2 }
    var bound: Float { shape == .ellipsoid ? radii.max() : length(b - a) / 2 + max(r1, r2) }

    @inline(__always) func dist(_ p: V3) -> Float {
        switch shape {
        case .capsule:
            var pa = p - a
            if flat != 1 { let z = dot(pa, basis.z); pa += basis.z * (z * (flat - 1)) }
            let ba = b - a
            let t = sat(dot(pa, ba) / max(dot(ba, ba), 1e-5))
            return (length(pa - ba * t) - mix(r1, r2, t)) / flat
        case .ellipsoid:
            let q = basis.local(p - a)
            let k0 = length(q / radii), k1 = length(q / (radii * radii))
            return k1 < 1e-5 ? -radii.min() : k0 * (k0 - 1) / k1
        }
    }
}

@inline(__always) private func hash(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
    var h = UInt32(bitPattern: x &* 374761393 &+ y &* 668265263 &+ z &* 1274126177)
    h = (h ^ (h >> 13)) &* 1274126177
    return Float((h ^ (h >> 16)) & 0xFFFF) / 65535
}

/// Value noise, 0...1.
func noise(_ p: V3) -> Float {
    let f = p.rounded(.down), w0 = p - f, w = w0 * w0 * (3 - 2 * w0)
    let x = Int32(f.x), y = Int32(f.y), z = Int32(f.z)
    func l(_ dy: Int32, _ dz: Int32) -> Float { mix(hash(x, y + dy, z + dz), hash(x + 1, y + dy, z + dz), w.x) }
    return mix(mix(l(0, 0), l(1, 0), w.y), mix(l(0, 1), l(1, 1), w.y), w.z)
}
