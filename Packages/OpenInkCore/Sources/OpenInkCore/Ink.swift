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
    /// How PencilKit's textured inks spread at this point: the width of a
    /// tilted pencil's shading (`secondaryScale`), the texture `threshold`
    /// and `lateralJitter`. `nil` when not recorded (notes saved before
    /// these were kept, or points made by OpenInk itself); PencilKit then
    /// uses its defaults.
    public var secondaryScale: Double?
    public var threshold: Double?
    public var lateralJitter: Double?

    public init(
        location: Point,
        timeOffset: Double = 0,
        size: Size = Size(width: 1, height: 1),
        opacity: Double = 1,
        pressure: Double = 1,
        azimuth: Double = 0,
        altitude: Double = Double(Float.pi / 2),  // exact in Float32, the stored precision
        secondaryScale: Double? = nil,
        threshold: Double? = nil,
        lateralJitter: Double? = nil
    ) {
        self.location = location
        self.timeOffset = timeOffset
        self.size = size
        self.opacity = opacity
        self.pressure = pressure
        self.azimuth = azimuth
        self.altitude = altitude
        self.secondaryScale = secondaryScale
        self.threshold = threshold
        self.lateralJitter = lateralJitter
    }

    var hasTexture: Bool { secondaryScale != nil || threshold != nil || lateralJitter != nil }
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
    /// Seed of PencilKit's ink texture, so a pencil stroke keeps its grain.
    public var randomSeed: UInt32?

    public init(tool: InkTool, color: String, width: Double, points: [InkPoint], createdAt: Date? = nil, randomSeed: UInt32? = nil) {
        self.tool = tool
        self.color = color
        self.width = width
        self.points = points
        self.createdAt = createdAt
        self.randomSeed = randomSeed
    }

    /// Bounds of the stroke's centerline, grown by half the stroke width.
    public var bounds: Rect? {
        Rect.bounding(points.map(\.location)).map { $0.insetBy(-width / 2) }
    }

    // MARK: Coding

    // Points are stored packed: 9 little-endian Float32 values per point,
    // base64 in the JSON (decision 0019). Notes written before that store
    // `points` as an array of objects; both are read forever.
    private enum CodingKeys: String, CodingKey {
        case tool, color, width, points, packedPoints, packedTexture, createdAt, randomSeed
    }

    static let valuesPerPoint = 9

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tool = try c.decode(InkTool.self, forKey: .tool)
        color = try c.decode(String.self, forKey: .color)
        width = try c.decode(Double.self, forKey: .width)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        randomSeed = try c.decodeIfPresent(UInt32.self, forKey: .randomSeed)
        if let packed = try c.decodeIfPresent(String.self, forKey: .packedPoints) {
            guard let data = Data(base64Encoded: packed), var points = Self.unpack(data) else {
                throw DecodingError.dataCorruptedError(forKey: .packedPoints, in: c,
                                                       debugDescription: "Packed points aren't a whole number of points")
            }
            // Texture values (added later) are a separate field older versions ignore.
            if let texture = try c.decodeIfPresent(String.self, forKey: .packedTexture),
               let data = Data(base64Encoded: texture) {
                Self.applyTexture(data, to: &points)
            }
            self.points = points
        } else {
            points = try c.decode([InkPoint].self, forKey: .points)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tool, forKey: .tool)
        try c.encode(color, forKey: .color)
        try c.encode(width, forKey: .width)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(randomSeed, forKey: .randomSeed)
        try c.encode(Self.pack(points).base64EncodedString(), forKey: .packedPoints)
        if let texture = Self.packTexture(points) {
            try c.encode(texture.base64EncodedString(), forKey: .packedTexture)
        }
    }

    /// 3 Float32 per point (secondary scale, threshold, lateral jitter), or
    /// nil when no point has them. NaN marks a value a point doesn't have.
    static func packTexture(_ points: [InkPoint]) -> Data? {
        guard points.contains(where: \.hasTexture) else { return nil }
        var bits: [UInt32] = []
        bits.reserveCapacity(points.count * 3)
        for p in points {
            for value in [p.secondaryScale, p.threshold, p.lateralJitter] {
                bits.append(Float(value ?? .nan).bitPattern.littleEndian)
            }
        }
        return bits.withUnsafeBytes { Data($0) }
    }

    /// Ignored when its length doesn't match the points (data from elsewhere).
    static func applyTexture(_ data: Data, to points: inout [InkPoint]) {
        guard data.count == points.count * 12 else { return }
        data.withUnsafeBytes { raw in
            func value(_ index: Int) -> Double? {
                let v = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)))
                return v.isNaN ? nil : Double(v)
            }
            for i in points.indices {
                points[i].secondaryScale = value(i * 3)
                points[i].threshold = value(i * 3 + 1)
                points[i].lateralJitter = value(i * 3 + 2)
            }
        }
    }

    /// This stroke with its point values rounded the way they are saved.
    public var atStoredPrecision: InkStroke {
        var copy = self
        var rounded = Self.unpack(Self.pack(points)) ?? points
        if let texture = Self.packTexture(points) { Self.applyTexture(texture, to: &rounded) }
        copy.points = rounded
        return copy
    }

    static func pack(_ points: [InkPoint]) -> Data {
        var bits: [UInt32] = []
        bits.reserveCapacity(points.count * valuesPerPoint)
        for p in points {
            for value in [p.location.x, p.location.y, p.timeOffset, p.size.width, p.size.height,
                          p.opacity, p.pressure, p.azimuth, p.altitude] {
                bits.append(Float(value).bitPattern.littleEndian)
            }
        }
        return bits.withUnsafeBytes { Data($0) }
    }

    static func unpack(_ data: Data) -> [InkPoint]? {
        let stride = valuesPerPoint * MemoryLayout<UInt32>.size
        guard data.count % stride == 0 else { return nil }
        return data.withUnsafeBytes { raw in
            func value(_ index: Int) -> Double {
                Double(Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))))
            }
            return (0..<data.count / stride).map { i in
                let b = i * valuesPerPoint
                return InkPoint(location: Point(x: value(b), y: value(b + 1)), timeOffset: value(b + 2),
                                size: Size(width: value(b + 3), height: value(b + 4)), opacity: value(b + 5),
                                pressure: value(b + 6), azimuth: value(b + 7), altitude: value(b + 8))
            }
        }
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
