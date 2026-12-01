import AppKit
import MacDrawCore

/// Translates in-app key presses into annotation actions.
///
/// ZoomIt-style shortcuts only fire while the annotation overlay is active,
/// so they are handled here rather than through the global Carbon hotkey.
@MainActor
final class ShortcutHandler {

    private let preferences: AppPreferences
    private let settings: ToolSettings
    private let document: AnnotationDocument

    /// Called when the user asks to exit annotation mode.
    var onExit: (() -> Void)?
    /// Called when the user asks to save the annotations.
    var onSave: (() -> Void)?
    /// Called when the user asks to show or hide the floating toolbar.
    var onToggleToolbar: (() -> Void)?

    init(
        preferences: AppPreferences,
        settings: ToolSettings,
        document: AnnotationDocument
    ) {
        self.preferences = preferences
        self.settings = settings
        self.document = document
    }

    /// Handles a key-down event. Returns true when the event was consumed.
    func handle(keyDown event: NSEvent) -> Bool {
        let binding = KeyBinding(event: event)

        // Ctrl+scroll is handled separately, in the scroll handler.
        guard let action = preferences.action(matching: binding) else { return false }

        perform(action)
        return true
    }

    /// Executes an action.
    func perform(_ action: ShortcutAction) {
        switch action {
        case .toggleAnnotationMode, .exitAnnotationMode:
            onExit?()

        case .toggleToolbar:
            onToggleToolbar?()

        case .toolPen:
            settings.tool = .pen
        case .toolHighlighter:
            settings.tool = .highlighter
        case .toolEraser:
            settings.tool = .eraser
        case .toolText:
            settings.tool = .text

        case .shapeLine:
            settings.tool = .line
        case .shapeRectangle:
            settings.tool = .rectangle
        case .shapeEllipse:
            settings.tool = .ellipse
        case .shapeArrow:
            settings.tool = .arrow

        case .colorRed:
            selectColor(id: "red")
        case .colorGreen:
            selectColor(id: "green")
        case .colorBlue:
            selectColor(id: "blue")
        case .colorYellow:
            selectColor(id: "yellow")
        case .colorOrange:
            selectColor(id: "orange")
        case .colorPink:
            selectColor(id: "pink")

        case .boardWhite:
            settings.boardStyle = .white
        case .boardBlack:
            settings.boardStyle = .black

        case .undo:
            document.undo()
        case .clearAll:
            document.clearAll()
        }
    }

    private func selectColor(id: String) {
        if let match = InkColor.palette.first(where: { $0.id == id }) {
            settings.color = match
        }
    }

    /// Adjusts the pen width, used by Ctrl+scroll.
    func adjustLineWidth(by delta: Double) {
        let newValue = (settings.lineWidth + delta).rounded()
        settings.lineWidth = min(20, max(1, newValue))
    }
}
