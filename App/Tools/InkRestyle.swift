import OpenInkCore
import PencilKit
import SwiftUI
import UIKit

/// The look of lassoed ink: pen type, color and width.
struct InkStyle: Equatable {
    var type: InkTool
    /// sRGB hex "#RRGGBBAA".
    var color: String
    /// Typical width in points.
    var width: CGFloat
}

/// Gives selected strokes another pen, color or width, keeping their shape.
/// Highlighter strokes are left as they are (they blend differently).
enum InkRestyle {
    static let types: [InkTool] = ToolPalette.penTypes

    static func canRestyle(_ stroke: PKStroke) -> Bool { stroke.ink.inkType != .marker }

    /// How much the stroke's transform scales its points.
    private static func scale(of stroke: PKStroke) -> CGFloat {
        let t = stroke.transform
        return sqrt(abs(t.a * t.d - t.b * t.c))
    }

    /// The stroke's typical width: the median of its points' widths.
    static func width(of stroke: PKStroke) -> CGFloat {
        let widths = stroke.path.map(\.size.width).sorted()
        guard !widths.isEmpty else { return 1 }
        return widths[widths.count / 2] * scale(of: stroke)
    }

    /// The style of the first stroke that can be restyled.
    static func style(of strokes: [PKStroke]) -> InkStyle? {
        guard let stroke = strokes.first(where: canRestyle) else { return nil }
        return InkStyle(type: InkTool(stroke.ink.inkType), color: stroke.ink.color.hexRGBA, width: width(of: stroke))
    }

    /// `stroke` with whichever of type, color and width are given. Widths
    /// scale every point by the same factor, so pressure still shows; each
    /// point stays within what the new pen can draw.
    static func restyled(_ stroke: PKStroke, type: InkTool? = nil, color: String? = nil, width: CGFloat? = nil) -> PKStroke {
        guard canRestyle(stroke) else { return stroke }
        let inkType = type.map(PKInk.InkType.init) ?? stroke.ink.inkType
        let inkColor = color.flatMap(UIColor.init(hexRGBA:)) ?? stroke.ink.color
        let transformScale = max(scale(of: stroke), 0.0001)
        let factor = width.map { $0 / max(Self.width(of: stroke), 0.01) } ?? 1
        let range = inkType.validWidthRange
        let wasPencil = stroke.ink.inkType == .pencil
        let points = stroke.path.map { p -> PKStrokePoint in
            // Clamp the width as drawn (with the transform), then back to path units.
            let drawn = min(max(p.size.width * transformScale * factor, range.lowerBound), range.upperBound)
            let sizeFactor = drawn / max(p.size.width * transformScale, 0.0001)
            // A pencil's faint, light strokes would stay faint in another pen.
            let opacity = inkType == .pencil && wasPencil ? p.opacity : 1
            return PKStrokePoint.make(location: p.location, timeOffset: p.timeOffset,
                                      size: CGSize(width: p.size.width * sizeFactor, height: p.size.height * sizeFactor),
                                      opacity: opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude,
                                      secondaryScale: p.secondaryScale, threshold: p.threshold,
                                      lateralJitter: p.lateralJitterIfAvailable)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate)
        return PKStroke(ink: PKInk(inkType, color: inkColor), path: path, transform: stroke.transform,
                        mask: stroke.mask, randomSeed: stroke.randomSeed)
    }
}

/// The lasso's Style popover: pen type, color and width of the selected ink.
/// Each choice applies at once (one undo step each).
struct LassoStyleView: View {
    @State var style: InkStyle
    /// The pen's color slots and recent colors, offered first.
    let swatches: [String]
    /// The pen's width slots for a pen type.
    let widths: (InkTool) -> [CGFloat]
    /// How an ink color looks on this paper.
    let displayColor: (String) -> UIColor
    let onType: (InkTool) -> Void
    let onColor: (String) -> Void
    let onWidth: (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("필기도구").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(InkRestyle.types, id: \.self) { type in
                    let selected = style.type == type
                    Button {
                        style.type = type
                        onType(type)
                    } label: {
                        VStack(spacing: 6) {
                            PenIcon(type: type).frame(width: 16, height: 30)
                            Text(type.penLabel).font(.caption2)
                        }
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                        .frame(width: 62, height: 64)
                        .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            Text("색").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(swatches, id: \.self) { hex in
                    let selected = style.color == hex
                    Button {
                        style.color = hex
                        onColor(hex)
                    } label: {
                        Circle()
                            .fill(Color(uiColor: displayColor(hex)))
                            .frame(width: 26, height: 26)
                            .overlay { Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1) }
                            .padding(3)
                            .overlay { if selected { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(hex)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                ColorPicker("다른 색", selection: Binding(
                    get: { Color(uiColor: UIColor(hexRGBA: style.color) ?? .black) },
                    set: { color in
                        let hex = UIColor(color).hexRGBA
                        guard hex != style.color else { return }
                        style.color = hex
                        onColor(hex)
                    }), supportsOpacity: false)
                    .labelsHidden()
            }

            Text("두께").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(widths(style.type), id: \.self) { width in
                    let selected = abs(style.width - width) < 0.05
                    Button {
                        style.width = width
                        onWidth(width)
                    } label: {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: min(max(width * 1.6, 5), 24), height: min(max(width * 1.6, 5), 24))
                            .frame(width: 36, height: 36)
                            .contentShape(.rect)
                            .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(format: "%.1f pt", width))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer(minLength: 8)
                Text(String(format: "%.1f pt", style.width))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            let range = PKInk.InkType(style.type).validWidthRange
            Slider(value: Binding(get: { min(max(style.width, range.lowerBound), range.upperBound) },
                                  set: { style.width = $0 }),
                   in: range.lowerBound...min(range.upperBound, 30)) { editing in
                if !editing { onWidth(style.width) }
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}
