import Foundation
import Testing
@testable import OpenInkCore

@Suite struct ImageEditsTests {
    private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool { abs(a - b) <= tolerance }
    private func close(_ a: Point, _ b: Point) -> Bool { close(a.x, b.x) && close(a.y, b.y) }
    private func close(_ a: Rect, _ b: Rect) -> Bool {
        close(a.minX, b.minX) && close(a.minY, b.minY) && close(a.width, b.width) && close(a.height, b.height)
    }

    @Test func uneditedPicturesKeepTheirJSONAndFormat() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plain = BlockContent.image(file: "i.jpg", size: Size(width: 3, height: 4))
        #expect(String(decoding: try encoder.encode(plain), as: UTF8.self) == #"{"image":{"file":"i.jpg","size":{"height":4,"width":3}}}"#)
        var note = Note(title: "pictures", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: plain))
        #expect(note.formatVersion == 2)
    }

    @Test func editedPicturesRoundTripAndNeedFormatSeven() throws {
        let edits = ImageEdits(crop: Rect(x: 0.1, y: 0.2, width: 0.5, height: 0.6), opacity: 0.5, rotation: 30,
                               border: ImageBorder(color: "#D7263DFF", width: 8), cornerRadius: 0.25)
        let content = BlockContent.image(file: "i.jpg", size: Size(width: 300, height: 200), edits: edits)
        let decoded = try JSONDecoder().decode(BlockContent.self, from: JSONEncoder().encode(content))
        #expect(decoded == content)

        var note = Note(title: "pictures", kind: .infinite)
        try note.insert(Block(placement: .canvas(origin: .zero), content: .stamp(StampContent(symbol: "🔥"))))
        #expect(note.formatVersion == 6)
        try note.insert(Block(placement: .canvas(origin: .zero), content: content))
        #expect(note.formatVersion == 7)
        #expect(note.metadata.formatVersion == 7)
        #expect(NoteMetadata.currentFormatVersion >= 7)
        let again = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(again == note)
    }

    @Test func onlyChangedFieldsAreWritten() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = BlockContent.image(file: "i.jpg", size: Size(width: 3, height: 4), edits: ImageEdits(opacity: 0.5))
        #expect(String(decoding: try encoder.encode(content), as: UTF8.self)
                == #"{"image":{"edits":{"opacity":0.5},"file":"i.jpg","size":{"height":4,"width":3}}}"#)
        // Fields a later version adds inside `edits` don't stop the picture from loading.
        let future = #"{"image":{"edits":{"rotation":90,"sepia":1},"file":"i.jpg","size":{"height":4,"width":3}}}"#
        let read = try JSONDecoder().decode(BlockContent.self, from: Data(future.utf8))
        #expect(read == .image(file: "i.jpg", size: Size(width: 3, height: 4), edits: ImageEdits(rotation: 90)))
    }

    @Test func anglesNormalizeAndSnap() {
        #expect(close(ImageGeometry.normalized(-90), 270))
        #expect(close(ImageGeometry.normalized(720), 0))
        #expect(close(ImageGeometry.snapped(87), 90))
        #expect(close(ImageGeometry.snapped(85), 85))
        #expect(close(ImageGeometry.snapped(357), 0))
        #expect(close(ImageGeometry.snapped(183.5), 180))
        let center = Point(x: 100, y: 100)
        #expect(close(ImageGeometry.rotation(pointingAt: Point(x: 100, y: 0), around: center), 0))
        #expect(close(ImageGeometry.rotation(pointingAt: Point(x: 200, y: 100), around: center), 90))
        #expect(close(ImageGeometry.rotation(pointingAt: Point(x: 100, y: 200), around: center), 180))
        #expect(close(ImageGeometry.rotation(pointingAt: Point(x: 0, y: 102), around: center), 270))
        #expect(close(ImageGeometry.rotation(pointingAt: Point(x: 200, y: 0), around: center), 45))
    }

    @Test func turnedBoundsAndHitTesting() {
        let frame = Rect(x: 0, y: 0, width: 200, height: 100)
        #expect(close(ImageGeometry.bounds(of: frame, rotation: 90), Rect(x: 50, y: -50, width: 100, height: 200)))
        #expect(ImageGeometry.bounds(of: frame, rotation: 0) == frame)
        // At 90° the picture covers (50…150, -50…150): the old right end is empty now.
        #expect(ImageGeometry.contains(Point(x: 100, y: -40), frame: frame, rotation: 90))
        #expect(!ImageGeometry.contains(Point(x: 190, y: 50), frame: frame, rotation: 90))
        #expect(ImageGeometry.contains(Point(x: 190, y: 50), frame: frame, rotation: 0))
        // At 45° a bounds corner is outside the turned picture.
        let square = Rect(x: 0, y: 0, width: 100, height: 100)
        #expect(!ImageGeometry.contains(Point(x: 2, y: 2), frame: square, rotation: 45))
        #expect(ImageGeometry.contains(Point(x: 50, y: -15), frame: square, rotation: 45))
        let corners = ImageGeometry.corners(of: square, rotation: 90)
        #expect(close(corners[0], Point(x: 100, y: 0)))   // top-left went to the top right
    }

    @Test func croppingKeepsScaleAndPosition() {
        let frame = Rect(x: 100, y: 100, width: 400, height: 200)
        // Keep the right half: same scale, the right half stays where it was.
        let half = Rect(x: 0.5, y: 0, width: 0.5, height: 1)
        let cropped = ImageGeometry.recropped(frame, from: ImageEdits.fullCrop, to: half, rotation: 0)
        #expect(close(cropped, Rect(x: 300, y: 100, width: 200, height: 200)))
        // Back to the whole picture restores the frame.
        #expect(close(ImageGeometry.recropped(cropped, from: half, to: ImageEdits.fullCrop, rotation: 0), frame))
        // Turned 180°, the right half of the picture is on the canvas's left.
        let turned = ImageGeometry.recropped(frame, from: ImageEdits.fullCrop, to: half, rotation: 180)
        #expect(close(turned, Rect(x: 100, y: 100, width: 200, height: 200)))
        #expect(close(ImageGeometry.recropped(turned, from: half, to: ImageEdits.fullCrop, rotation: 180), frame))
    }

    @Test func resizingATurnedPictureKeepsTheOppositeCorner() {
        let frame = Rect(x: 0, y: 0, width: 200, height: 100)
        let fixedBefore = ImageGeometry.corners(of: frame, rotation: 30)[0]
        // Bottom-right corner dragged: the frame grows from its top-left in its own coordinates.
        let grown = ImageGeometry.frame(Rect(x: 0, y: 0, width: 400, height: 200), within: frame, rotation: 30)
        let fixedAfter = ImageGeometry.corners(of: grown, rotation: 30)[0]
        #expect(close(fixedBefore, fixedAfter))
        #expect(close(grown.width, 400) && close(grown.height, 200))
    }

    @Test func cropsAreClampedAndRadiusScales() {
        #expect(close(ImageGeometry.clamped(Rect(x: -0.2, y: 0.9, width: 0.5, height: 0.5)), Rect(x: 0, y: 0.5, width: 0.5, height: 0.5)))
        #expect(close(ImageGeometry.clamped(Rect(x: 0.5, y: 0.5, width: 0.001, height: 2)).width, ImageEdits.minimumCrop))
        #expect(close(ImageEdits(cornerRadius: 0.25).cornerRadius(for: Size(width: 400, height: 200)), 50))
        #expect(close(ImageEdits(cornerRadius: 3).cornerRadius(for: Size(width: 400, height: 200)), 100))
        #expect(ImageEdits().isDefault)
        #expect(!ImageEdits(cornerRadius: 0.1).isDefault)
    }
}
