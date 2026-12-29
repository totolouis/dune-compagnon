import Foundation
import simd

let cellW = 80, cellH = 65, groundY = 5, originX = 41
/// Cat-space units covered by one sprite pixel.
let unitsPerPixel: Float = 1.6
private let SS = 6

struct Bitmap {
    var w: Int, h: Int
    var px: [SIMD4<Float>]      // straight alpha, top row first
    init(_ w: Int, _ h: Int) { self.w = w; self.h = h; px = Array(repeating: .zero, count: w * h) }
    subscript(_ x: Int, _ y: Int) -> SIMD4<Float> {
        get { x < 0 || y < 0 || x >= w || y >= h ? .zero : px[y * w + x] }
        set { if x >= 0, y >= 0, x < w, y < h { px[y * w + x] = newValue } }
    }
}

/// Flat areas of colour. Each one has four tones and nothing in between.
enum Ink: Int, CaseIterable { case white, coat, saddle, dark, smoke, grey, stripe, earInner, red, black }

struct Renderer {
    private let tones: [[V3]]
    private let outline = V3(0.17, 0.13, 0.16)
    private let blue: V3, pink: V3

    init(_ p: Palette) {
        func ramp(_ c: V3, _ l: [Float] = [0.60, 0.80, 1.0, 1.10]) -> [V3] {
            let shift = [V3(0.94, 0.92, 1.10), V3(0.98, 0.97, 1.04), V3(1, 1, 1), V3(1.01, 1, 0.97)]
            return zip(l, shift).map { simd_clamp(c * $0 * $1, V3.zero, V3(repeating: 1)) }
        }
        let white = mix(p["cream"], V3(1, 0.985, 0.95), 0.7)
        tones = Ink.allCases.map { ink in
            switch ink {
            case .white: return ramp(white, [0.68, 0.85, 1.0, 1.05])
            case .coat: return ramp(mix(p["beige"], p["saddle"], 0.25) * 1.04)
            case .saddle: return ramp(mix(p["saddle"], p["beige"], 0.3))
            case .dark: return ramp(p["tail"] * 1.05, [0.66, 0.88, 1.15, 1.4])
            case .smoke: return ramp(mix(p["tail"], p["face"], 0.33), [0.85, 1.0, 1.12, 1.25])
            case .grey: return ramp(mix(p["face"], p["leg"], 0.5) * 0.98)
            case .stripe: return ramp(mix(p["tail"], p["mask"], 0.25), [0.8, 0.95, 1.1, 1.2])
            case .earInner: return ramp(mix(p["ear"], p["nose"], 0.5))
            case .red: return ramp(V3(0.86, 0.15, 0.17))
            case .black: return ramp(V3(0.16, 0.12, 0.15))
            }
        }
        blue = V3(0.32, 0.68, 0.98)
        pink = simd_min(p["nose"] * 1.08, V3(1, 1, 1))
    }

    // MARK: which ink goes where

    private func ink(_ pr: Prim, _ p: V3, _ n: V3, _ m: Model) -> Ink {
        let q = pr.basis.local(p - pr.a)
        let tuft = noise(V3(q.x * 0.12, q.y * 0.3, q.z * 0.3) + 40) - 0.5
        let len = max(length(pr.b - pr.a), 0.01)
        switch pr.mat {
        case .body:
            let up = n.y + tuft * 0.5
            return up > 0.55 ? .saddle : up > -0.35 ? .coat : .white
        case .chest: return n.y + tuft * 0.5 > 0.8 ? .coat : .white
        case .leg:
            let u = mix(pr.u0, pr.u1, sat(q.x / len))
            if u > 0.84 { return .saddle }
            return u > 0.42 && sin(u * 24 + 0.4) > 0.35 ? .saddle : .coat
        case .paw: return .saddle
        case .tail:
            let u = mix(pr.u0, pr.u1, sat(q.x / len)) + tuft * 0.2
            return u < 0.12 ? .coat : u < 0.3 ? .saddle : .dark
        case .lock:
            // Pale fluff near the body, then dark locks with lighter ends.
            let tip = sat(q.x / len)
            if pr.u0 < 0.2 { return tip > 0.4 ? .white : .coat }
            if pr.u0 < 0.36 { return pr.u1 > 0.5 || tip > 0.6 ? .coat : .saddle }
            return tip > (pr.u1 > 0.5 ? 0.38 : 0.8) ? .smoke : .dark
        case .ear:
            let along = dot(p - pr.a, pr.basis.x) / len
            let across = abs(dot(p - pr.a, pr.basis.y)) / max(5 * (1 - along), 0.4)
            return dot(n, pr.basis.z) > 0.3 && across < 0.62 && along < 0.72 ? .earInner : .stripe
        case .nose: return .white
        case .toyRed: return .red
        case .toyBlack: return .black
        case .head:
            let h = m.headB.local(p - m.headC) / headScale, az = abs(h.z)
            if h.x < -4 { return .coat }
            if h.x > 5.5, h.y < -1.6, az < 5 { return .white }                          // muzzle
            if h.y < -5.5 { return .white }                                             // chin
            if h.y > 3.8, az < 6.6, cos(az * 1.5) > 0.3 { return .stripe }               // forehead "M"
            if az > 6.4, h.x < 5.5, abs(h.y + 0.2 + h.x * 0.25) < 0.9 { return .stripe } // cheek stripe
            return .grey
        }
    }

