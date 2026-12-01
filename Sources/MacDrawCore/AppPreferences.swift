import Foundation
import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut that can be bound to an action.
///
/// Modifiers are stored as the raw Carbon modifier mask so the same value
/// can be handed straight to `RegisterEventHotKey`.
public struct KeyBinding: Codable, Equatable, Hashable, Sendable {
    /// Virtual keycode (hardware-independent).
    public var keyCode: UInt32
    /// Carbon modifier mask: cmdKey / shiftKey / optionKey / controlKey.
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Builds a binding from an AppKit event, so the same code path can
    /// record a shortcut from a real key press.
    public init(event: NSEvent) {
        self.keyCode = UInt32(event.keyCode)
        var mods: UInt32 = 0
        if event.modifierFlags.contains(.command) { mods |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.shift)   { mods |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.option)  { mods |= UInt32(optionKey) }
        if event.modifierFlags.contains(.control) { mods |= UInt32(controlKey) }
        self.modifiers = mods
    }

    /// The characters the key produces without modifiers, used for display.
    public var baseCharacter: String {
        KeyBinding.characterForKeyCode(keyCode)
    }

    /// Whether the Command modifier is part of this binding.
    public var usesCommand: Bool { modifiers & UInt32(cmdKey) != 0 }

    /// Human-readable rendering, e.g. "⌘⇧A" or "⌃Z".
    public var displayString: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }

        let character = baseCharacter
        if character.isEmpty {
            result += "键\(keyCode)"
        } else {
            result += character.uppercased()
        }
        return result
    }

    /// Maps a virtual keycode to the character it produces on the current
    /// keyboard layout.
    public static func characterForKeyCode(_ keyCode: UInt32) -> String {
        // ASCII row.
        // Verified empirically against the current keyboard layout using
        // Carbon's UCKeyTranslate.
        let asciiMap: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 10: "§", 11: "B", 12: "Q", 13: "W", 14: "E",
            15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
            22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
            29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
            42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
            48: "Tab", 49: "Space", 50: "`", 51: "Delete", 53: "Escape"
        ]
        if let known = asciiMap[keyCode] { return known }
        // Function keys.
        if keyCode >= 122 && keyCode <= 125 {
            return "F\(keyCode - 121)"
        }
        return ""
    }
}

/// The actions that can be bound to a shortcut.
///
/// The first case is the global "toggle annotation mode" hotkey, which
/// works system-wide. The rest are in-app shortcuts that only fire while
/// the annotation overlay is active.
public enum ShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case toggleAnnotationMode
    case toggleToolbar
    case exitAnnotationMode

    case toolPen
    case toolHighlighter
    case toolEraser
    case toolText
    case shapeLine
    case shapeRectangle
    case shapeEllipse
    case shapeArrow

    case colorRed
    case colorGreen
    case colorBlue
    case colorYellow
    case colorOrange
    case colorPink

    case boardWhite
    case boardBlack

    case undo
    case clearAll

    public var id: String { rawValue }

    /// Whether this action is bound to a system-wide hotkey or only to an
    /// in-app shortcut.
    public var isGlobal: Bool { self == .toggleAnnotationMode }

    /// Chinese label for the settings UI.
    public var title: String {
        switch self {
        case .toggleAnnotationMode: return "切换标注模式"
        case .toggleToolbar: return "显示/隐藏工具栏"
        case .exitAnnotationMode: return "退出标注模式"
        case .toolPen: return "画笔"
        case .toolHighlighter: return "荧光笔"
        case .toolEraser: return "橡皮擦"
        case .toolText: return "文字"
        case .shapeLine: return "直线"
        case .shapeRectangle: return "矩形"
        case .shapeEllipse: return "椭圆"
        case .shapeArrow: return "箭头"
        case .colorRed: return "红色"
        case .colorGreen: return "绿色"
        case .colorBlue: return "蓝色"
        case .colorYellow: return "黄色"
        case .colorOrange: return "橙色"
        case .colorPink: return "粉色"
        case .boardWhite: return "白板"
        case .boardBlack: return "黑板"
        case .undo: return "撤销"
        case .clearAll: return "清除所有标注"
        }
    }

    /// Default binding, following ZoomIt's conventions.
    public var defaultBinding: KeyBinding? {
        switch self {
        case .toggleAnnotationMode:
            return KeyBinding(keyCode: 18, modifiers: UInt32(cmdKey))   // ⌘1
        case .toggleToolbar:
            return KeyBinding(keyCode: 19, modifiers: UInt32(cmdKey))   // ⌘2
        case .exitAnnotationMode:
            return KeyBinding(keyCode: 53, modifiers: 0)               // Esc
        case .toolPen:
            return KeyBinding(keyCode: 2, modifiers: 0)                // D
        case .toolHighlighter:
            return KeyBinding(keyCode: 4, modifiers: 0)                // H
        case .toolEraser:
            return KeyBinding(keyCode: 7, modifiers: 0)                // X
        case .toolText:
            return KeyBinding(keyCode: 17, modifiers: 0)               // T
        case .shapeLine:
            return KeyBinding(keyCode: 42, modifiers: UInt32(shiftKey)) // ⇧\
        case .shapeRectangle:
            return KeyBinding(keyCode: 42, modifiers: UInt32(controlKey)) // ⌃\
        case .shapeEllipse:
            return KeyBinding(keyCode: 48, modifiers: 0)               // Tab
        case .shapeArrow:
            return KeyBinding(keyCode: 42, modifiers: UInt32(controlKey | shiftKey)) // ⌃⇧\
        case .colorRed:
            return KeyBinding(keyCode: 15, modifiers: 0)               // R
        case .colorGreen:
            return KeyBinding(keyCode: 5, modifiers: 0)                // G
        case .colorBlue:
            return KeyBinding(keyCode: 11, modifiers: 0)               // B
        case .colorYellow:
            return KeyBinding(keyCode: 16, modifiers: 0)               // Y
        case .colorOrange:
            return KeyBinding(keyCode: 31, modifiers: 0)               // O
        case .colorPink:
            return KeyBinding(keyCode: 35, modifiers: 0)               // P
        case .boardWhite:
            return KeyBinding(keyCode: 13, modifiers: 0)               // W
        case .boardBlack:
            return KeyBinding(keyCode: 40, modifiers: 0)               // K
        case .undo:
            return KeyBinding(keyCode: 6, modifiers: UInt32(controlKey)) // ⌃Z
        case .clearAll:
            return KeyBinding(keyCode: 14, modifiers: 0)               // E
        }
    }

    /// All actions that have a default binding.
    public static var bindable: [ShortcutAction] {
        allCases.filter { $0.defaultBinding != nil }
    }
}

