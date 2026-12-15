#if DEBUG
import Foundation
import OpenInkCore
import PDFKit
import PencilKit

/// A throwaway library (in the temporary folder, rebuilt each launch) with
/// sample notes and folders, for checking library UI on a device.
@MainActor
enum DebugSampleLibrary {
    static func make() -> Library {
        if DebugLaunch.showcaseLibrary { return DebugShowcase.make() }
        let dir = URL.temporaryDirectory.appending(path: "SampleLibrary")
        try? FileManager.default.removeItem(at: dir)
        // The audio fuzz merges with "another device", which needs a coordinated store.
        let store = try! NoteStore(directory: dir, coordinated: DebugLaunch.fuzzAudio != nil)

        let classes = Folder(name: "수업")
        let math = Folder(name: "수학", parentID: classes.id)
        let physics = Folder(name: "물리", parentID: classes.id)
        let ideas = Folder(name: "아이디어")
        try! store.saveFolders([classes, math, physics, ideas])

        let papers: [PaperStyle] = [
            .default,
            PaperStyle(color: .ivory, pattern: .lines, spacing: .medium),
            PaperStyle(color: .slate, pattern: .grid, spacing: .narrow),
            PaperStyle(color: .mist, pattern: .blank, spacing: .medium),
        ]
        let samples: [(String, Folder?, Bool)] = [
            ("선형대수 3주차", math, true),
            ("미적분 정리", math, false),
            ("역학 문제 풀이", physics, false),
            ("수업 공지", classes, false),
            ("앱 아이디어 스케치", ideas, true),
            ("회의 메모", nil, false),
            ("장보기", nil, false),
            ("칠판 노트", ideas, false),
        ]
        for (index, sample) in samples.enumerated() {
            var note = Note(title: sample.0, kind: .infinite, paper: papers[index % papers.count], folderID: sample.1?.id,
                            createdAt: .now.addingTimeInterval(Double(-index) * 86_400))
            note.isFavorite = sample.2
            note.tags = sample.1 == nil ? [] : (index % 2 == 0 ? ["시험", "중요"] : ["시험"])
            if sample.0 == "칠판 노트" {
                note.paper = PaperStyle(color: .white, pattern: .grid, spacing: .medium, customColor: "#1F3A2EFF")
            }
            note.updatedAt = .now.addingTimeInterval(Double(-index) * 3_600)
            let drawing = scribble(seed: index)
            _ = try? note.setCanvasInk(InkContent(drawing).strokes)
            try? store.save(note, thumbnail: .replace(Thumbnail.png(for: drawing, paper: note.paper)))
        }

        if let count = DebugLaunch.stress {
            var stress = Note(title: "스트레스 \(count)", kind: .infinite, paper: .default)
            stress.updatedAt = .now.addingTimeInterval(120)
            let drawing = DebugStress.handwriting(strokes: count)
            _ = try? stress.setCanvasInk(InkContent(drawing).strokes)
            try? store.save(stress, thumbnail: .replace(Thumbnail.png(for: drawing, paper: stress.paper)))
        }

        // A page note with ink on two pages (plus the trailing blank page).
        var pageNote = Note(title: "강의 필기 (페이지)", kind: .page, paper: PaperStyle(color: .white, pattern: .lines, spacing: .medium),
                            folderID: classes.id)
        pageNote.updatedAt = .now.addingTimeInterval(60)
        let layout = PageLayout()
        let page1 = InkContent(scribble(seed: 1, at: CGPoint(x: 80, y: 120))).strokes
        let page2 = InkContent(scribble(seed: 2, at: CGPoint(x: 80, y: 80))).strokes
        try? pageNote.setPages([page1, page2, []], size: layout.pageSize)
        let pageDrawing = PKDrawing(InkContent(strokes: layout.join(pageNote.pageInk)))
        try? store.save(pageNote, thumbnail: .replace(Thumbnail.png(for: pageDrawing, paper: pageNote.paper,
                                                                    pages: PaperPages(layout: layout, count: 3))))
        // Rough shapes (left) next to what draw-and-hold turns them into (right).
        var shapes = Note(title: "도형 보정", kind: .infinite, paper: .default, folderID: ideas.id)
        shapes.updatedAt = .now.addingTimeInterval(120)
        let rough = roughShapes(at: CGPoint(x: 10_000, y: 10_000))
        let snapped = rough.compactMap { $0.snappedToShape() }.map { stroke -> PKStroke in
            var moved = stroke
            moved.transform = CGAffineTransform(translationX: 520, y: 0)
            return moved
        }
        let shapeDrawing = PKDrawing(strokes: rough + snapped)
        try? shapes.insert(Block(placement: .canvas(origin: .zero), content: .ink(InkContent(shapeDrawing))))
        try? store.save(shapes, thumbnail: .replace(Thumbnail.png(for: shapeDrawing, paper: shapes.paper)))

        let library = Library(store: store)
        if let shopping = library.notes.first(where: { $0.title == "장보기" }) { library.delete(shopping.id) }
        _ = library.importPDF(samplePDF(), in: classes.id)
        if let id = library.createPageNote(size: PageLayout.a4, paper: PaperStyle(color: .ivory, pattern: .cornell, spacing: .medium),
                                           in: classes.id) {
            library.rename(id, to: "코넬 노트")
        }
        return library
    }

