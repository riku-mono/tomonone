import AppKit
import Carbon.HIToolbox

/// One system-wide shortcut. Carbon is still the only way that needs no accessibility permission.
final class GlobalHotKey {
    var action: () -> Void = {}
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Returns false when macOS refuses the combination.
    @discardableResult func set(_ key: HotKey?) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let key else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return noErr }
                let me = Unmanaged<GlobalHotKey>.fromOpaque(context)
                MainActor.assumeIsolated { me.takeUnretainedValue().action() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        return RegisterEventHotKey(key.keyCode, key.modifiers, EventHotKeyID(signature: 0x54_4D_4E_4E, id: 1), GetApplicationEventTarget(), 0, &reference) == noErr
    }
}

extension HotKey {
    /// nil unless the event has Command, Control or Option, so plain typing cannot trigger it.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard !flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        var carbon = 0, label = ""
        if flags.contains(.control) { carbon |= controlKey; label += "⌃" }
        if flags.contains(.option) { carbon |= optionKey; label += "⌥" }
        if flags.contains(.shift) { carbon |= shiftKey; label += "⇧" }
        if flags.contains(.command) { carbon |= cmdKey; label += "⌘" }
        let key = event.keyCode == 49 ? "Space" : (event.characters(byApplyingModifiers: []) ?? "").uppercased()
        guard let first = key.unicodeScalars.first, first.value > 32, !(0xF700...0xF8FF).contains(first.value) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(carbon), label: label + key)
    }
}