    // MARK: ray marching

    private struct Hit { var ink: Ink, light: Float, depth: Float }

    func render(_ pose: Pose) -> Bitmap {
        let m = build(pose), U = unitsPerPixel
        let e = rad(9), yaw = rad(pose.viewYaw)
        func toCat(_ v: V3) -> V3 { V3(v.x * cos(yaw) + v.z * sin(yaw), v.y, -v.x * sin(yaw) + v.z * cos(yaw)) }
        let right = toCat(V3(1, 0, 0)), up = toCat(V3(0, cos(e), -sin(e))), fwd = toCat(V3(0, -sin(e), -cos(e)))
        let key = normalize(toCat(V3(-0.35, 0.85, 0.6)))
        let W = cellW * SS

        func scene(_ p: V3, _ list: [Int], fur: Bool) -> (Float, Int) {
            var d: Float = 200, best: Float = 1e9, id = 0, fl: Float = 0
            for i in list {
                let pr = m.prims[i], di = pr.dist(p)
                if di < best { best = di; id = i }
                let h = sat(0.5 + 0.5 * (d - di) / pr.k)
                d = mix(d, di, h) - pr.k * h * (1 - h)
                fl = mix(fl, pr.fluff, h)
            }
            // Fur only shapes the silhouette: a few big tufts, never surface noise.
            if fur, d < 5, fl > 0.6 {
                let pr = m.prims[id], q = pr.basis.local(p - pr.a)
                d -= fl * (noise(V3(q.x * 0.14 + pr.u0 * 6, q.y * 0.3, q.z * 0.3)) * 1.5 - 0.65)
            }
            return (d, id)
        }

        var rows = [[Hit?]](repeating: [], count: cellH)
        rows.withUnsafeMutableBufferPointer { rb in
            nonisolated(unsafe) let rb = rb
            DispatchQueue.concurrentPerform(iterations: cellH) { cy in
                var row = [Hit?](repeating: nil, count: W * SS)
                for cx in 0..<cellW {
                    let mx = (Float(cx) + 0.5 - Float(originX)) * U, my = (Float(cellH - groundY - cy) - 0.5) * U
                    let list = m.prims.indices.filter {
                        let pr = m.prims[$0], c = pr.centre
                        let dx = dot(c, right) - mx, dy = dot(c, up) - my
                        return sqrt(dx * dx + dy * dy) < pr.bound + pr.fluff * 1.2 + pr.k + 3
                    }
                    if list.isEmpty { continue }
                    for j in 0..<SS { for i in 0..<SS {
                        let sx = mx + ((Float(i) + 0.5) / Float(SS) - 0.5) * U, sy = my - ((Float(j) + 0.5) / Float(SS) - 0.5) * U
                        let o = right * sx + up * sy - fwd * 60
                        var t: Float = 0, hit = -1
                        for _ in 0..<90 {
                            let (d, k) = scene(o + fwd * t, list, fur: true)
                            if d < 0.08 { hit = k; break }
                            t += d * 0.8
                            if t > 125 { break }
                        }
                        if hit < 0 { continue }
                        let p = o + fwd * t, h: Float = 0.8
                        func f(_ v: V3) -> Float { scene(p + v, list, fur: false).0 }
                        let n = normalize(V3(f(V3(h, 0, 0)) - f(V3(-h, 0, 0)), f(V3(0, h, 0)) - f(V3(0, -h, 0)), f(V3(0, 0, h)) - f(V3(0, 0, -h))))
                        let ao = sat(0.3 + 0.7 * f(n * 5) / 5)
                        row[(j * cellW + cx) * SS + i] = Hit(ink: ink(m.prims[hit], p, n, m), light: (dot(n, key) * 0.5 + 0.5) * mix(0.72, 1, ao), depth: t)
                    } }
                }
                rb[cy] = row
            }
        }
        return draw(rows, m, right: right, up: up, fwd: fwd)
    }

    // MARK: down to pixels

