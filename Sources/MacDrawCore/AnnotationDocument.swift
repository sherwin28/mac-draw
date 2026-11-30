import AppKit
import Combine
import CoreGraphics

/// Owns the set of annotations drawn during an annotation session.
///
/// Lives for the duration of one annotation session; cleared when the session ends.
@MainActor
public final class AnnotationDocument: ObservableObject {
    @Published public private(set) var strokes: [Stroke] = []
    @Published public private(set) var currentStroke: Stroke?

    /// The stroke the eraser is currently hovering over.
    @Published public private(set) var eraserTargetID: UUID?

    /// Undo/redo stacks. The undo stack holds stroke IDs; the redo stack holds
    /// whole strokes, because an undone stroke is no longer in `strokes`.
    private var undoStack: [UUID] = []
    private var redoStack: [Stroke] = []

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func beginStroke(_ stroke: Stroke) {
        currentStroke = stroke
    }

    public func updateStroke(_ stroke: Stroke) {
        currentStroke = stroke
    }

    /// Commits the in-progress stroke into the document.
    public func commitCurrentStroke() {
        guard let stroke = currentStroke else { return }
        if stroke.isFreehand && stroke.points.count < 2 { return }
        currentStroke = nil
        strokes.append(stroke)
        undoStack.append(stroke.id)
        redoStack.removeAll()
    }

    /// Removes the stroke under the eraser. Returns true if something was erased.
    public func erase(at point: CGPoint, radius: CGFloat) -> Bool {
        var erasedAny = false
        var removedIDs: [UUID] = []

        for stroke in strokes {
            if stroke.isShape {
                if Self.shapeContains(stroke: stroke, point: point, tolerance: radius) {
                    removedIDs.append(stroke.id)
                    erasedAny = true
                }
            } else if Self.distanceToPolyline(stroke: stroke, point: point) <= radius {
                removedIDs.append(stroke.id)
                erasedAny = true
            }
        }

        guard erasedAny else { return false }
        strokes.removeAll { removedIDs.contains($0.id) }
        for id in removedIDs { undoStack.removeAll { $0 == id } }
        redoStack.removeAll()
        return true
    }

    /// Highlights the stroke nearest to the eraser position.
    public func updateEraserTarget(at point: CGPoint, radius: CGFloat) {
        var bestID: UUID?
        var bestDistance = CGFloat.greatestFiniteMagnitude

        for stroke in strokes {
            let d: CGFloat
            if stroke.isShape {
                d = Self.distanceToShapeBounds(stroke: stroke, point: point)
            } else {
                d = Self.distanceToPolyline(stroke: stroke, point: point)
            }
            if d < bestDistance && d <= radius {
                bestDistance = d
                bestID = stroke.id
            }
        }
        eraserTargetID = bestID
    }

    public func clearEraserTarget() {
        eraserTargetID = nil
    }

    public func undo() {
        guard let id = undoStack.popLast() else { return }
        guard let index = strokes.firstIndex(where: { $0.id == id }) else { return }
        // Keep the full stroke so redo can restore it: the removed stroke is
        // no longer present in `strokes` to look up by id.
        redoStack.append(strokes.remove(at: index))
    }

    public func redo() {
        guard let stroke = redoStack.popLast() else { return }
        strokes.append(stroke)
        undoStack.append(stroke.id)
    }

    public func clearAll() {
        strokes.removeAll()
        currentStroke = nil
        undoStack.removeAll()
        redoStack.removeAll()
    }

    // MARK: - Geometry helpers

    private static func distanceToPolyline(stroke: Stroke, point: CGPoint) -> CGFloat {
        guard stroke.points.count >= 2 else {
            guard let p = stroke.points.first else { return .greatestFiniteMagnitude }
            return hypot(p.location.x - point.x, p.location.y - point.y)
        }
        var best = CGFloat.greatestFiniteMagnitude
        for i in 0..<(stroke.points.count - 1) {
            let a = stroke.points[i].location
            let b = stroke.points[i + 1].location
            best = min(best, distanceToSegment(a, b, point))
        }
        return best
    }

    private static func distanceToSegment(_ a: CGPoint, _ b: CGPoint, _ p: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else {
            return hypot(p.x - a.x, p.y - a.y)
        }
        var t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        t = max(0, min(1, t))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private static func shapeRect(stroke: Stroke) -> CGRect {
        CGRect(
            x: min(stroke.start.x, stroke.end.x),
            y: min(stroke.start.y, stroke.end.y),
            width: abs(stroke.end.x - stroke.start.x),
            height: abs(stroke.end.y - stroke.start.y)
        )
    }

    private static func distanceToShapeBounds(stroke: Stroke, point: CGPoint) -> CGFloat {
        let rect = Self.shapeRect(stroke: stroke)
        switch stroke.tool {
        case .rectangle:
            // Distance to the four edges of the rectangle.
            let left = rect.minX, right = rect.maxX
            let top = rect.minY, bottom = rect.maxY
            var best = CGFloat.greatestFiniteMagnitude
            best = min(best, distanceToSegment(CGPoint(x: left, y: top), CGPoint(x: right, y: top), point))
            best = min(best, distanceToSegment(CGPoint(x: left, y: bottom), CGPoint(x: right, y: bottom), point))
            best = min(best, distanceToSegment(CGPoint(x: left, y: top), CGPoint(x: left, y: bottom), point))
            best = min(best, distanceToSegment(CGPoint(x: right, y: top), CGPoint(x: right, y: bottom), point))
            return best
        case .ellipse:
            // Distance to the ellipse outline, approximated by sampling the perimeter.
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let rx = rect.width / 2
            let ry = rect.height / 2
            guard rx > 0, ry > 0 else {
                return hypot(point.x - center.x, point.y - center.y)
            }
            var best = CGFloat.greatestFiniteMagnitude
            let samples = 64
            var prev = CGPoint(x: center.x + rx, y: center.y)
            for i in 1...samples {
                let angle = 2 * Double.pi * Double(i) / Double(samples)
                let curr = CGPoint(
                    x: center.x + rx * CGFloat(cos(angle)),
                    y: center.y + ry * CGFloat(sin(angle))
                )
                best = min(best, distanceToSegment(prev, curr, point))
                prev = curr
            }
            return best
        case .arrow, .line:
            // Distance to the arrow's shaft line / the straight line itself.
            return distanceToSegment(stroke.start, stroke.end, point)
        default:
            return .greatestFiniteMagnitude
        }
    }

    private static func shapeContains(stroke: Stroke, point: CGPoint, tolerance: CGFloat) -> Bool {
        distanceToShapeBounds(stroke: stroke, point: point) <= tolerance
    }
}
