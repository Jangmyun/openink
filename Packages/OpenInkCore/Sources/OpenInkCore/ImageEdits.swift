import Foundation

/// How a picture block is shown (decision 0028): a non-destructive crop of
/// the original file, opacity, a turn, a border and rounded corners. The
/// file itself is never changed. A note with any edited picture is format 7.
///
/// The block's `size` and placement are the picture's frame before turning:
/// the cropped part fills that frame, and the frame turns about its middle.
public struct ImageEdits: Codable, Hashable, Sendable {
    /// The visible part of the original picture, in its own coordinates
    /// scaled to 0–1 (x right, y down). `nil` shows all of it.
    public var crop: Rect?
    /// 0 (invisible) to 1 (opaque). Applies to the picture, not the border.
    public var opacity: Double
    /// Clockwise turn about the frame's middle, in degrees, 0 ..< 360.
    public var rotation: Double
    /// A line around the picture, inside its frame; `nil` for none.
    public var border: ImageBorder?
    /// Corner radius as a fraction of the frame's shorter side, 0–0.5.
    public var cornerRadius: Double

    public init(crop: Rect? = nil, opacity: Double = 1, rotation: Double = 0, border: ImageBorder? = nil, cornerRadius: Double = 0) {
        self.crop = crop
        self.opacity = opacity
        self.rotation = rotation
        self.border = border
        self.cornerRadius = cornerRadius
    }

    /// Nothing changed: the picture is shown as before format 7.
    public var isDefault: Bool { self == ImageEdits() }

    /// The visible part, the whole picture when not cropped.
    public var cropRect: Rect { crop ?? Self.fullCrop }
    public static let fullCrop = Rect(x: 0, y: 0, width: 1, height: 1)

    /// The smallest crop side, as a fraction of the picture.
    public static let minimumCrop = 0.05

    /// The radius in points for a frame of `size`.
    public func cornerRadius(for size: Size) -> Double {
        min(max(cornerRadius, 0), 0.5) * min(size.width, size.height)
    }

    // Only non-default fields are written, so an unedited picture's JSON is
    // what earlier versions wrote; every field is optional when read.
    private enum CodingKeys: String, CodingKey {
        case crop, opacity, rotation, border, cornerRadius
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        crop = try c.decodeIfPresent(Rect.self, forKey: .crop)
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
        border = try c.decodeIfPresent(ImageBorder.self, forKey: .border)
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(crop, forKey: .crop)
        if opacity != 1 { try c.encode(opacity, forKey: .opacity) }
        if rotation != 0 { try c.encode(rotation, forKey: .rotation) }
        try c.encodeIfPresent(border, forKey: .border)
        if cornerRadius != 0 { try c.encode(cornerRadius, forKey: .cornerRadius) }
    }
}

/// A picture's border line.
public struct ImageBorder: Codable, Hashable, Sendable {
    /// sRGB hex "#RRGGBBAA".
    public var color: String
    /// Line width in points, drawn inside the frame.
    public var width: Double

    public static let colors = ["#1C1C1EFF", "#FFFFFFFF", "#1E5AD6FF", "#D7263DFF", "#F59F00FF"]
    public static let widths: [Double] = [2, 4, 8]

    public init(color: String = ImageBorder.colors[0], width: Double = ImageBorder.widths[1]) {
        self.color = color
        self.width = width
    }
}

/// Geometry of turned and cropped pictures, in canvas points.
public enum ImageGeometry {
    /// `degrees` brought into 0 ..< 360.
    public static func normalized(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        let positive = value < 0 ? value + 360 : value
        return positive >= 360 - 1e-9 ? 0 : positive
    }

    /// `degrees` snapped to 0, 90, 180 or 270 when within `tolerance`, normalized.
    public static func snapped(_ degrees: Double, tolerance: Double = 4) -> Double {
        let value = normalized(degrees)
        let nearest = (value / 90).rounded() * 90
        return abs(value - nearest) <= tolerance ? normalized(nearest) : value
    }

