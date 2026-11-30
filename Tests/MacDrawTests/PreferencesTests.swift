import AppKit
import CoreGraphics
import Testing
import Carbon.HIToolbox
@testable import MacDrawCore

@Suite("Preferences")
struct PreferencesTests {

    /// A scratch UserDefaults suite so tests never touch real preferences.
    private func makeDefaults() -> UserDefaults {
        let suite = "MacDrawTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @MainActor
    @Test("default bindings are applied on first run")
    func defaultsApplied() {
        let prefs = AppPreferences(defaults: makeDefaults())

        #expect(prefs.binding(for: .toggleAnnotationMode)?.keyCode == 18)
        #expect(prefs.binding(for: .colorRed)?.keyCode == 15)     // R
        #expect(prefs.binding(for: .colorGreen)?.keyCode == 5)   // G
        #expect(prefs.binding(for: .colorBlue)?.keyCode == 11)   // B
        #expect(prefs.binding(for: .colorYellow)?.keyCode == 16) // Y
        #expect(prefs.binding(for: .colorOrange)?.keyCode == 31) // O
        #expect(prefs.binding(for: .colorPink)?.keyCode == 35)   // P
        #expect(prefs.binding(for: .boardWhite)?.keyCode == 13)  // W
        #expect(prefs.binding(for: .boardBlack)?.keyCode == 40)  // K
        #expect(prefs.binding(for: .undo)?.keyCode == 6)         // Z
        #expect(prefs.binding(for: .clearAll)?.keyCode == 14)    // E
    }

    @MainActor
    @Test("shape modifiers match ZoomIt")
    func shapeModifiers() {
        let prefs = AppPreferences(defaults: makeDefaults())

        let line = prefs.binding(for: .shapeLine)
        #expect(line?.keyCode == 42)                                   // backslash
        #expect(line?.modifiers == UInt32(shiftKey))

        let rect = prefs.binding(for: .shapeRectangle)
        #expect(rect?.keyCode == 42)
        #expect(rect?.modifiers == UInt32(controlKey))

        let ellipse = prefs.binding(for: .shapeEllipse)
        #expect(ellipse?.keyCode == 48)                                 // Tab

        let arrow = prefs.binding(for: .shapeArrow)
        #expect(arrow?.keyCode == 42)
        #expect(arrow?.modifiers == UInt32(controlKey | shiftKey))
    }

    @MainActor
    @Test("bindings persist across instances")
    func persistenceRoundTrip() {
        let defaults = makeDefaults()

        let first = AppPreferences(defaults: defaults)
        first.setBinding(KeyBinding(keyCode: 99, modifiers: UInt32(cmdKey | shiftKey)), for: .toggleAnnotationMode)

        let second = AppPreferences(defaults: defaults)
        #expect(second.binding(for: .toggleAnnotationMode)?.keyCode == 99)
        #expect(second.binding(for: .toggleAnnotationMode)?.modifiers == UInt32(cmdKey | shiftKey))
    }

    @MainActor
    @Test("launchAtLogin persists")
    func launchAtLoginPersists() {
        let defaults = makeDefaults()

        let first = AppPreferences(defaults: defaults)
        first.launchAtLogin = true

        let second = AppPreferences(defaults: defaults)
        #expect(second.launchAtLogin)
    }

    @MainActor
    @Test("bindings are matched back to their action")
    func matchingFindsAction() {
        let prefs = AppPreferences(defaults: makeDefaults())

        let binding = KeyBinding(keyCode: 15, modifiers: 0)   // R
        #expect(prefs.action(matching: binding) == .colorRed)

        let undoBinding = KeyBinding(keyCode: 6, modifiers: UInt32(controlKey))  // ⌃Z
        #expect(prefs.action(matching: undoBinding) == .undo)
    }

    @MainActor
    @Test("Escape is bound to exiting annotation mode")
    func escapeExitsAnnotationMode() {
        let prefs = AppPreferences(defaults: makeDefaults())

        let escape = prefs.binding(for: .exitAnnotationMode)
        #expect(escape?.keyCode == 53)
        #expect(escape?.modifiers == 0)

        #expect(prefs.action(matching: KeyBinding(keyCode: 53, modifiers: 0)) == .exitAnnotationMode)
    }

    @MainActor
    @Test("a modified Escape does not exit annotation mode")
    func modifiedEscapeDoesNotExit() {
        let prefs = AppPreferences(defaults: makeDefaults())

        #expect(prefs.action(matching: KeyBinding(keyCode: 53, modifiers: UInt32(cmdKey))) != .exitAnnotationMode)
        #expect(prefs.action(matching: KeyBinding(keyCode: 53, modifiers: UInt32(shiftKey))) != .exitAnnotationMode)
    }

    @MainActor
    @Test("Escape does not collide with the other default bindings")
    func escapeHasNoCollision() {
        let prefs = AppPreferences(defaults: makeDefaults())

        let escape = prefs.binding(for: .exitAnnotationMode)!
        #expect(prefs.conflict(for: escape, excluding: .exitAnnotationMode) == nil)
    }

    @MainActor
    @Test("an unbound key matches nothing")
    func unknownKeyMatchesNothing() {
        let prefs = AppPreferences(defaults: makeDefaults())
        let binding = KeyBinding(keyCode: 111, modifiers: UInt32(cmdKey | optionKey))
        #expect(prefs.action(matching: binding) == nil)
    }

    @MainActor
    @Test("a custom binding overrides the default")
    func customBindingOverrides() {
        let prefs = AppPreferences(defaults: makeDefaults())
        prefs.setBinding(KeyBinding(keyCode: 15, modifiers: UInt32(cmdKey | shiftKey)), for: .colorRed)

        #expect(prefs.action(matching: KeyBinding(keyCode: 15, modifiers: UInt32(cmdKey | shiftKey))) == .colorRed)
        // The old plain-R binding no longer maps to the red colour.
        #expect(prefs.action(matching: KeyBinding(keyCode: 15, modifiers: 0)) != .colorRed)
    }

    @MainActor
    @Test("duplicate bindings are detected")
    func conflictDetection() {
        let prefs = AppPreferences(defaults: makeDefaults())
        let binding = KeyBinding(keyCode: 15, modifiers: 0)   // R

        #expect(prefs.conflict(for: binding, excluding: .colorRed) == nil)
        #expect(prefs.conflict(for: binding, excluding: .colorGreen) == .colorRed)
    }

    @MainActor
    @Test("resetToDefaults restores every binding")
    func resetRestoresDefaults() {
        let prefs = AppPreferences(defaults: makeDefaults())
        prefs.setBinding(KeyBinding(keyCode: 99, modifiers: 0), for: .colorRed)
        prefs.setBinding(KeyBinding(keyCode: 98, modifiers: 0), for: .undo)

        prefs.resetToDefaults()

        #expect(prefs.binding(for: .colorRed)?.keyCode == 15)
        #expect(prefs.binding(for: .undo)?.keyCode == 6)
    }

    @MainActor
    @Test("no two default bindings use the same key combination")
    func defaultBindingsAreUnique() {
        let prefs = AppPreferences(defaults: makeDefaults())

        // The shape shortcuts all share key code 42 and are told apart by
        // their modifiers only. A collision would make the lookup pick a
        // random action, because the bindings live in a dictionary whose
        // iteration order is not stable.
        let relevant = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        var owners: [String: ShortcutAction] = [:]

        for action in ShortcutAction.allCases {
            guard let binding = prefs.binding(for: action) else { continue }
            let key = "\(binding.keyCode)/\(binding.modifiers & relevant)"
            #expect(owners[key] == nil, "\(action.rawValue) collides with \(owners[key]?.rawValue ?? "-")")
            owners[key] = action
        }

        #expect(owners.count == ShortcutAction.allCases.count)
    }

    @Test("display strings render the modifiers in the right order")
    func displayStrings() {
        #expect(KeyBinding(keyCode: 18, modifiers: UInt32(cmdKey)).displayString == "⌘1")
        #expect(KeyBinding(keyCode: 6, modifiers: UInt32(controlKey)).displayString == "⌃Z")
        #expect(KeyBinding(keyCode: 42, modifiers: UInt32(shiftKey)).displayString == "⇧\\")
        #expect(KeyBinding(keyCode: 42, modifiers: UInt32(controlKey | shiftKey)).displayString == "⌃⇧\\")
    }

    @Test("keycode to character mapping is correct for the shortcut keys")
    func characterMapping() {
        #expect(KeyBinding.characterForKeyCode(15) == "R")
        #expect(KeyBinding.characterForKeyCode(5) == "G")
        #expect(KeyBinding.characterForKeyCode(11) == "B")
        #expect(KeyBinding.characterForKeyCode(16) == "Y")
        #expect(KeyBinding.characterForKeyCode(31) == "O")
        #expect(KeyBinding.characterForKeyCode(35) == "P")
        #expect(KeyBinding.characterForKeyCode(13) == "W")
        #expect(KeyBinding.characterForKeyCode(40) == "K")
        #expect(KeyBinding.characterForKeyCode(14) == "E")
        #expect(KeyBinding.characterForKeyCode(2) == "D")
        #expect(KeyBinding.characterForKeyCode(7) == "X")
        #expect(KeyBinding.characterForKeyCode(17) == "T")
        #expect(KeyBinding.characterForKeyCode(48) == "Tab")
    }
}

@Suite("Tools and colours")
struct ToolsAndColoursTests {

