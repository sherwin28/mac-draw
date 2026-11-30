import AppKit
import CoreGraphics
import Testing
@testable import MacDrawCore

// Verifies the core geometry and document logic the overlay depends on.
@Suite("Annotation document")
struct AnnotationDocumentTests {

    @MainActor
    @Test("freehand strokes are recorded and undone")
    func freehandUndo() {
        let doc = AnnotationDocument()
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 3)
        stroke.points = [
            StrokePoint(location: .zero, timestamp: 0),
            StrokePoint(location: CGPoint(x: 10, y: 0), timestamp: 0.01)
        ]
        doc.beginStroke(stroke)
        doc.commitCurrentStroke()

        #expect(doc.strokes.count == 1)
        #expect(doc.canUndo)

        doc.undo()
        #expect(doc.strokes.isEmpty)
        #expect(doc.canRedo)

        doc.redo()
        #expect(doc.strokes.count == 1)
    }

    @MainActor
    @Test("a single-point stroke is not committed")
    func singlePointRejected() {
        let doc = AnnotationDocument()
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 3)
        stroke.points = [StrokePoint(location: .zero, timestamp: 0)]
        doc.beginStroke(stroke)
        doc.commitCurrentStroke()

        #expect(doc.strokes.isEmpty)
    }

    @MainActor
    @Test("eraser removes a stroke it touches")
    func eraserRemoves() {
        let doc = AnnotationDocument()
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 3)
        stroke.points = [
            StrokePoint(location: CGPoint(x: 100, y: 100), timestamp: 0),
            StrokePoint(location: CGPoint(x: 200, y: 100), timestamp: 0.01)
        ]
        doc.beginStroke(stroke)
        doc.commitCurrentStroke()

        let erased = doc.erase(at: CGPoint(x: 150, y: 100), radius: 20)
        #expect(erased)
        #expect(doc.strokes.isEmpty)
    }

    @MainActor
    @Test("eraser leaves distant strokes alone")
    func eraserIgnoresDistant() {
        let doc = AnnotationDocument()
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 3)
        stroke.points = [
            StrokePoint(location: CGPoint(x: 100, y: 100), timestamp: 0),
            StrokePoint(location: CGPoint(x: 200, y: 100), timestamp: 0.01)
        ]
        doc.beginStroke(stroke)
        doc.commitCurrentStroke()

        let erased = doc.erase(at: CGPoint(x: 150, y: 400), radius: 20)
        #expect(!erased)
        #expect(doc.strokes.count == 1)
    }

    @MainActor
    @Test("shape strokes are erased by touching their outline")
    func eraserRemovesShape() {
        let doc = AnnotationDocument()
        var rect = Stroke(tool: .rectangle, color: .blue, lineWidth: 2)
        rect.start = CGPoint(x: 0, y: 0)
        rect.end = CGPoint(x: 100, y: 100)
        doc.beginStroke(rect)
        doc.commitCurrentStroke()

        // Touching the top edge of the rectangle.
        let erased = doc.erase(at: CGPoint(x: 50, y: 0), radius: 10)
        #expect(erased)
        #expect(doc.strokes.isEmpty)
    }

    @MainActor
    @Test("clearAll empties the document and the undo stack")
    func clearAll() {
        let doc = AnnotationDocument()
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 3)
        stroke.points = [
            StrokePoint(location: .zero, timestamp: 0),
            StrokePoint(location: CGPoint(x: 10, y: 0), timestamp: 0.01)
        ]
        doc.beginStroke(stroke)
        doc.commitCurrentStroke()

        doc.clearAll()
        #expect(doc.strokes.isEmpty)
        #expect(!doc.canUndo)
    }
}

@Suite("Stroke geometry")
struct StrokeGeometryTests {

    @Test("stroke taper collapses near the ends")
    func taperBehaviour() {
        var builder = StrokeBuilder()
        builder.append(location: .zero, timestamp: 0)
        for i in 1...50 {
            builder.append(location: CGPoint(x: CGFloat(i) * 5, y: 0), timestamp: Double(i) * 0.01)
        }

        let first = builder.points[0]
        let middle = builder.points[25]

        let widthAtStart = builder.width(at: first, baseWidth: 10)
        let widthAtMiddle = builder.width(at: middle, baseWidth: 10)

        // The middle of the stroke is full width; the start is tapered.
        #expect(widthAtMiddle > widthAtStart)
        #expect(widthAtMiddle <= 10.01)
        #expect(widthAtStart >= 3.4)
    }

    @Test("points closer than the spacing threshold are dropped")
    func spacingFilter() {
        var builder = StrokeBuilder()
        builder.append(location: .zero, timestamp: 0)
        builder.append(location: CGPoint(x: 0.5, y: 0), timestamp: 0.01)
        #expect(builder.points.count == 1)

        builder.append(location: CGPoint(x: 20, y: 0), timestamp: 0.02)
        #expect(builder.points.count == 2)
    }

    @Test("a freehand stroke renders without crashing")
    func renderFreehand() {
        var stroke = Stroke(tool: .pen, color: .red, lineWidth: 4)
        stroke.points = (0...20).map { i in
            StrokePoint(location: CGPoint(x: CGFloat(i) * 10, y: CGFloat(i * i % 7)), timestamp: Double(i) * 0.01)
        }

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 400, pixelsHigh: 400,
            bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        StrokeRenderer.draw(stroke: stroke, in: ctx.cgContext)
        NSGraphicsContext.restoreGraphicsState()

        // Something should have been drawn: count the non-transparent pixels.
        var opaqueCount = 0
        if let data = rep.bitmapData {
            let bytesPerPixel = 4
            let pixelCount = Int(rep.pixelsWide) * Int(rep.pixelsHigh)
            for i in 0..<pixelCount {
                let alpha = data[i * bytesPerPixel + 3]
                if alpha > 0 { opaqueCount += 1 }
            }
        }
        #expect(opaqueCount > 0)
    }
}
