import Foundation
import simd

let cellW = 128, cellH = 104, groundY = 8, originX = 66
let SS = 4

struct Bitmap {
    var w: Int, h: Int
    var px: [SIMD4<Float>]      // straight alpha, top row first
    init(_ w: Int, _ h: Int) { self.w = w; self.h = h; px = Array(repeating: .zero, count: w * h) }
    subscript(_ x: Int, _ y: Int) -> SIMD4<Float> {
        get { x < 0 || y < 0 || x >= w || y >= h ? .zero : px[y * w + x] }
        set { if x >= 0, y >= 0, x < w, y < h { px[y * w + x] = newValue } }
    }
}

struct Renderer {
    let pal: Palette
    let ramp: [V3]
    private var white: V3 { mix(pal["cream"], V3(1, 0.985, 0.96), 0.6) }

    init(_ p: Palette) {
        pal = p
        let white = mix(p["cream"], V3(1, 0.985, 0.96), 0.6)
        // Fixed colour table shared by all frames, so nothing flickers between frames:
        // every coat colour in 7 light levels, shadows leaning cool, lights leaning warm.
        var r: [V3] = []
        for n in ["cream", "beige", "saddle", "stripe", "mask", "face", "tan", "nose", "iris", "tail", "ear", "paw", "leg"] {
            for i in 0..<7 {
                let t = Float(i) / 6, l = mix(0.38, 1.18, t)
                r.append(simd_clamp(p[n] * l * mix(V3(0.93, 0.95, 1.1), V3(1.03, 1.0, 0.95), t), V3.zero, V3(repeating: 1)))
            }
        }
        for i in 0..<6 { r.append(white * mix(0.55, 1.1, Float(i) / 5)) }
        for i in 0..<5 { r.append(V3(0.78, 0.1, 0.12) * mix(0.45, 1.2, Float(i) / 4)) }
        r += [V3(0.99, 0.98, 0.96), V3(0.05, 0.05, 0.08), V3(0.42, 0.60, 0.76), V3(0.62, 0.80, 0.92), V3(0.29, 0.44, 0.6)]
        ramp = r
    }

    // MARK: colour

    private func furColor(_ pr: Prim, _ p: V3, _ n: V3, _ m: Model) -> V3 {
        let q = pr.basis.local(p - pr.a)
        let streak = noise(V3(q.x * 0.16, q.y * 0.75, q.z * 0.75) + 40)
        let blotch = noise(p * 0.13 + 9)
        switch pr.mat {
        case .body:
            let up = n.y + (blotch - 0.5) * 0.7 + (streak - 0.5) * 0.8
            let c = mix(pal["cream"], pal["beige"], step01(-0.6, 0.0, up))
            return mix(c, pal["saddle"], step01(0.0, 0.85, up) * 0.85)
        case .chest:
            return mix(white, pal["beige"], step01(0.45, 1.1, n.y + (streak - 0.5) * 0.6) * 0.7) * mix(0.92, 1.06, streak)
        case .leg:
            let len = max(length(pr.b - pr.a), 0.01)
            let u = mix(pr.u0, pr.u1, sat(q.x / len))
            var c = mix(pal["cream"], pal["leg"], step01(0.1, 0.45, u))
            let band = step01(0.35, 0.8, sin(u * 27 + 0.6 + (streak - 0.5) * 1.2)) * step01(0.3, 0.45, u)
            c = mix(c, pal["mask"], band * 0.95)
            return mix(c, pal["paw"], step01(0.82, 0.93, u) * 0.9)
        case .paw:
            return pal["paw"] * mix(0.82, 1.05, streak)
        case .tail:
            let u = mix(pr.u0, pr.u1, sat(q.x / max(length(pr.b - pr.a), 0.01))) + (streak - 0.5) * 0.25
            let c = mix(pal["beige"], pal["saddle"], step01(0.0, 0.3, u))
            return mix(c, pal["tail"], step01(0.22, 0.62, u)) * mix(0.85, 1.25, streak)
        case .ear:
            let e = p - pr.a, len = length(pr.b - pr.a)
            let along = dot(e, pr.basis.x) / len, across = abs(dot(e, pr.basis.y)) / max(5 * (1 - along), 0.4)
            let front = dot(n, pr.basis.z)
            let inner = step01(0.15, 0.45, front) * (1 - step01(0.5, 0.75, across)) * (1 - step01(0.7, 0.9, along))
            return mix(pal["mask"] * 0.85, mix(pal["ear"], pal["nose"], 0.42), inner)
        case .nose: return pal["nose"] * 1.08
        case .toyRed:
            return noise(p * 0.9) > 0.62 ? V3(0.96, 0.92, 0.88) : V3(0.8, 0.1, 0.12)
        case .toyBlack: return V3(0.08, 0.08, 0.1)
        case .head: return headColor(p, m, streak)
        }
    }