    /// The turn that points the frame's top at `point`, for the rotation
    /// handle above the top edge: straight up is 0°, right is 90°. Snapped.
    public static func rotation(pointingAt point: Point, around center: Point, tolerance: Double = 4) -> Double {
        let degrees = atan2(point.x - center.x, center.y - point.y) * 180 / .pi
        return snapped(degrees, tolerance: tolerance)
    }

    /// `point` turned clockwise by `degrees` about `center` (y down).
    public static func rotate(_ point: Point, by degrees: Double, around center: Point) -> Point {
        guard degrees != 0 else { return point }
        let a = degrees * .pi / 180
        let dx = point.x - center.x, dy = point.y - center.y
        return Point(x: center.x + dx * cos(a) - dy * sin(a), y: center.y + dx * sin(a) + dy * cos(a))
    }

    public static func center(of frame: Rect) -> Point {
        Point(x: frame.minX + frame.width / 2, y: frame.minY + frame.height / 2)
    }

    /// The four corners of `frame` turned by `degrees`: top-left, top-right,
    /// bottom-right, bottom-left.
    public static func corners(of frame: Rect, rotation degrees: Double) -> [Point] {
        let c = center(of: frame)
        return [Point(x: frame.minX, y: frame.minY), Point(x: frame.maxX, y: frame.minY),
                Point(x: frame.maxX, y: frame.maxY), Point(x: frame.minX, y: frame.maxY)]
            .map { rotate($0, by: degrees, around: c) }
    }

    /// The upright box around `frame` turned by `degrees`.
    public static func bounds(of frame: Rect, rotation degrees: Double) -> Rect {
        guard degrees != 0 else { return frame }
        return Rect.bounding(corners(of: frame, rotation: degrees)) ?? frame
    }

    /// Whether `point` is on `frame` turned by `degrees`, give or take `slop`.
    public static func contains(_ point: Point, frame: Rect, rotation degrees: Double, slop: Double = 0) -> Bool {
        let local = rotate(point, by: -degrees, around: center(of: frame))
        return local.x >= frame.minX - slop && local.x <= frame.maxX + slop
            && local.y >= frame.minY - slop && local.y <= frame.maxY + slop
    }

    /// The new frame when a turned picture's frame becomes `local`, given in
    /// the old frame's own (unturned) coordinates: whatever sits at a point of
    /// `local` stays where it was on the canvas. Used for corner resizing
    /// (the opposite corner stays put) and for cropping (the kept part stays put).
    public static func frame(_ local: Rect, within frame: Rect, rotation degrees: Double) -> Rect {
        let oldCenter = center(of: frame)
        let newCenter = rotate(center(of: local), by: degrees, around: oldCenter)
        return Rect(x: newCenter.x - local.width / 2, y: newCenter.y - local.height / 2, width: local.width, height: local.height)
    }

    /// The frame showing crop `new` when `frame` shows crop `old`, at the
    /// same scale and with the kept part staying where it was.
    public static func recropped(_ frame: Rect, from old: Rect, to new: Rect, rotation degrees: Double) -> Rect {
        let sx = frame.width / max(old.width, 1e-6), sy = frame.height / max(old.height, 1e-6)
        let local = Rect(x: frame.minX + (new.minX - old.minX) * sx, y: frame.minY + (new.minY - old.minY) * sy,
                         width: new.width * sx, height: new.height * sy)
        return self.frame(local, within: frame, rotation: degrees)
    }

    /// `crop` kept inside the picture and at least `ImageEdits.minimumCrop` on each side.
    public static func clamped(_ crop: Rect) -> Rect {
        let minimum = ImageEdits.minimumCrop
        let width = min(max(crop.width, minimum), 1), height = min(max(crop.height, minimum), 1)
        let x = min(max(crop.minX, 0), 1 - width), y = min(max(crop.minY, 0), 1 - height)
        return Rect(x: x, y: y, width: width, height: height)
    }
}
