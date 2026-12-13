import OpenInkCore
import SwiftUI

/// Edits a picture (decision 0028): crop by dragging the corners of the
/// frame over the whole original (or the inside to move it), opacity,
/// border and rounded corners. The original file is never changed. Done
/// applies everything as one undo step; turning is done on the canvas.
struct ImageEditorView: View {
    let picture: UIImage?
    /// The picture's frame on the canvas, for showing the border's width to scale.
    let frameSize: CGSize
    @State var edits: ImageEdits
    let onDone: (ImageEdits) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    private enum CropDrag {
        case move
        case corner(x: Double, y: Double)
    }
    @State private var drag: (kind: CropDrag, start: Rect)?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    cropArea
                        .frame(height: 340)
                    controls
                }
                .padding()
            }
            .navigationTitle("사진 편집")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onDone(edits)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Crop

    private var imageAspect: CGFloat {
        guard let picture, picture.size.height > 0 else { return 4 / 3 }
        return picture.size.width / picture.size.height
    }

    /// The whole original, fitted in `size`.
    private func imageRect(in size: CGSize) -> CGRect {
        let inset = size.insetBy(18)
        let width = min(inset.width, inset.height * imageAspect)
        let height = width / imageAspect
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func cropRect(in image: CGRect) -> CGRect {
        let crop = edits.cropRect
        return CGRect(x: image.minX + crop.minX * image.width, y: image.minY + crop.minY * image.height,
                      width: crop.width * image.width, height: crop.height * image.height)
    }

    private var cropArea: some View {
        GeometryReader { geometry in
            let image = imageRect(in: geometry.size)
            let crop = cropRect(in: image)
            let radius = edits.cornerRadius(for: Size(width: crop.width, height: crop.height))
            let borderScale = crop.width / max(frameSize.width, 1)
            ZStack(alignment: .topLeading) {
                if let picture {
                    // The cropped-away part, dimmed.
                    Image(uiImage: picture)
                        .resizable()
                        .frame(width: image.width, height: image.height)
                        .opacity(0.3)
                        .offset(x: image.minX, y: image.minY)
                    // The kept part as it will look.
                    Image(uiImage: picture)
                        .resizable()
                        .frame(width: image.width, height: image.height)
                        .offset(x: image.minX, y: image.minY)
                        .opacity(edits.opacity)
                        .mask(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: radius)
                                .frame(width: crop.width, height: crop.height)
                                .offset(x: crop.minX, y: crop.minY)
                        }
                }
                if let border = edits.border {
                    let width = min(border.width * borderScale, min(crop.width, crop.height) / 2)
                    RoundedRectangle(cornerRadius: max(radius - width / 2, 0))
                        .stroke(Color(uiColor: UIColor(hexRGBA: border.color) ?? .black), lineWidth: width)
                        .frame(width: crop.width - width, height: crop.height - width)
                        .offset(x: crop.minX + width / 2, y: crop.minY + width / 2)
                }
                Rectangle()
                    .stroke(Color.accentColor, lineWidth: 1.5)
                    .frame(width: crop.width, height: crop.height)
                    .offset(x: crop.minX, y: crop.minY)
                ForEach(0..<4, id: \.self) { index in
                    let corner = Self.corners[index]
                    Circle()
                        .fill(.white)
                        .stroke(Color.accentColor, lineWidth: 2)
                        .frame(width: 20, height: 20)
                        .offset(x: (corner.x < 0 ? crop.minX : crop.maxX) - 10, y: (corner.y < 0 ? crop.minY : crop.maxY) - 10)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .background(Color.secondary.opacity(0.08), in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(cropGesture(image: image))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("자르기"))
        }
    }

    private static let corners: [(x: Double, y: Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]

    private func cropGesture(image: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let start = drag?.start ?? edits.cropRect
                if drag == nil {
                    let crop = cropRect(in: image)
                    let near = Self.corners.map { corner in
                        (corner, hypot(value.startLocation.x - (corner.x < 0 ? crop.minX : crop.maxX),
                                       value.startLocation.y - (corner.y < 0 ? crop.minY : crop.maxY)))
                    }.min { $0.1 < $1.1 }
                    if let near, near.1 < 34 {
                        drag = (.corner(x: near.0.x, y: near.0.y), start)
                    } else if crop.contains(value.startLocation) {
                        drag = (.move, start)
                    } else {
                        return
                    }
                }
                guard let drag else { return }
                let dx = value.translation.width / max(image.width, 1), dy = value.translation.height / max(image.height, 1)
                edits.crop = Self.dragged(drag.start, kind: drag.kind, dx: dx, dy: dy)
            }
            .onEnded { _ in drag = nil }
    }

    /// `crop` with a corner or the whole frame dragged by (dx, dy), in 0–1
    /// units, kept inside the picture and no smaller than the minimum.
    private static func dragged(_ crop: Rect, kind: CropDrag, dx: Double, dy: Double) -> Rect {
        let minimum = ImageEdits.minimumCrop
        switch kind {
        case .move:
            let x = min(max(crop.minX + dx, 0), 1 - crop.width), y = min(max(crop.minY + dy, 0), 1 - crop.height)
            return Rect(x: x, y: y, width: crop.width, height: crop.height)
        case .corner(let cx, let cy):
            var minX = crop.minX, maxX = crop.maxX, minY = crop.minY, maxY = crop.maxY
            if cx < 0 { minX = min(max(crop.minX + dx, 0), maxX - minimum) } else { maxX = max(min(crop.maxX + dx, 1), minX + minimum) }
            if cy < 0 { minY = min(max(crop.minY + dy, 0), maxY - minimum) } else { maxY = max(min(crop.maxY + dy, 1), minY + minimum) }
            return ImageGeometry.clamped(Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("모서리를 끌어 자르기", systemImage: "crop")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("자르기 초기화") { edits.crop = nil }
                    .disabled(edits.crop == nil || edits.crop == ImageEdits.fullCrop)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("불투명도")
                    Spacer()
                    Text("\(Int((edits.opacity * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $edits.opacity, in: 0...1, step: 0.01)
                    .accessibilityLabel(Text("불투명도"))
            }
            VStack(alignment: .leading, spacing: 10) {
                Toggle("테두리", isOn: Binding(get: { edits.border != nil },
                                             set: { edits.border = $0 ? (edits.border ?? ImageBorder()) : nil }))
                if let border = edits.border {
                    HStack(spacing: 12) {
                        ForEach(ImageBorder.colors, id: \.self) { hex in
                            Button { edits.border?.color = hex } label: {
                                Circle()
                                    .fill(Color(uiColor: UIColor(hexRGBA: hex) ?? .black))
                                    .overlay(Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                                    .frame(width: 30, height: 30)
                                    .padding(3)
                                    .overlay(Circle().stroke(border.color == hex ? Color.accentColor : .clear, lineWidth: 2.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(Self.colorName(hex)))
                            .accessibilityAddTraits(border.color == hex ? .isSelected : [])
                        }
                    }
                    Picker("두께", selection: Binding(get: { border.width }, set: { edits.border?.width = $0 })) {
                        Text("얇게").tag(ImageBorder.widths[0])
                        Text("보통").tag(ImageBorder.widths[1])
                        Text("굵게").tag(ImageBorder.widths[2])
                        if !ImageBorder.widths.contains(border.width) {
                            Text("직접 지정").tag(border.width)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("모서리 둥글기")
                    Spacer()
                    Text("\(Int((edits.cornerRadius * 200).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $edits.cornerRadius, in: 0...0.5, step: 0.01)
                    .accessibilityLabel(Text("모서리 둥글기"))
            }
            Button("사진 삭제", role: .destructive) {
                onDelete()
                dismiss()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
    }

    private static func colorName(_ hex: String) -> String {
        switch hex {
        case ImageBorder.colors[0]: String(localized: "검정")
        case ImageBorder.colors[1]: String(localized: "흰색")
        case ImageBorder.colors[2]: String(localized: "파랑")
        case ImageBorder.colors[3]: String(localized: "빨강")
        default: String(localized: "주황")
        }
    }
}

private extension CGSize {
    func insetBy(_ amount: CGFloat) -> CGSize {
        CGSize(width: max(width - 2 * amount, 1), height: max(height - 2 * amount, 1))
    }
}