    private func headColor(_ p: V3, _ m: Model, _ streak: Float) -> V3 {
        let h = m.headB.local(p - m.headC) / headScale
        let az = abs(h.z)
        var c = mix(pal["face"], pal["leg"], 0.45)
        // back of the head melts into the pale neck
        c = mix(pal["beige"], c, step01(-6, 0, h.x))
        // dark mask: around and beside the eyes
        let maskD = length(V3(0, (h.y - 0.6) * 0.8, az - 5.5))
        c = mix(c, pal["mask"], (1 - step01(2.5, 6.5, maskD)) * step01(0, 4, h.x) * 0.75)
        // cheek stripes, sweeping back from the eye
        let cheek = step01(0.45, 0.9, sin((h.y + h.x * 0.35) * 1.25 + 0.8)) * step01(6.5, 8, az) * (1 - step01(3, 5, h.y))
        c = mix(c, pal["mask"] * 0.8, cheek * 0.8)
        // forehead "M" stripes
        let st = step01(0.25, 0.75, cos(az * 1.85 + 0.15)) * step01(3.6, 5, h.y) * step01(-5, -1, h.x) * (1 - step01(6.4, 7.4, az))
        c = mix(c, pal["stripe"], st * 0.88)
        // tan nose bridge
        c = mix(c, pal["tan"], (1 - step01(1.2, 2.8, az)) * step01(6, 8, h.x) * (1 - step01(1.5, 3.6, h.y)))
        // pale muzzle and chin
        let muz = step01(7.4, 9, h.x) * (1 - step01(-2.6, -1.4, h.y)) * (1 - step01(4.2, 5.6, az))
        c = mix(c, mix(pal["cream"], V3(1, 1, 1), 0.35), muz)
        if h.y < -5 { c = mix(c, pal["cream"], step01(-5, -6.5, h.y)) }
        // mouth line
        let ml = abs(h.y - (-4.9 + 0.75 * abs(az - 1.7) * (az < 3.4 ? 1 : 0)))
        if h.x > 8.4, az < 3.6, ml < 0.42 { c = pal["stripe"] }
        if h.x > 9, az < 0.38, h.y < -2.6, h.y > -4.6 { c = pal["mask"] }
        if m.pose.mouth > 0, h.x > 7.6 {
            let d = V3(0, (h.y + 5.9) / (0.4 + 1.5 * m.pose.mouth), h.z / 1.7)
            if length(d) < 1 { c = V3(0.55, 0.2, 0.22) }
        }
        // eyes
        if h.x > 3 {
            let ex = az - 4.7, ey = h.y - 1.5 - ex * 0.12
            let o = m.pose.eye
            if o < 0.25 {
                let curve = m.pose.happy ? 0.9 - 0.16 * ex * ex : -0.7 + 0.14 * ex * ex
                if abs(ex) < 2.9, abs(ey - curve) < 0.62 { c = pal["stripe"] * 0.8 }
            } else {
                let rx: Float = 2.75, ry = 2.65 * o
                let d = length(V3(ex / rx, ey / ry, 0))
                if d < 1.32 { c = pal["stripe"] * 0.7 }
                if d < 1 {
                    let g = m.pose.gaze * (h.z > 0 ? 1 : -1)
                    c = ey > 0.9 ? V3(0.29, 0.44, 0.6) : (ey < -0.7 ? V3(0.62, 0.80, 0.92) : V3(0.42, 0.60, 0.76))
                    if length(V3((ex - g) / 1.3, ey / 1.75, 0)) < 1 { c = V3(0.05, 0.05, 0.08) }
                    let hx = (h.z > 0 ? 1 : -1) * ex + 0.9
                    if abs(hx) < 0.75, abs(ey - 1.1 * o) < 0.75 { c = V3(0.99, 0.98, 0.96) }
                }
            }
        }
        return c * mix(0.94, 1.05, streak)
    }

