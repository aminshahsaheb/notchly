import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut that needs no permission (Carbon's RegisterEventHotKey, which the system
/// delivers to us only for this one key combination; nothing else typed is ever seen).
@MainActor
final class GlobalHotkey {
    static let shared = GlobalHotkey()

    /// Called on the main thread when the shortcut is pressed.
    var onPress: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    private init() {}

    /// Control + Option + Space.
    func registerDefault() {
        register(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
    }

    func register(keyCode: UInt32, modifiers: UInt32) {
        unregister()
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData else { return noErr }
                let me = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { me.onPress?() }
                }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4E54434C), id: 1)      // 'NTCL'
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}
