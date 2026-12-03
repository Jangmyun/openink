import Foundation

/// One sampled point of a pen stroke. Mirrors what PencilKit records per
/// point so a stroke survives save → load without visible change.
public struct InkPoint: Codable, Hashable, Sendable {
    public var location: Point
    /// Seconds since the stroke started; used for audio-sync playback later.
    public var timeOffset: Double
    /// Rendered tip size at this point (already includes pressure).
    public var size: Size
    public var opacity: Double
    /// Normalized force (1 when the input has no pressure).
    public var pressure: Double
    public var azimuth: Double
    public var altitude: Double

    public init(
        location: Point,
        timeOffset: Double = 0,
        size: Size = Size(width: 1, height: 1),
        opacity: Double = 1,
        pressure: Double = 1,
        azimuth: Double = 0,
        altitude: Double = .pi / 2
    ) {
        self.location = location
        self.timeOffset = timeOffset
        self.size = size
        self.opacity = opacity
        self.pressure = pressure
        self.azimuth = azimuth
        self.altitude = altitude
    }
}

public enum InkTool: String, Codable, Hashable, Sendable, CaseIterable {
    case pen, monoline, fountainPen, pencil, marker, watercolor, crayon
}

public struct InkStroke: Codable, Hashable, Sendable {
    public var tool: InkTool
    /// sRGB hex, e.g. "#1C1C1EFF".
    public var color: String
    /// Nominal width, used for bounds. Per-point width lives in `InkPoint.size`.
    public var width: Double
    public var points: [InkPoint]
    /// When the stroke was drawn; anchors `timeOffset` for audio sync.
    public var createdAt: Date?

    public init(tool: InkTool, color: String, width: Double, points: [InkPoint], createdAt: Date? = nil) {
        self.tool = tool
        self.color = color
        self.width = width
        self.points = points
        self.createdAt = createdAt
    }

    /// Bounds of the stroke's centerline, grown by half the stroke width.
    public var bounds: Rect? {
        Rect.bounding(points.map(\.location)).map { $0.insetBy(-width / 2) }
    }
}

/// Content of an ink block: a cluster of strokes plus its recognized text.
public struct InkContent: Codable, Hashable, Sendable {
    public var strokes: [InkStroke]
    /// Filled in by handwriting recognition; powers search.
    public var recognizedText: String?

    public init(strokes: [InkStroke] = [], recognizedText: String? = nil) {
        self.strokes = strokes
        self.recognizedText = recognizedText
    }

    public var bounds: Rect? {
        strokes.compactMap(\.bounds).reduce(nil) { acc, r in acc?.union(r) ?? r }
    }
}