    private static func roughShapes(at origin: CGPoint) -> [PKStroke] {
        func wobble(_ i: Int, _ amount: CGFloat) -> CGFloat { sin(CGFloat(i) * 1.7) * amount }
        func stroke(_ points: [CGPoint], color: UIColor) -> PKStroke {
            let samples = points.enumerated().map { i, p in
                PKStrokePoint(location: CGPoint(x: origin.x + p.x, y: origin.y + p.y), timeOffset: Double(i) * 0.01,
                              size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: samples, creationDate: .now))
        }
        func polygon(_ corners: [CGPoint]) -> [CGPoint] {
            var points: [CGPoint] = []
            for (a, b) in zip(corners, corners.dropFirst() + [corners[0]]) {
                for s in 0..<30 {
                    let t = CGFloat(s) / 30
                    points.append(CGPoint(x: a.x + (b.x - a.x) * t + wobble(points.count, 3), y: a.y + (b.y - a.y) * t + wobble(points.count + 3, 3)))
                }
            }
            points.append(CGPoint(x: corners[0].x + 6, y: corners[0].y + 4))
            return points
        }
        let line = (0...60).map { i in CGPoint(x: CGFloat(i) * 6, y: CGFloat(i) * 0.8 + wobble(i, 3)) }
        let circle = (0...130).map { i -> CGPoint in
            let a = 2 * CGFloat.pi * CGFloat(i) / 120
            return CGPoint(x: 180 + (90 + wobble(i, 5)) * cos(a), y: 260 + (95 + wobble(i + 2, 5)) * sin(a))
        }
        let rectangle = polygon([CGPoint(x: 20, y: 420), CGPoint(x: 340, y: 426), CGPoint(x: 336, y: 600), CGPoint(x: 24, y: 594)])
        let triangle = polygon([CGPoint(x: 180, y: 660), CGPoint(x: 330, y: 900), CGPoint(x: 30, y: 900)])
        return [stroke(line, color: .black), stroke(circle, color: .systemBlue), stroke(rectangle, color: .systemRed), stroke(triangle, color: .systemGreen)]
    }

    /// A three-page letter-size PDF with headings and boxes.
    private static func samplePDF() -> URL {
        let url = URL.temporaryDirectory.appending(path: "샘플 강의자료.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let chapters = ["선형 변환", "고유값과 고유벡터", "대각화"]
        try? UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in 1...3 {
                context.beginPage()
                let title = "\(page)강 · \(chapters[page - 1])" as NSString
                title.draw(at: CGPoint(x: 56, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)])
                let body = "행렬 A는 벡터 공간 V에서 W로 가는 선형 변환을 나타낸다.\nker(A)와 im(A)의 차원을 구하라." as NSString
                body.draw(in: CGRect(x: 56, y: 110, width: 500, height: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
                UIColor.systemBlue.withAlphaComponent(0.15).setFill()
                UIBezierPath(roundedRect: CGRect(x: 56, y: 220, width: 500, height: 160), cornerRadius: 12).fill()
                UIColor.systemBlue.setStroke()
                UIBezierPath(roundedRect: CGRect(x: 56, y: 220, width: 500, height: 160), cornerRadius: 12).stroke()
                ("p. \(page)" as NSString).draw(at: CGPoint(x: 540, y: 750), withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
            }
        }
        // A table of contents, with a section under the first chapter.
        if let document = PDFDocument(url: url) {
            let root = PDFOutline()
            for (index, chapter) in chapters.enumerated() {
                guard let page = document.page(at: index) else { continue }
                let item = PDFOutline()
                item.label = "\(index + 1)강 · \(chapter)"
                item.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: 792))
                root.insertChild(item, at: root.numberOfChildren)
                if index == 0 {
                    let section = PDFOutline()
                    section.label = "연습 문제"
                    section.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: 580))
                    item.insertChild(section, at: 0)
                }
            }
            document.outlineRoot = root
            document.write(to: url)
        }
        return url
    }

    private static func scribble(seed: Int, at origin: CGPoint = CGPoint(x: 10_000, y: 10_000)) -> PKDrawing {
        let colors: [UIColor] = [.black, .systemBlue, .systemRed]
        return PKDrawing(strokes: (0..<6).map { line in
            let points = (0..<60).map { j in
                let x = CGFloat(j) * 8
                let y = CGFloat(line) * 50 + sin(CGFloat(j + seed * 7) / 3) * 12
                return PKStrokePoint(location: CGPoint(x: origin.x + x, y: origin.y + y), timeOffset: Double(j) * 0.01,
                                     size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: colors[(line + seed) % colors.count]),
                            path: PKStrokePath(controlPoints: points, creationDate: .now))
        })
    }
}
#endif