    private func draw(_ rows: [[Hit?]], _ m: Model, right: V3, up: V3, fwd: V3) -> Bitmap {
        struct Cell { var ink: Ink, tone: Int, depth: Float }
        var g = [Cell?](repeating: nil, count: cellW * cellH)
        func at(_ x: Int, _ y: Int) -> Cell? { x < 0 || y < 0 || x >= cellW || y >= cellH ? nil : g[y * cellW + x] }

        // One ink and one tone per pixel: the majority wins, nothing is blended.
        for y in 0..<cellH { for x in 0..<cellW {
            var votes = [Int](repeating: 0, count: Ink.allCases.count), n = 0, l: Float = 0, z: Float = 0
            for j in 0..<SS { for i in 0..<SS {
                guard let h = rows[y][(j * cellW + x) * SS + i] else { continue }
                votes[h.ink.rawValue] += 1; n += 1; l += h.light; z += h.depth
            } }
            guard n * 2 >= SS * SS else { continue }
            l /= Float(n)
            let k = Ink(rawValue: votes.firstIndex(of: votes.max()!)!)!
            g[y * cellW + x] = Cell(ink: k, tone: l < 0.36 ? 0 : l < 0.58 ? 1 : l < 0.93 ? 2 : 3, depth: z / Float(n))
        } }
        // Remove orphan pixels, the main thing that makes a render look unlike pixel art.
        for _ in 0..<2 {
            let src = g
            for y in 1..<cellH - 1 { for x in 1..<cellW - 1 {
                guard let c = src[y * cellW + x] else { continue }
                let near = [src[y * cellW + x - 1], src[y * cellW + x + 1], src[(y - 1) * cellW + x], src[(y + 1) * cellW + x]].compactMap { $0 }
                if near.isEmpty || (near.count == 1 && c.ink != .smoke && c.ink != .dark) { g[y * cellW + x] = nil; continue }
                if c.ink != .stripe, c.ink != .earInner, !near.contains(where: { $0.ink == c.ink }) { g[y * cellW + x]!.ink = near[0].ink }
                if !near.contains(where: { $0.tone == c.tone }) { g[y * cellW + x]!.tone = near[0].tone }
            } }
        }

        var b = Bitmap(cellW, cellH)
        for y in 0..<cellH { for x in 0..<cellW {
            guard let c = at(x, y) else {
                // Outline sits outside the shape, so thin legs keep their colour.
                if [at(x - 1, y), at(x + 1, y), at(x, y - 1), at(x, y + 1)].contains(where: { $0 != nil }) { b[x, y] = SIMD4(outline, 1) }
                continue
            }
            // Inner line where one part passes in front of another.
            let near = [at(x - 1, y), at(x + 1, y), at(x, y - 1)].compactMap { $0?.depth }.min() ?? c.depth
            b[x, y] = SIMD4(tones[c.ink.rawValue][c.depth - near > 5 ? 0 : c.tone], 1)
        } }

        // The face is placed by hand, pixel by pixel.
        func project(_ v: V3) -> (Int, Int, Bool) {
            let l = m.headB.world(v), p = m.headC + l * headScale
            let x = Int((dot(p, right) / unitsPerPixel + Float(originX)).rounded(.down))
            let y = Int((Float(cellH - groundY) - dot(p, up) / unitsPerPixel).rounded(.down))
            return (x, y, dot(normalize(l), fwd) < -0.22)
        }
        func put(_ x: Int, _ y: Int, _ c: V3) { if at(x, y) != nil { b[x, y] = SIMD4(c, 1) } }
        let ink0 = outline, side = dot(m.headB.x, right)            // > 0: nose points right on screen
        let frontal = dot(m.headB.x, fwd) < -0.8
        for sd: Float in [-1, 1] {
            let (x, y, visible) = project(V3(8, 1.0, 4.6 * sd))
            guard visible else { continue }
            let out = dot(m.headB.z * sd, right) > 0 ? 1 : -1       // away from the nose, on screen
            if m.pose.eye < 0.25 {
                if m.pose.happy { put(x - 1, y, ink0); put(x, y - 1, ink0); put(x + 1, y, ink0) }
                else { put(x - 1, y, ink0); put(x, y, ink0); put(x + 1, y, ink0) }
            } else if frontal {
                put(x, y - 1, ink0); put(x + out, y - 1, ink0)
                put(x, y, ink0); put(x + out, y, blue)
            } else {
                let f = side > 0 ? 1 : -1
                put(x, y - 1, ink0); put(x + f, y - 1, ink0)
                put(x, y, blue); put(x + f, y, ink0)
            }
        }
        let (nx, ny, seen) = project(V3(11.8, -1.7, 0))
        if seen || abs(side) > 0.5 {
            if frontal {
                put(nx, ny, pink); put(nx - 1, ny, pink)
                if m.pose.mouth > 0.5 { put(nx, ny + 2, pink); put(nx - 1, ny + 2, pink) } else { put(nx, ny + 1, tones[Ink.white.rawValue][0]); put(nx - 1, ny + 1, tones[Ink.white.rawValue][0]) }
            } else {
                let f = side > 0 ? 1 : -1
                var x = nx
                while at(x, ny) == nil, abs(x - nx) < 4 { x -= f }   // snap to the tip of the snout
                put(x, ny, pink)
                if m.pose.mouth > 0.5 { put(x - f, ny + 2, pink); put(x - 2 * f, ny + 2, pink) } else { put(x - f, ny + 2, tones[Ink.white.rawValue][0]) }
            }
        }
        return b
    }
}
