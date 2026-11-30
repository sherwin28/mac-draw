import AppKit
import CoreGraphics

/// Renders strokes into a Core Graphics context.
///
/// Freehand strokes are drawn as a filled polygon rather than a stroked path.
/// That allows the width to vary along the stroke (tapering at the ends),
/// which is what makes the line feel like a real pen rather than a constant
/// -width noodle.
public enum StrokeRenderer {

    /// Draws a single stroke into the given context.
    public static func draw(stroke: Stroke, in ctx: CGContext) {
        switch stroke.tool {
        case .pen, .highlighter:
            drawFreehand(stroke, in: ctx)
        case .eraser:
            // The eraser removes strokes; it never draws anything itself.
            break
        case .line:
            drawLine(stroke, in: ctx)
        case .arrow:
            drawArrow(stroke, in: ctx)
        case .rectangle:
            drawRectangle(stroke, in: ctx)
        case .ellipse:
            drawEllipse(stroke, in: ctx)
        case .text:
            drawText(stroke, in: ctx)
        }
    }

    // MARK: - Freehand

    private static func drawFreehand(_ stroke: Stroke, in ctx: CGContext) {
        guard stroke.points.count >= 2 else {
            // A single tap still marks the page.
            if let p = stroke.points.first {
                let r = stroke.lineWidth / 2
                ctx.setFillColor(stroke.color.cgColor)
                ctx.fillEllipse(in: CGRect(x: p.location.x - r, y: p.location.y - r, width: r * 2, height: r * 2))
            }
            return
        }

        // Reconstruct the builder state so taper widths can be computed.
        var builder = StrokeBuilder()
        for point in stroke.points {
            builder.append(location: point.location, timestamp: point.timestamp)
        }

        // Build the smoothed centre line using quadratic segments through
        // midpoints, which avoids the overshoot that Catmull-Rom splines
        // produce on sharp direction changes.
        var centers: [CGPoint] = []
        for point in stroke.points {
            centers.append(point.location)
        }

        // Left and right offsets of the ribbon.
        var leftSide: [CGPoint] = []
        var rightSide: [CGPoint] = []

        for (i, point) in stroke.points.enumerated() {
            let previous = centers[max(0, i - 1)]
            let next = centers[min(centers.count - 1, i + 1)]

            var dx = next.x - previous.x
            var dy = next.y - previous.y
            let length = hypot(dx, dy)
            if length > 0 {
                dx /= length
                dy /= length
            }

            let halfWidth = builder.width(at: point, baseWidth: stroke.lineWidth) / 2
            let normal = CGPoint(x: -dy, y: dx)

            leftSide.append(CGPoint(x: point.location.x + normal.x * halfWidth, y: point.location.y + normal.y * halfWidth))
            rightSide.append(CGPoint(x: point.location.x - normal.x * halfWidth, y: point.location.y - normal.y * halfWidth))
        }

        ctx.saveGState()
        ctx.setFillColor(stroke.color.cgColor)
        ctx.setBlendMode(.normal)

        let path = CGMutablePath()
        path.move(to: leftSide[0])
        for i in 1..<leftSide.count {
            let mid = CGPoint(
                x: (leftSide[i - 1].x + leftSide[i].x) / 2,
                y: (leftSide[i - 1].y + leftSide[i].y) / 2
            )
            path.addQuadCurve(to: mid, control: leftSide[i])
        }
        path.addLine(to: leftSide[leftSide.count - 1])

        for i in stride(from: rightSide.count - 1, through: 1, by: -1) {
            let mid = CGPoint(
                x: (rightSide[i - 1].x + rightSide[i].x) / 2,
                y: (rightSide[i - 1].y + rightSide[i].y) / 2
            )
            path.addQuadCurve(to: mid, control: rightSide[i])
        }
        path.addLine(to: rightSide[0])
        path.closeSubpath()

        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: - Shapes

    private static func drawLine(_ stroke: Stroke, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.lineWidth)
        ctx.setLineCap(.round)
        ctx.move(to: stroke.start)
        ctx.addLine(to: stroke.end)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawArrow(_ stroke: Stroke, in ctx: CGContext) {
        let start = stroke.start
        let end = stroke.end
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }

        let angle = atan2(dy, dx)
        let headLength = max(stroke.lineWidth * 4, 14)
        let headAngle: CGFloat = .pi / 7

        ctx.saveGState()
        ctx.setFillColor(stroke.color.cgColor)
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.lineWidth)
        ctx.setLineCap(.round)

        // Shaft, shortened so it does not poke through the arrow head.
        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * headLength * 0.7,
            y: end.y - sin(angle) * headLength * 0.7
        )
        ctx.move(to: start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        // Head.
        let path = CGMutablePath()
        path.move(to: end)
        path.addLine(to: CGPoint(
            x: end.x - cos(angle - headAngle) * headLength,
            y: end.y - sin(angle - headAngle) * headLength
        ))
        path.addLine(to: CGPoint(
            x: end.x - cos(angle + headAngle) * headLength,
            y: end.y - sin(angle + headAngle) * headLength
        ))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func drawRectangle(_ stroke: Stroke, in ctx: CGContext) {
        let rect = CGRect(
            x: min(stroke.start.x, stroke.end.x),
            y: min(stroke.start.y, stroke.end.y),
            width: abs(stroke.end.x - stroke.start.x),
            height: abs(stroke.end.y - stroke.start.y)
        )
        ctx.saveGState()
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.lineWidth)
        ctx.setLineJoin(.round)
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private static func drawEllipse(_ stroke: Stroke, in ctx: CGContext) {
        let rect = CGRect(
            x: min(stroke.start.x, stroke.end.x),
            y: min(stroke.start.y, stroke.end.y),
            width: abs(stroke.end.x - stroke.start.x),
            height: abs(stroke.end.y - stroke.start.y)
        )
        ctx.saveGState()
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.lineWidth)
        ctx.strokeEllipse(in: rect)
        ctx.restoreGState()
    }

    private static func drawText(_ stroke: Stroke, in ctx: CGContext) {
        guard !stroke.text.isEmpty else { return }
        ctx.saveGState()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: stroke.fontSize, weight: .medium),
            .foregroundColor: stroke.color
        ]
        let attributed = NSAttributedString(string: stroke.text, attributes: attributes)
        attributed.draw(at: stroke.start)
        ctx.restoreGState()
    }
}
