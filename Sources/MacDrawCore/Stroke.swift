import AppKit
import CoreGraphics
import Foundation

/// One point along a stroke, with the timestamp needed for velocity-based width.
public struct StrokePoint: Sendable {
    public var location: CGPoint
    public var timestamp: TimeInterval
    /// Distance from the stroke's origin, used to taper the ends.
    public var distanceAlong: CGFloat = 0

    public init(location: CGPoint, timestamp: TimeInterval, distanceAlong: CGFloat = 0) {
        self.location = location
        self.timestamp = timestamp
        self.distanceAlong = distanceAlong
    }
}

/// A completed annotation drawn on the overlay.
///
/// `NSColor` is not `Sendable`, so this type is not marked `Sendable`.
/// It is only ever touched on the main actor.
public struct Stroke: Identifiable {
    public let id = UUID()
    public var tool: ToolKind
    public var color: NSColor
    public var lineWidth: CGFloat
    /// Full-resolution point list for freehand strokes.
    public var points: [StrokePoint] = []
    /// Start/end anchors for shape tools (arrow, rectangle, ellipse).
    public var start: CGPoint = .zero
    public var end: CGPoint = .zero
    /// Text body for the text tool.
    public var text: String = ""
    public var fontSize: CGFloat = 28

    public init(tool: ToolKind, color: NSColor, lineWidth: CGFloat) {
        self.tool = tool
        self.color = color
        self.lineWidth = lineWidth
    }

    public var isFreehand: Bool { tool.isFreehand }
    public var isShape: Bool { tool.isShape }
}

/// Accumulates pointer samples into a smoothed, tapered stroke.
///
/// The feel of a good pen tool comes from two things:
/// 1. Resampling the raw input so the curve is smooth rather than faceted.
/// 2. Tapering the first/last few millimeters so strokes do not start and end
///    with a blunt, unnatural edge.
public struct StrokeBuilder {
    private(set) public var points: [StrokePoint] = []
    private var lastLocation: CGPoint?
    private var totalDistance: CGFloat = 0

    /// Minimum spacing between retained samples, in points.
    private let minSpacing: CGFloat = 1.5
    /// Length over which the stroke tapers at each end.
    private let taperLength: CGFloat = 10.0

    public init() {}

    public mutating func reset() {
        points.removeAll()
        lastLocation = nil
        totalDistance = 0
    }

    public var isEmpty: Bool { points.isEmpty }

    /// Appends a raw pointer sample, filtering out samples that are too close together.
    public mutating func append(location: CGPoint, timestamp: TimeInterval) {
        if let last = lastLocation {
            let delta = hypot(location.x - last.x, location.y - last.y)
            guard delta >= minSpacing else { return }
            totalDistance += delta
        } else {
            totalDistance = 0
        }

        lastLocation = location
        points.append(
            StrokePoint(location: location, timestamp: timestamp, distanceAlong: totalDistance)
        )
    }

    /// Computes the stroke width at a given point, tapering near both ends.
    public func width(at point: StrokePoint, baseWidth: CGFloat) -> CGFloat {
        guard points.count > 2 else { return baseWidth }

        let headFade = min(1.0, point.distanceAlong / taperLength)
        let tailDistance = (totalDistance - point.distanceAlong) / taperLength
        let tailFade = min(1.0, max(0, tailDistance))

        let taper = min(headFade, tailFade)
        // Never fully collapse to zero; a hairline still reads as a stroke.
        let floor = max(0.35, baseWidth * 0.35)
        return floor + (baseWidth - floor) * taper
    }
}
