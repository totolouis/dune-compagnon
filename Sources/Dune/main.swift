import AppKit
import ApplicationServices
import DuneCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var companion: Companion!
    private var item: NSStatusItem!
    private var panel: TestPanel?
    private let keys = HotKeys()
    private let sizes: [(String, CGFloat)] = [("Small", 1.5), ("Medium", 2), ("Large", 3), ("Huge", 4)]

    func applicationDidFinishLaunching(_ n: Notification) {
        guard let dir = Sprites.locate(), let sprites = try? Sprites(directory: dir) else {
            let a = NSAlert()
            a.messageText = "Dune cannot find the cat"
            a.informativeText = "The sprite files are missing from the app. Build it again with Scripts/build-app.sh."
            a.runModal()
            return NSApp.terminate(nil)
        }
        let saved = UserDefaults.standard.double(forKey: "pixelSize")
        companion = Companion(sprites: sprites, scale: saved >= 1.5 && saved <= 4 ? saved : 2)
        companion.view.contextMenu = { [unowned self] in makeMenu() }
        keys.onAction = { [unowned self] in companion.perform($0) }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "Dune")
            ?? NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Dune")
        let m = NSMenu()
        m.delegate = self
        item.menu = m

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshots"), i + 1 < args.count {
            setTestMode(true)
            do { try Snapshots.run(companion, into: URL(fileURLWithPath: args[i + 1]), panel: panel!) } catch {
                print("snapshots failed: \(error)"); exit(1)
            }
            exit(0)
        }
        if args.contains("--test") { setTestMode(true) }
    }

    // dune://sleep, dune://walk ... and dune://test to toggle test mode
    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls {
            if u.host == "test" { setTestMode(panel == nil) } else if let a = CatAction(rawValue: u.host ?? "") { companion?.perform(a) }
        }
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let built = makeMenu()
        for i in built.items { built.removeItem(i); menu.addItem(i) }
    }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector, on: Bool = false, to menu: NSMenu? = nil, rep: Any? = nil) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.representedObject = rep
            (menu ?? m).addItem(i)
        }
        for a in CatAction.allCases { add(a.title, #selector(act(_:)), rep: a.rawValue) }
        m.addItem(.separator())
        let size = NSMenu()
        for s in sizes { add(s.0, #selector(resize(_:)), on: companion.brain.scale == s.1, to: size, rep: s.1) }
        let si = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        si.submenu = size
        m.addItem(si)
        add("Test Mode", #selector(toggleTest), on: panel != nil)
        if !AXIsProcessTrusted() { add("Find the Dock Precisely…", #selector(askAccessibility)) }
        add("Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        add("Quit Dune", #selector(quit))
        return m
    }

    @objc private func act(_ i: NSMenuItem) { if let r = i.representedObject as? String, let a = CatAction(rawValue: r) { companion.perform(a) } }
    @objc private func resize(_ i: NSMenuItem) {
        guard let s = i.representedObject as? CGFloat else { return }
        UserDefaults.standard.set(Double(s), forKey: "pixelSize")
        companion.setScale(s)
    }
    @objc private func toggleTest() { setTestMode(panel == nil) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func askAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    @objc private func toggleLogin() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch {
            let a = NSAlert(error: error)
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    // MARK: test mode

    private func setTestMode(_ on: Bool) {
        guard on != (panel != nil) else { return }
        companion.desktop.practiceDock = on
        companion.brain.autonomous = !on
        if on {
            let p = TestPanel(taken: keys.enable())
            p.onAction = { [unowned self] in companion.perform($0) }
            p.onAuto = { [unowned self] in companion.brain.autonomous = $0 }
            p.onClose = { [unowned self] in setTestMode(false) }
            companion.onTick = { [unowned self, weak p] in p?.show(status: companion.statusText) }
            p.orderFrontRegardless()
            panel = p
        } else {
            keys.disable()
            companion.onTick = {}
            let p = panel
            panel = nil
            p?.orderOut(nil)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