    private func isEye(_ p: V3, _ m: Model) -> Bool {
        let h = m.headB.local(p - m.headC) / headScale
        guard h.x > 3, m.pose.eye >= 0.25 else { return false }
        let ex = abs(h.z) - 4.7, ey = h.y - 1.5 - ex * 0.12
        return length(V3(ex / 2.75, ey / (2.65 * m.pose.eye), 0)) < 1
    }

    // MARK: ray marching

    func render(_ pose: Pose) -> Bitmap {
        let m = build(pose)
        let e = rad(9), yaw = rad(pose.viewYaw)
        func toCat(_ v: V3) -> V3 { V3(v.x * cos(yaw) + v.z * sin(yaw), v.y, -v.x * sin(yaw) + v.z * cos(yaw)) }
        let right = toCat(V3(1, 0, 0)), up = toCat(V3(0, cos(e), -sin(e))), fwd = toCat(V3(0, -sin(e), -cos(e)))
        let key = normalize(toCat(V3(-0.35, 0.85, 0.65))), rim = normalize(toCat(V3(0.7, 0.5, -0.6)))
        let W = cellW * SS, H = cellH * SS
        var hi = [SIMD4<Float>](repeating: .zero, count: W * H)
        var depth = [Float](repeating: .infinity, count: W * H)
        var ids = [Int16](repeating: -1, count: W * H)
        let tile = 16

        func scene(_ p: V3, _ list: [Int]) -> (Float, Int) {
            var d: Float = 200, best: Float = 1e9, id = 0, fl: Float = 0
            for i in list {
                let pr = m.prims[i], di = pr.dist(p)
                if di < best { best = di; id = i }
                let h = sat(0.5 + 0.5 * (d - di) / pr.k)
                d = mix(d, di, h) - pr.k * h * (1 - h)
                fl = mix(fl, pr.fluff, h)
            }
            if d < 5, fl > 0.05 {
                let pr = m.prims[id], q = pr.basis.local(p - pr.a)
                let n = noise(V3(q.x * 0.17 + pr.u0 * 8, q.y * 0.55, q.z * 0.55))
                d -= fl * (n * 1.7 - 0.75)
            }
            return (d, id)
        }

        hi.withUnsafeMutableBufferPointer { hb in depth.withUnsafeMutableBufferPointer { db in ids.withUnsafeMutableBufferPointer { ib in
            nonisolated(unsafe) let hb = hb, db = db, ib = ib
            DispatchQueue.concurrentPerform(iterations: H / tile) { ty in
                for tx in 0..<W / tile {
                    let cx = (Float(tx * tile) + Float(tile) / 2) / Float(SS) - Float(originX)
                    let cy = Float(cellH - groundY) - (Float(ty * tile) + Float(tile) / 2) / Float(SS)
                    let list = m.prims.indices.filter {
                        let pr = m.prims[$0], cc = pr.centre
                        let dx = dot(cc, right) - cx, dy = dot(cc, up) - cy
                        return sqrt(dx * dx + dy * dy) < pr.bound + pr.fluff * 1.2 + pr.k + 4
                    }
                    if list.isEmpty { continue }
                    for y in ty * tile..<(ty + 1) * tile { for x in tx * tile..<(tx + 1) * tile {
                        let sx = (Float(x) + 0.5) / Float(SS) - Float(originX)
                        let sy = Float(cellH - groundY) - (Float(y) + 0.5) / Float(SS)
                        let o = right * sx + up * sy - fwd * 60
                        var t: Float = 0, hit = -1
                        for _ in 0..<90 {
                            let (d, i) = scene(o + fwd * t, list)
                            if d < 0.06 { hit = i; break }
                            t += d * 0.75
                            if t > 125 { break }
                        }
                        if hit < 0 { continue }
                        let p = o + fwd * t
                        let h: Float = 0.45
                        let n = normalize(V3(
                            scene(p + V3(h, 0, 0), list).0 - scene(p - V3(h, 0, 0), list).0,
                            scene(p + V3(0, h, 0), list).0 - scene(p - V3(0, h, 0), list).0,
                            scene(p + V3(0, 0, h), list).0 - scene(p - V3(0, 0, h), list).0))
                        var c = furColor(m.prims[hit], p, n, m)
                        if !(m.prims[hit].mat == .head && isEye(p, m)) {
                            let ao = sat(0.35 + 0.65 * scene(p + n * 5, list).0 / 5)
                            let dif = sat(dot(n, key) * 0.62 + 0.38)
                            let l = 0.40 + 0.72 * dif * mix(0.6, 1, ao) + 0.22 * pow(sat(dot(n, rim)), 2)
                            c = c * l * mix(V3(0.92, 0.94, 1.1), V3(1.02, 1, 0.97), sat(l))
                        }
                        hb[y * W + x] = SIMD4(c, 1); db[y * W + x] = t; ib[y * W + x] = Int16(hit)
                    } }
                }
            }
        } } }
        return pixelate(hi, depth, m, right: right, up: up, fwd: fwd)
    }