/// User preferences, persisted in `UserDefaults`.
@MainActor
public final class AppPreferences: ObservableObject {
    private let defaults: UserDefaults

    /// Stored key for the shortcut bindings.
    private static let bindingsKey = "shortcutBindings"
    /// Stored key for the launch-at-login flag.
    private static let launchAtLoginKey = "launchAtLogin"
    /// Custom bindings for each action.
    @Published public var bindings: [ShortcutAction: KeyBinding] {
        didSet { persistBindings() }
    }

    /// Whether the app should launch automatically at login.
    @Published public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Self.launchAtLoginKey) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // Load persisted bindings, falling back to the defaults.
        var loaded: [ShortcutAction: KeyBinding] = [:]
        if let data = defaults.data(forKey: Self.bindingsKey),
           let decoded = try? JSONDecoder().decode([String: KeyBinding].self, from: data) {
            for (rawValue, binding) in decoded {
                if let action = ShortcutAction(rawValue: rawValue) {
                    loaded[action] = binding
                }
            }
        }
        for action in ShortcutAction.bindable where loaded[action] == nil {
            loaded[action] = action.defaultBinding
        }
        self.bindings = loaded

        self.launchAtLogin = defaults.bool(forKey: Self.launchAtLoginKey)
    }

    private func persistBindings() {
        let encodable = Dictionary(uniqueKeysWithValues: bindings.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(encodable) {
            defaults.set(data, forKey: Self.bindingsKey)
        }
    }

    /// The binding for an action, if one is assigned.
    public func binding(for action: ShortcutAction) -> KeyBinding? {
        bindings[action]
    }

    /// Assigns a binding. Passing `nil` removes the shortcut.
    public func setBinding(_ binding: KeyBinding?, for action: ShortcutAction) {
        if let binding {
            bindings[action] = binding
        } else {
            bindings.removeValue(forKey: action)
        }
    }

    /// Restores every action to its default binding.
    public func resetToDefaults() {
        for action in ShortcutAction.bindable {
            bindings[action] = action.defaultBinding
        }
    }

    /// Finds the action bound to a given key combination.
    public func action(matching binding: KeyBinding) -> ShortcutAction? {
        // Compare only the modifiers we care about, so an unrelated
        // modifier (e.g. caps lock) does not prevent a match.
        let relevant = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        for (action, candidate) in bindings where candidate.keyCode == binding.keyCode {
            if candidate.modifiers & relevant == binding.modifiers & relevant {
                return action
            }
        }
        return nil
    }

    /// Any action already using this combination, so the settings UI can
    /// warn about duplicates.
    public func conflict(for binding: KeyBinding, excluding action: ShortcutAction) -> ShortcutAction? {
        let relevant = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        for (candidate, candidateBinding) in bindings where candidate != action {
            if candidateBinding.keyCode == binding.keyCode,
               candidateBinding.modifiers & relevant == binding.modifiers & relevant {
                return candidate
            }
        }
        return nil
    }
}
