import Carbon.HIToolbox
import DuneCore

/// System-wide shortcuts, only alive during test mode. Carbon hot keys need no permission.
final class HotKeys {
    static let map: [(CatAction, key: String, code: Int)] = [
        (.look, "1", kVK_ANSI_1), (.sit, "2", kVK_ANSI_2), (.stand, "3", kVK_ANSI_3), (.walk, "4", kVK_ANSI_4),
        (.run, "5", kVK_ANSI_5), (.jump, "6", kVK_ANSI_6), (.sleep, "7", kVK_ANSI_7), (.groom, "8", kVK_ANSI_8),
        (.stretch, "9", kVK_ANSI_9), (.play, "0", kVK_ANSI_0), (.pet, "P", kVK_ANSI_P), (.come, "C", kVK_ANSI_C),
    ]
    static func label(_ a: CatAction) -> String { "⌃⌥" + (map.first { $0.0 == a }?.key ?? "") }

    var onAction: (CatAction) -> Void = { _ in }
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?

    /// Returns the shortcuts another app already owns.
    @discardableResult
    func enable() -> [CatAction] {
        guard handler == nil else { return [] }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<HotKeys>.fromOpaque(me!).takeUnretainedValue().onAction(HotKeys.map[Int(id.id)].0)
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        var taken: [CatAction] = []
        for (i, k) in Self.map.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x44554E45), id: UInt32(i))   // "DUNE"
            if RegisterEventHotKey(UInt32(k.code), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref) != noErr {
                taken.append(k.0)
            }
            refs.append(ref)
        }
        return taken
    }

    func disable() {
        refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }
        refs = []
        if let h = handler { RemoveEventHandler(h) }
        handler = nil
    }
}
