import AppKit
import CoreGraphics
import Testing
@testable import MacDrawCore

/// Verifies the rendering pipeline end to end by rendering strokes into a
/// bitmap and inspecting the resulting pixels.
///
/// This covers the same `StrokeRenderer` code path the overlay uses, without
/// needing screen-recording permission.
@Suite("Rendering pipeline")
struct RenderingTests {

    /// Renders a list of strokes into a bitmap and counts the non-transparent pixels.
    private func renderOpaquePixelCount(
        strokes: [Stroke],
        width: Int = 800,
        height: Int = 600
    ) -> Int {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.clear(CGRect(x: 0, y: 0, width: width, height: height))
        for stroke in strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx.cgContext)
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData else { return 0 }
        var count = 0
        let bytesPerPixel = 4
        for i in 0..<(width * height) {
            if data[i * bytesPerPixel + 3] > 0 { count += 1 }
        }
        return count
    }

    private func penStroke(from: CGPoint, to: CGPoint, width: CGFloat = 6) -> Stroke {
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: width)
        stroke.points = (0...40).map { i in
            let t = CGFloat(i) / 40
            return StrokePoint(
                location: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t),
                timestamp: Double(i) * 0.01
            )
        }
        return stroke
    }

    @Test("a freehand stroke renders visible pixels")
    func freehandVisible() {
        let count = renderOpaquePixelCount(strokes: [
            penStroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 600, y: 400))
        ])
        #expect(count > 100)
    }

    @Test("an empty document renders nothing")
    func emptyRendersNothing() {
        #expect(renderOpaquePixelCount(strokes: []) == 0)
    }

    @Test("a rectangle stroke renders its outline")
    func rectangleRenders() {
        var rect = Stroke(tool: .rectangle, color: .blue, lineWidth: 4)
        rect.start = CGPoint(x: 100, y: 100)
        rect.end = CGPoint(x: 400, y: 300)

        let count = renderOpaquePixelCount(strokes: [rect])
        // Perimeter of a 300x200 box is 1000 points; at 4pt wide that is
        // roughly 4000 pixels.
        #expect(count > 1000)
    }

    @Test("an ellipse stroke renders")
    func ellipseRenders() {
        var ellipse = Stroke(tool: .ellipse, color: .green, lineWidth: 4)
        ellipse.start = CGPoint(x: 100, y: 100)
        ellipse.end = CGPoint(x: 400, y: 300)

        #expect(renderOpaquePixelCount(strokes: [ellipse]) > 1000)
    }

    @Test("an arrow stroke renders both shaft and head")
    func arrowRenders() {
        var arrow = Stroke(tool: .arrow, color: .black, lineWidth: 5)
        arrow.start = CGPoint(x: 100, y: 100)
        arrow.end = CGPoint(x: 500, y: 300)

        #expect(renderOpaquePixelCount(strokes: [arrow]) > 500)
    }

    @MainActor
    @Test("the highlighter renders translucent pixels")
    func highlighterTranslucent() {
        let settings = ToolSettings()
        settings.tool = .highlighter
        #expect(settings.effectiveAlpha < 1.0)
        #expect(settings.currentNSColor.alphaComponent < 1.0)

        var stroke = Stroke(tool: .highlighter, color: settings.currentNSColor, lineWidth: 12)
        stroke.points = (0...20).map { i in
            StrokePoint(
                location: CGPoint(x: 100 + CGFloat(i) * 20, y: 200),
                timestamp: Double(i) * 0.01
            )
        }
        #expect(renderOpaquePixelCount(strokes: [stroke]) > 100)
    }

    @Test("the eraser draws nothing itself")
    func eraserDrawsNothing() {
        var stroke = Stroke(tool: .eraser, color: .red, lineWidth: 10)
        stroke.points = (0...20).map { i in
            StrokePoint(location: CGPoint(x: 100 + CGFloat(i) * 20, y: 200), timestamp: Double(i) * 0.01)
        }
        #expect(renderOpaquePixelCount(strokes: [stroke]) == 0)
    }

    @Test("a text stroke renders")
    func textRenders() {
        var stroke = Stroke(tool: .text, color: .red, lineWidth: 3)
        stroke.start = CGPoint(x: 50, y: 50)
        stroke.text = "Hello"
        stroke.fontSize = 32

        #expect(renderOpaquePixelCount(strokes: [stroke]) > 50)
    }

    @Test("multiple strokes all render")
    func multipleStrokes() {
        let strokes = [
            penStroke(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 300, y: 200)),
            penStroke(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 500, y: 450))
        ]
        let single = renderOpaquePixelCount(strokes: [strokes[0]])
        let both = renderOpaquePixelCount(strokes: strokes)
        #expect(both > single)
    }
}
