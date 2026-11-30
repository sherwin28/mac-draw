import SwiftUI
import AppKit

/// The set of drawing tools available in annotation mode.
public enum ToolKind: String, CaseIterable, Identifiable, Sendable {
    case pen
    case highlighter
    case eraser
    case line
    case arrow
    case rectangle
    case ellipse
    case text

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pen: return "画笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        case .line: return "直线"
        case .arrow: return "箭头"
        case .rectangle: return "矩形"
        case .ellipse: return "椭圆"
        case .text: return "文字"
        }
    }

    public var symbolName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        }
    }

    /// Tools that produce a freehand stroke.
    public var isFreehand: Bool {
        self == .pen || self == .highlighter || self == .eraser
    }

    /// Tools that produce a shape anchored at a drag start/end point.
    public var isShape: Bool {
        self == .line || self == .arrow || self == .rectangle || self == .ellipse
    }
}

/// The board (background) shown behind annotations.
public enum BoardStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case white
    case black

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "无"
        case .white: return "白板"
        case .black: return "黑板"
        }
    }
}

/// A selectable ink color.
public struct InkColor: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let color: Color
    public let nsColor: NSColor

    public init(id: String, name: String, r: Double, g: Double, b: Double) {
        self.id = id
        self.name = name
        self.color = Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
        self.nsColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    public static let palette: [InkColor] = [
        InkColor(id: "red",    name: "红", r: 0.90, g: 0.20, b: 0.22),
        InkColor(id: "orange", name: "橙", r: 0.95, g: 0.55, b: 0.15),
        InkColor(id: "yellow", name: "黄", r: 0.98, g: 0.82, b: 0.20),
        InkColor(id: "green",  name: "绿", r: 0.25, g: 0.72, b: 0.35),
        InkColor(id: "blue",   name: "蓝", r: 0.20, g: 0.45, b: 0.88),
        InkColor(id: "purple", name: "紫", r: 0.60, g: 0.35, b: 0.85),
        InkColor(id: "pink",   name: "粉", r: 0.96, g: 0.44, b: 0.68),
        InkColor(id: "black",  name: "黑", r: 0.10, g: 0.10, b: 0.12),
        InkColor(id: "white",  name: "白", r: 0.98, g: 0.98, b: 0.99)
    ]
}

/// All user-adjustable annotation settings, held in one observable object.
@MainActor
public final class ToolSettings: ObservableObject {
    @Published public var tool: ToolKind = .pen
    @Published public var color: InkColor = InkColor.palette[0]  // red
    @Published public var lineWidth: Double = 3.0

    /// The board drawn behind the annotations.
    ///
    /// This is session state: it is reset to `.none` every time annotation
    /// mode starts, so a board chosen in a previous session never carries
    /// over. The remembered *default* lives in `AppPreferences`.
    @Published public var boardStyle: BoardStyle = .none

    public init() {}

    /// Highlighter is translucent, so it renders with its own alpha.
    public var effectiveAlpha: Double {
        tool == .highlighter ? 0.35 : 1.0
    }

    /// The eraser removes strokes it touches rather than painting.
    public var isEraser: Bool { tool == .eraser }

    public var currentNSColor: NSColor {
        color.nsColor.withAlphaComponent(effectiveAlpha)
    }
}