    // MARK: down to sprite pixels

    private func nearest(_ c: V3) -> V3 {
        var best = ramp[0], bd = Float.infinity
        for r in ramp { let d = r - c, w = (d * d * V3(0.9, 1.4, 0.7)).sum(); if w < bd { bd = w; best = r } }
        return best
    }

    private func pixelate(_ hi: [SIMD4<Float>], _ depth: [Float], _ m: Model, right: V3, up: V3, fwd: V3) -> Bitmap {
        var b = Bitmap(cellW, cellH)
        var z = [Float](repeating: .infinity, count: cellW * cellH)
        let bayer: [Float] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        for y in 0..<cellH { for x in 0..<cellW {
            var s = V3.zero, n: Float = 0, zz: Float = 0
            for j in 0..<SS { for i in 0..<SS {
                let k = (y * SS + j) * cellW * SS + x * SS + i
                if hi[k].w > 0 { s += V3(hi[k].x, hi[k].y, hi[k].z); n += 1; zz += depth[k] }
            } }
            guard n >= Float(SS * SS) * 0.45 else { continue }
            let c = s / n + (bayer[(y & 3) * 4 + (x & 3)] / 16 - 0.47) * 0.035
            b[x, y] = SIMD4(nearest(c), 1); z[y * cellW + x] = zz / n
        } }
        // Selective outline: silhouette and depth edges get darker versions of their own colour.
        let src = b
        for y in 0..<cellH { for x in 0..<cellW where src[x, y].w > 0 {
            var f: Float = 1
            if src[x - 1, y].w == 0 || src[x + 1, y].w == 0 || src[x, y + 1].w == 0 { f = 0.6 }
            else if src[x, y - 1].w == 0 { f = 0.78 }
            else {
                let zc = z[y * cellW + x]
                let zn = min(z[y * cellW + x - 1], z[y * cellW + x + 1], z[(y - 1) * cellW + x])
                if zc - zn > 4.5 { f = 0.72 }
            }
            if f < 1 { let c = src[x, y]; b[x, y] = SIMD4(V3(c.x, c.y, c.z) * f * V3(0.98, 0.95, 1.02), 1) }
        } }
        // Whiskers: one-pixel translucent lines.
        for sd: Float in [-1, 1] { for (k, dy) in [Float(1.6), -0.2, -2.2].enumerated() {
            let a = m.headC + m.headB.world(V3(9.4, -3.2 - Float(k) * 0.7, 3.6 * sd) * headScale)
            let e = m.headC + m.headB.world(V3(7.5, -3.2 + dy * 2.2 - Float(k), 16.5 * sd) * headScale)
            let steps = 40
            var last = (-1, -1)
            for i in 0...steps {
                let t = Float(i) / Float(steps), p = mix(a, e, t) - V3(0, 2.2 * t * t, 0)
                let x = Int((dot(p, right) + Float(originX)).rounded(.down))
                let y = Int((Float(cellH - groundY) - dot(p, up)).rounded(.down))
                if (x, y) == last || x < 0 || y < 0 || x >= cellW || y >= cellH { continue }
                last = (x, y)
                if dot(p, fwd) + 60 > z[y * cellW + x] + 1 { continue }
                let c = b[x, y], al = mix(0.75, 0.35, t)
                b[x, y] = c.w > 0 ? SIMD4(mix(V3(c.x, c.y, c.z), V3(1, 1, 1), al * 0.7), 1) : SIMD4(1, 1, 1, al)
            }
        } }
        return b
    }
}
