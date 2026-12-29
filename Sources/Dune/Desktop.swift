import AppKit
import ApplicationServices
import DuneCore

/// Finds out where the cat can walk. macOS has no public API for the Dock's frame, so:
/// 1. with Accessibility access (optional, from the menu) the exact icon strip is read;
/// 2. otherwise it is estimated from the Dock preferences and the running apps;
/// 3. an auto-hidden Dock counts as shown while the pointer is holding it open.
final class Desktop {
    /// Test mode: use this stand-in when the real Dock is not visible.
    var practiceDock = false
    private(set) var usingPracticeDock = false

    private let prefs = UserDefaults(suiteName: "com.apple.dock")
    private var cached: (screen: CGRect, world: World)?
    private var nextRefresh = 0.0
    private var revealed = false, edgeSince: Double?
    private var estimate = CGSize.zero, nextEstimate = 0.0

    static func screen(at p: CGPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) }
            ?? NSScreen.screens.min { distance($0.frame, p) < distance($1.frame, p) }
    }
    private static func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    func world(at p: CGPoint, now: Double) -> World {
        let screen = Self.screen(at: p), f = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        if let c = cached, c.screen == f, now < nextRefresh { return c.world }
        nextRefresh = now + 0.1
        let v = screen?.visibleFrame ?? f
        var w = World(minX: v.minX, maxX: v.maxX, floor: f.minY)
        w.dock = realDock(f, v, now)
        usingPracticeDock = practiceDock && w.dock == nil
        if usingPracticeDock { w.dock = practiceLedge(f) }
        cached = (f, w)
        return w
    }

    func practiceLedge(_ f: CGRect) -> World.Ledge { .init(minX: f.midX - 210, maxX: f.midX + 210, y: f.minY + 70) }

    private func realDock(_ f: CGRect, _ v: CGRect, _ now: Double) -> World.Ledge? {
        guard (prefs?.string(forKey: "orientation") ?? "bottom") == "bottom" else { return nil }
        if AXIsProcessTrusted() { return exactDock(f) }

        if now > nextEstimate { nextEstimate = now + 3; estimate = estimateSize(prefs) }
        let left = f.midX - estimate.width / 2, right = f.midX + estimate.width / 2
        let inset = v.minY - f.minY
        if inset > 10 { return .init(minX: left, maxX: right, y: v.minY - 4) }

        // Auto-hidden: pushing the pointer against the bottom edge reveals it.
        guard prefs?.bool(forKey: "autohide") == true else { return nil }
        let m = NSEvent.mouseLocation
        let inside = m.x > left - 20 && m.x < right + 20 && NSMouseInRect(m, f, false)
        if revealed {
            revealed = inside && m.y < f.minY + estimate.height + 30
        } else if m.y <= f.minY + 2, m.x >= f.minX, m.x <= f.maxX {
            if edgeSince == nil { edgeSince = now }
            revealed = now - edgeSince! > 0.5
        } else { edgeSince = nil }
        return revealed ? .init(minX: left, maxX: right, y: f.minY + estimate.height) : nil
    }

    private func estimateSize(_ prefs: UserDefaults?) -> CGSize {
        let tile = CGFloat((prefs?.object(forKey: "tilesize") as? NSNumber)?.doubleValue ?? 48)
        func ids(_ key: String) -> Set<String> {
            Set((prefs?.array(forKey: key) ?? []).compactMap {
                (($0 as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
            })
        }
        var apps = ids("persistent-apps").union(["com.apple.finder"])
        if prefs?.object(forKey: "show-recents") as? Bool ?? true { apps.formUnion(ids("recent-apps")) }
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            if let id = a.bundleIdentifier { apps.insert(id) }
        }
        let others = (prefs?.array(forKey: "persistent-others") ?? []).count
        let icons = CGFloat(apps.count + others + 1)          // + Trash
        return CGSize(width: icons * (tile * 1.14) + 40, height: tile + 22)
    }

    private func exactDock(_ f: CGRect) -> World.Ledge? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids) == .success,
              let list = (kids as? [AXUIElement])?.first else { return nil }
        var pv: CFTypeRef?, sv: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &pv) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sv) == .success,
              let pv, let sv else { return nil }
        var o = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &o)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        // Accessibility counts y downwards from the top of the main screen.
        let top = (NSScreen.screens.first?.frame.height ?? 0) - o.y
        guard s.width > 0, o.x + s.width / 2 > f.minX, o.x + s.width / 2 < f.maxX, top > f.minY + 20, top < f.midY else { return nil }
        return .init(minX: o.x, maxX: o.x + s.width, y: top)
    }
}
