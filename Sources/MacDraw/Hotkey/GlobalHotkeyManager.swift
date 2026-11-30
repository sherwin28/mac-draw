import AppKit
import Carbon.HIToolbox

/// Registers a system-wide hotkey using Carbon's `RegisterEventHotKey`.
///
/// Carbon hotkeys are used rather than `NSEvent.addGlobalMonitorForEvents`
/// because the latter only observes events and cannot consume them, which
/// means the hotkey would also fire in the app the user is working in.
final class GlobalHotkeyManager {

    struct HotKey: Equatable {
        let keyCode: UInt32
        let modifiers: UInt32

        /// Human-readable description, e.g. "⌘1".
        var displayString: String {
            var result = ""
            if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
            if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
            if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
            if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
            result += GlobalHotkeyManager.keyName(for: keyCode)
            return result
        }

        /// Whether this hotkey uses the Command modifier.
        var usesCommand: Bool { modifiers & UInt32(cmdKey) != 0 }

        /// Whether this hotkey uses the Shift modifier.
        var usesShift: Bool { modifiers & UInt32(shiftKey) != 0 }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var callback: (() -> Void)?

    /// The hotkey used to toggle annotation mode: ⌘1 (Command + 1).
    ///
    /// Keycode 18 is the "1" key on the main keyboard row (83 is the
    /// numeric keypad "1"; either works with Carbon hotkeys).
    static let defaultHotKey = HotKey(keyCode: 18, modifiers: UInt32(cmdKey))

    /// Maps a virtual keycode to the character it produces, for display.
    static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        case 37: return "←"
        case 38: return "→"
        case 39: return "↓"
        case 40: return "↑"
        default: return "键\(keyCode)"
        }
    }

    func register(hotKey: HotKey = GlobalHotkeyManager.defaultHotKey, action: @escaping () -> Void) -> Bool {
        unregister()
        callback = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }

                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData!).takeUnretainedValue()
                manager.callback?()
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )

        guard installStatus == noErr else {
            NSLog("MacDraw: failed to install event handler (\(installStatus))")
            return false
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: 1)
        let registerStatus = RegisterEventHotKey(
            hotKey.keyCode,
            hotKey.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard registerStatus == noErr else {
            NSLog("MacDraw: failed to register hotkey (\(registerStatus))")
            unregister()
            return false
        }

        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
        callback = nil
    }

    deinit {
        unregister()
    }

    /// Four-character signature identifying this application.
    private static let signature: OSType = {
        let chars = Array("MacD".utf8)
        return (OSType(chars[0]) << 24) | (OSType(chars[1]) << 16) | (OSType(chars[2]) << 8) | OSType(chars[3])
    }()
}