    @Test("the line tool is a shape, not a freehand stroke")
    func lineIsShape() {
        #expect(ToolKind.line.isShape)
        #expect(!ToolKind.line.isFreehand)
    }

    @Test("the palette contains every colour reachable by a shortcut")
    func paletteHasShortcutColours() {
        let ids = Set(InkColor.palette.map(\.id))
        for required in ["red", "green", "blue", "yellow", "orange", "pink"] {
            #expect(ids.contains(required), "missing colour: \(required)")
        }
    }
}


@Suite("Session defaults")
struct SessionDefaultsTests {

    @MainActor
    @Test("the pen defaults to red")
    func defaultColorIsRed() {
        let settings = ToolSettings()
        #expect(settings.color.id == "red")
        #expect(settings.tool == .pen)
    }

    @MainActor
    @Test("the board defaults to no background")
    func defaultBoardIsNone() {
        let settings = ToolSettings()
        #expect(settings.boardStyle == .none)
    }

    @MainActor
    @Test("the board style can be changed within a session")
    func boardCanChange() {
        let settings = ToolSettings()
        settings.boardStyle = .white
        #expect(settings.boardStyle == .white)
        settings.boardStyle = .black
        #expect(settings.boardStyle == .black)
        settings.boardStyle = .none
        #expect(settings.boardStyle == .none)
    }
}
