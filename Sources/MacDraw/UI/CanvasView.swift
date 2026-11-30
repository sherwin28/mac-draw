import AppKit
import SwiftUI
import MacDrawCore

/// The drawing surface that sits above the user's applications.
///
/// Hosts an `NSViewRepresentable` because pointer capture needs the raw
/// AppKit event API: `NSEvent` gives us pressure and precise timestamps that
/// SwiftUI's gesture system does not expose.
struct CanvasView: NSViewRepresentable {
    @ObservedObject var document: AnnotationDocument
    @ObservedObject var settings: ToolSettings
    @ObservedObject var preferences: AppPreferences
    var shortcutHandler: ShortcutHandler
    var onTextRequested: (CGPoint) -> Void

    func makeNSView(context: Context) -> DrawingNSView {
        let view = DrawingNSView()
        view.document = document
        view.settings = settings
        view.preferences = preferences
        view.shortcutHandler = shortcutHandler
        view.onTextRequested = onTextRequested
        return view
    }

    func updateNSView(_ nsView: DrawingNSView, context: Context) {
        nsView.document = document
        nsView.settings = settings
        nsView.preferences = preferences
        nsView.shortcutHandler = shortcutHandler
        nsView.onTextRequested = onTextRequested
        nsView.needsDisplay = true
    }
}

/// AppKit-backed canvas that turns pointer events into strokes.
final class DrawingNSView: NSView {
    var document: AnnotationDocument {
        didSet { needsDisplay = true }
    }
    var settings: ToolSettings {
        didSet { needsDisplay = true }
    }
    var preferences: AppPreferences {
        didSet { needsDisplay = true }
    }
    var shortcutHandler: ShortcutHandler?
    var onTextRequested: ((CGPoint) -> Void)?

    private var builder = StrokeBuilder()
    private var shapeStart: CGPoint?
    private var isTrackingMouse = false

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        // Placeholders are replaced immediately by `makeNSView`/`updateNSView`.
        self.document = AnnotationDocument()
        self.settings = ToolSettings()
        self.preferences = AppPreferences()
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.clear(dirtyRect)

        // Board background (whiteboard / blackboard).
        switch settings.boardStyle {
        case .none:
            break
        case .white:
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(dirtyRect)
        case .black:
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(dirtyRect)
        }

        for stroke in document.strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx)
        }

        if let current = document.currentStroke {
            StrokeRenderer.draw(stroke: current, in: ctx)
        }

        // Outline the stroke the eraser is about to remove.
        if let targetID = document.eraserTargetID,
           let target = document.strokes.first(where: { $0.id == targetID }) {
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(2)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            let bounds = boundsOf(stroke: target).insetBy(dx: -4, dy: -4)
            ctx.stroke(bounds)
            ctx.restoreGState()
        }
    }

    private func boundsOf(stroke: Stroke) -> CGRect {
        if stroke.isShape {
            return CGRect(
                x: min(stroke.start.x, stroke.end.x),
                y: min(stroke.start.y, stroke.end.y),
                width: abs(stroke.end.x - stroke.start.x),
                height: abs(stroke.end.y - stroke.start.y)
            )
        }
        guard let first = stroke.points.first, let last = stroke.points.last else {
            return .zero
        }
        return CGRect(
            x: min(first.location.x, last.location.x),
            y: min(first.location.y, last.location.y),
            width: abs(last.location.x - first.location.x),
            height: abs(last.location.y - first.location.y)
        )
    }

    // MARK: - Mouse handling

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        NSLog("MacDraw: mouseDown at \(location) tool=\(settings.tool.rawValue)")
        isTrackingMouse = true

        switch settings.tool {
        case .text:
            onTextRequested?(location)
        case .eraser:
            updateEraser(at: location)
        case .line, .arrow, .rectangle, .ellipse:
            shapeStart = location
            let stroke = Stroke(
                tool: settings.tool,
                color: settings.currentNSColor,
                lineWidth: settings.lineWidth
            )
            var s = stroke
            s.start = location
            s.end = location
            document.beginStroke(s)
        case .pen, .highlighter:
            builder.reset()
            builder.append(location: location, timestamp: event.timestamp)
            let stroke = Stroke(
                tool: settings.tool,
                color: settings.currentNSColor,
                lineWidth: settings.lineWidth
            )
            document.beginStroke(stroke)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingMouse else { return }
        let location = convert(event.locationInWindow, from: nil)

        switch settings.tool {
        case .eraser:
            updateEraser(at: location)
        case .line, .arrow, .rectangle, .ellipse:
            guard var current = document.currentStroke else { return }
            current.end = location
            document.updateStroke(current)
        case .pen, .highlighter:
            builder.append(location: location, timestamp: event.timestamp)
            guard var current = document.currentStroke else { return }
            current.points = builder.points
            document.updateStroke(current)
        case .text:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { isTrackingMouse = false }
        let location = convert(event.locationInWindow, from: nil)

        switch settings.tool {
        case .eraser:
            updateEraser(at: location)
            document.clearEraserTarget()
        case .line, .arrow, .rectangle, .ellipse:
            guard var current = document.currentStroke else { return }
            current.end = location
            document.updateStroke(current)
            document.commitCurrentStroke()
            shapeStart = nil
        case .pen, .highlighter:
            builder.append(location: location, timestamp: event.timestamp)
            guard var current = document.currentStroke else { return }
            current.points = builder.points
            document.updateStroke(current)
            document.commitCurrentStroke()
        case .text:
            break
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard settings.tool == .eraser else { return }
        updateEraser(at: convert(event.locationInWindow, from: nil))
    }

    private func updateEraser(at location: CGPoint) {
        let radius = max(12, settings.lineWidth * 4)
        _ = document.erase(at: location, radius: radius)
        document.updateEraserTarget(at: location, radius: radius)
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Fallback path: normally shortcuts are captured by the event tap,
        // but this covers the case where the canvas itself has focus.
        if shortcutHandler?.handle(keyDown: event) == true {
            return
        }
        super.keyDown(with: event)
    }

    // MARK: - Scroll

    override func scrollWheel(with event: NSEvent) {
        // Ctrl + scroll adjusts the pen width, as in ZoomIt.
        if event.modifierFlags.contains(.control) {
            let step = event.hasPreciseScrollingDeltas
                ? event.scrollingDeltaY / 20
                : event.scrollingDeltaY
            shortcutHandler?.adjustLineWidth(by: -step)
            return
        }
        super.scrollWheel(with: event)
    }

    // MARK: - Cursor

    override func resetCursorRects() {
        discardCursorRects()
        switch settings.tool {
        case .eraser:
            addCursorRect(bounds, cursor: .crosshair)
        case .text:
            addCursorRect(bounds, cursor: .iBeam)
        default:
            addCursorRect(bounds, cursor: .crosshair)
        }
    }
}
