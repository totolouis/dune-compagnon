import AppKit
import DuneCore

/// Floating panel with a button per action and a live status line.
final class TestPanel: NSPanel, NSWindowDelegate {
    var onAction: (CatAction) -> Void = { _ in }
    var onAuto: (Bool) -> Void = { _ in }
    var onClose: () -> Void = {}
    private let status = NSTextField(labelWithString: "")
    private let auto = NSButton(checkboxWithTitle: "Let the cat decide", target: nil, action: nil)

    init(taken: [CatAction]) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400),
                   styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Dune: test mode"
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        delegate = self
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        for (i, k) in HotKeys.map.enumerated() {
            let b = NSButton(title: k.0.title, target: self, action: #selector(tap(_:)))
            b.tag = i
            b.bezelStyle = .rounded
            b.widthAnchor.constraint(equalToConstant: 190).isActive = true
            let l = NSTextField(labelWithString: taken.contains(k.0) ? "in use" : HotKeys.label(k.0))
            l.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            l.textColor = .secondaryLabelColor
            let row = NSStackView(views: [b, l])
            row.spacing = 12
            stack.addArrangedSubview(row)
        }
        auto.target = self
        auto.action = #selector(toggleAuto)
        stack.addArrangedSubview(auto)
        status.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        status.maximumNumberOfLines = 3
        stack.addArrangedSubview(status)
        contentView = stack
        show(status: "\n\n")
        setContentSize(CGSize(width: 290, height: stack.fittingSize.height))
        if let v = NSScreen.main?.visibleFrame { setFrameTopLeftPoint(CGPoint(x: v.maxX - 310, y: v.maxY - 20)) }
    }

    func show(status s: String) { if status.stringValue != s { status.stringValue = s } }
    @objc private func tap(_ b: NSButton) { onAction(HotKeys.map[b.tag].0) }
    @objc private func toggleAuto() { onAuto(auto.state == .on) }
    func windowWillClose(_ notification: Notification) { onClose() }
}

/// Stand-in for a hidden Dock, so the jump can be tested any time.
final class PracticeDock: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = Shelf()
    }
    private final class Shelf: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let r = bounds.insetBy(dx: 1, dy: 1), p = NSBezierPath(roundedRect: r, xRadius: 18, yRadius: 18)
            NSColor(white: 0.92, alpha: 0.55).setFill(); p.fill()
            NSColor(white: 1, alpha: 0.6).setStroke(); p.stroke()
            let s = "practice Dock (test mode)" as NSString
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor(white: 0.2, alpha: 0.8)]
            let z = s.size(withAttributes: a)
            s.draw(at: CGPoint(x: bounds.midX - z.width / 2, y: bounds.midY - z.height / 2), withAttributes: a)
        }
    }
}
