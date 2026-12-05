#if DEBUG
import Foundation
import OpenInkCore
import PencilKit
import UIKit

/// `-showcaseLibrary`: a throwaway library of notes that look like real use,
/// for App Store screenshots — an annotated lecture PDF, a project board with
/// frames, a flowchart, a table and code, and a Cornell lab note. Lives in
/// the temporary folder and never touches the user's notes.
@MainActor
enum DebugShowcase {
    static let center = CGPoint(x: 10_000, y: 10_000)

    static func make() -> Library {
        let dir = URL.temporaryDirectory.appending(path: "ShowcaseLibrary")
        try? FileManager.default.removeItem(at: dir)
        let store = try! NoteStore(directory: dir)

        let classes = Folder(name: lang("수업", "Classes"))
        let math = Folder(name: lang("선형대수", "Linear Algebra"), parentID: classes.id)
        let physics = Folder(name: lang("물리 실험", "Physics Lab"), parentID: classes.id)
        let projects = Folder(name: lang("프로젝트", "Projects"))
        try! store.saveFolders([classes, math, physics, projects])

        let library = Library(store: store)
        lecture(store: store, library: library, folder: math)
        board(store: store, folder: projects)
        flowchart(store: store, folder: projects)
        labReport(store: store, folder: physics)
        weekly(store: store)
        vocabulary(store: store, folder: classes)
        library.reload()
        return library
    }

    static var english: Bool { Locale.preferredLanguages.first?.hasPrefix("en") == true }
    static func lang(_ ko: String, _ en: String) -> String { english ? en : ko }

    // MARK: Ink helpers

    static let ink = UIColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1)
    static let blue = UIColor(red: 0.15, green: 0.42, blue: 0.93, alpha: 1)
    static let red = UIColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
    static let green = UIColor(red: 0.13, green: 0.62, blue: 0.42, alpha: 1)
    static let purple = UIColor(red: 0.53, green: 0.32, blue: 0.86, alpha: 1)
    static let yellow = UIColor(red: 1, green: 0.86, blue: 0.24, alpha: 1)
    static let mint = UIColor(red: 0.55, green: 0.91, blue: 0.69, alpha: 1)
    static let pink = UIColor(red: 1, green: 0.66, blue: 0.77, alpha: 1)

    /// A pen stroke through `points`, with a slight hand wobble.
    static func stroke(_ points: [CGPoint], color: UIColor, width: CGFloat = 3, type: PKInk.InkType = .pen,
                       wobble: CGFloat = 0.8, seed: Int = 0) -> PKStroke {
        let samples = points.enumerated().map { i, p in
            let w = sin(CGFloat(i + seed) * 0.9) * wobble + cos(CGFloat(i * 3 + seed) * 0.37) * wobble * 0.6
            let pressure = 0.85 + 0.15 * sin(CGFloat(i) * 0.2 + CGFloat(seed))
            return PKStrokePoint(location: CGPoint(x: p.x + w, y: p.y - w * 0.7), timeOffset: Double(i) * 0.008,
                                 size: CGSize(width: width * pressure, height: width * pressure), opacity: 1, force: 1,
                                 azimuth: 0, altitude: .pi / 3)
        }
        return PKStroke(ink: PKInk(type, color: color), path: PKStrokePath(controlPoints: samples, creationDate: .now))
    }

    static func line(_ a: CGPoint, _ b: CGPoint, steps: Int = 40) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
    }

    /// An ellipse drawn by hand: starts at the top and overshoots a little.
    static func loop(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> [CGPoint] {
        (0...110).map { i in
            let a = -CGFloat.pi / 2 + 2.15 * CGFloat.pi * CGFloat(i) / 110
            let r = 1 + 0.03 * sin(CGFloat(i) / 9)
            return CGPoint(x: c.x + rx * r * cos(a), y: c.y + ry * r * sin(a))
        }
    }

    /// An arrow: a gently curved shaft and two head strokes.
    static func arrow(_ a: CGPoint, _ b: CGPoint, color: UIColor, width: CGFloat = 3, bend: CGFloat = 0.15) -> [PKStroke] {
        let mid = CGPoint(x: (a.x + b.x) / 2 - (b.y - a.y) * bend, y: (a.y + b.y) / 2 + (b.x - a.x) * bend)
        let shaft = (0...40).map { i -> CGPoint in
            let t = CGFloat(i) / 40
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * mid.x + t * t * b.x, y: u * u * a.y + 2 * u * t * mid.y + t * t * b.y)
        }
        let angle = atan2(b.y - mid.y, b.x - mid.x)
        let head: CGFloat = 16
        let left = CGPoint(x: b.x - head * cos(angle - 0.5), y: b.y - head * sin(angle - 0.5))
        let right = CGPoint(x: b.x - head * cos(angle + 0.5), y: b.y - head * sin(angle + 0.5))
        return [stroke(shaft, color: color, width: width, wobble: 0.35, seed: 2),
                stroke(line(left, b, steps: 8), color: color, width: width, wobble: 0.2, seed: 5),
                stroke(line(right, b, steps: 8), color: color, width: width, wobble: 0.2, seed: 7)]
    }

    /// A highlighter swipe over a line of text.
    static func highlight(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, color: UIColor = yellow) -> PKStroke {
        stroke(line(CGPoint(x: x, y: y), CGPoint(x: x + width, y: y + 1), steps: 30), color: color.withAlphaComponent(0.55),
               width: 20, type: .marker, wobble: 0.4)
    }

    static func star(_ c: CGPoint, _ r: CGFloat, color: UIColor) -> PKStroke {
        let points = (0...10).map { i -> CGPoint in
            let a = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi * 4 / 5
            return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        }
        var path: [CGPoint] = []
        for (p, q) in zip(points, points.dropFirst()) { path += line(p, q, steps: 6) }
        return stroke(path, color: color, width: 2.6, seed: 3)
    }

    static func check(_ p: CGPoint, color: UIColor) -> PKStroke {
        stroke(line(p, CGPoint(x: p.x + 8, y: p.y + 9), steps: 8) + line(CGPoint(x: p.x + 8, y: p.y + 9), CGPoint(x: p.x + 24, y: p.y - 12), steps: 12),
               color: color, width: 3)
    }

    /// A clean shape as shape snapping makes it.
    static func shape(_ shape: RecognizedShape, color: UIColor, width: CGFloat = 3) -> PKStroke {
        let style = ShapeStyle(ink: PKInk(.monoline, color: color),
                               sample: ShapeStyle.Sample(ink: .monoline, width: width))
        return style.stroke(shape)
    }

    static func rect(_ r: CGRect) -> RecognizedShape {
        .polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            .map { Point(x: $0.x, y: $0.y) })
    }

    static func text(_ s: String, _ origin: CGPoint, width: CGFloat = 320, size: CGFloat = 20, code: Bool = false) -> CanvasText {
        CanvasText(id: BlockID(), text: s, origin: origin, width: width, fontSize: size, style: code ? .code : nil)
    }

    // MARK: Saving

    static func save(_ note: inout Note, store: NoteStore, drawing: PKDrawing, texts: [CanvasText] = [],
                     tables: [CanvasTable] = [], frames: [CanvasFrame] = []) {
        if note.kind == .infinite {
            _ = try? note.setCanvasInk(InkContent(drawing).strokes)
            try? note.setCanvasFrames(frames)
            for t in texts {
                try? note.insert(Block(id: t.id, placement: .canvas(origin: Point(x: t.origin.x, y: t.origin.y)),
                                       content: .textBox(text: t.text, width: t.width, fontSize: t.fontSize, style: t.style)))
            }
            for t in tables {
                try? note.insert(Block(id: t.id, placement: .canvas(origin: Point(x: t.origin.x, y: t.origin.y)), content: .table(t.content)))
            }
        }
        let pdf = note.pdfFile.map { store.attachmentURL($0, of: note.id) }
        let png = Thumbnail.png(for: drawing, paper: note.paper, pages: note.paperPages, pdf: pdf, texts: texts, tables: tables)
        try? store.save(note, thumbnail: .replace(png))
    }

    /// Page-note content in canvas coordinates → per-page blocks.
    static func savePages(_ note: inout Note, store: NoteStore, pageStrokes rawStrokes: [[PKStroke]], texts rawTexts: [(page: Int, CanvasText)],
                          tables rawTables: [(page: Int, CanvasTable)]) {
        let layout = note.pageLayout
        // Content is laid out in A4 points (595 wide); pages are wider in note units.
        let k = CGFloat(layout.pageSize.width) / 595
        let pageStrokes = rawStrokes.map { $0.map { stroke -> PKStroke in
            var scaled = stroke
            scaled.transform = stroke.transform.concatenating(CGAffineTransform(scaleX: k, y: k))
            return scaled
        } }
        let texts = rawTexts.map { item -> (page: Int, CanvasText) in
            var t = item.1
            t.origin = CGPoint(x: t.origin.x * k, y: t.origin.y * k)
            t.width *= k
            t.fontSize *= k
            return (item.page, t)
        }
        let tables = rawTables.map { item -> (page: Int, CanvasTable) in
            var t = item.1
            t.origin = CGPoint(x: t.origin.x * k, y: t.origin.y * k)
            t.content.fontSize *= Double(k)
            t.content.columnWidths = t.content.columnWidths.map { $0 * Double(k) }
            return (item.page, t)
        }
        try? note.setPages(pageStrokes.map { InkContent(PKDrawing(strokes: $0)).strokes }, size: layout.pageSize)
        for (page, t) in texts {
            try? note.insert(Block(id: t.id, placement: .page(index: page, origin: Point(x: t.origin.x, y: t.origin.y)),
                                   content: .textBox(text: t.text, width: t.width, fontSize: t.fontSize, style: t.style)))
        }
        for (page, t) in tables {
            try? note.insert(Block(id: t.id, placement: .page(index: page, origin: Point(x: t.origin.x, y: t.origin.y)), content: .table(t.content)))
        }
        // Thumbnail of the first page, in canvas coordinates.
        let top = layout.frame(ofPage: 0).origin
        let shift = CGAffineTransform(translationX: top.x, y: top.y)
        let firstPage = PKDrawing(strokes: pageStrokes.first ?? []).transformed(using: shift)
        let movedTexts = texts.filter { $0.page == 0 }.map { item -> CanvasText in
            var t = item.1
            t.origin = CGPoint(x: t.origin.x + top.x, y: t.origin.y + top.y)
            return t
        }
        let movedTables = tables.filter { $0.page == 0 }.map { item -> CanvasTable in
            var t = item.1
            t.origin = CGPoint(x: t.origin.x + top.x, y: t.origin.y + top.y)
            return t
        }
        let pdf = note.pdfFile.map { store.attachmentURL($0, of: note.id) }
        let png = Thumbnail.png(for: firstPage, paper: note.paper, pages: note.paperPages, pdf: pdf, texts: movedTexts, tables: movedTables)
        try? store.save(note, thumbnail: .replace(png))
    }

    // MARK: Notes

    /// An imported lecture PDF, highlighted and annotated.
    static func lecture(store: NoteStore, library: Library, folder: Folder) {
        guard let id = library.importPDF(lecturePDF(), in: folder.id), var note = try? store.load(id) else { return }
        note.title = lang("3강 · 고유값과 고유벡터", "Lecture 3 · Eigenvalues")
        note.isFavorite = true
        note.tags = [lang("시험", "exam")]
        note.updatedAt = .now
        var page0: [PKStroke] = [
            highlight(56, 151, 300),
            highlight(56, 230, 200, color: mint),
            stroke(line(CGPoint(x: 150, y: 322), CGPoint(x: 330, y: 324)), color: red, width: 2.6),
            stroke(loop(CGPoint(x: 236, y: 302), 92, 30), color: blue, width: 2.6),
            star(CGPoint(x: 40, y: 302), 11, color: red),
            check(CGPoint(x: 520, y: 520), color: green),
            check(CGPoint(x: 520, y: 560), color: green),
        ]
        page0 += arrow(CGPoint(x: 336, y: 300), CGPoint(x: 405, y: 276), color: blue, width: 2.6)
        // Margin notes in clear space: beside the header, and under the equation line.
        let comment = text(lang("특성방정식으로 λ 먼저!", "Solve for λ first!"), CGPoint(x: 410, y: 262), width: 170, size: 15)
        let margin = text(lang("시험에 나옴 ★", "On the exam ★"), CGPoint(x: 440, y: 58), width: 130, size: 14)
        savePages(&note, store: store, pageStrokes: [page0, [highlight(56, 151, 260)], []],
                  texts: [(0, comment), (0, margin)], tables: [])
    }

    static func lecturePDF() -> URL {
        let url = URL.temporaryDirectory.appending(path: "Showcase \(lang("고유값", "Eigenvalues")).pdf")
        // A4, the page size notes use, so annotations line up with the text.
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let heading = UIFont.systemFont(ofSize: 26, weight: .bold)
        let sub = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let body = UIFont.systemFont(ofSize: 14)
        let math = UIFont(name: "TimesNewRomanPS-ItalicMT", size: 22) ?? .italicSystemFont(ofSize: 22)
        let gray = UIColor(white: 0.42, alpha: 1)
        try? UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in 0..<3 {
                context.beginPage()
                (lang("선형대수 · 3강", "LINEAR ALGEBRA · LECTURE 3") as NSString)
                    .draw(at: CGPoint(x: 56, y: 56), withAttributes: [.font: sub, .foregroundColor: gray])
                ((page == 0 ? lang("고유값과 고유벡터", "Eigenvalues and Eigenvectors") : lang("대각화", "Diagonalization")) as NSString)
                    .draw(at: CGPoint(x: 56, y: 76), withAttributes: [.font: heading])
                let lines = page == 0 ? [
                    lang("정사각행렬 A에 대해 0이 아닌 벡터 v가 Av = λv를 만족하면,", "If a nonzero vector v satisfies Av = λv for a square matrix A,"),
                    lang("λ를 A의 고유값, v를 대응하는 고유벡터라고 한다.", "λ is an eigenvalue of A and v a corresponding eigenvector."),
                    "",
                    lang("고유값은 특성방정식의 근이다:", "Eigenvalues are the roots of the characteristic equation:"),
                ] : [lang("서로 다른 고유값이 n개이면 A는 대각화 가능하다.", "A matrix with n distinct eigenvalues is diagonalizable.")]
                for (i, text) in lines.enumerated() {
                    (text as NSString).draw(at: CGPoint(x: 56, y: 142 + CGFloat(i) * 26), withAttributes: [.font: body])
                }
                if page == 0 {
                    ("det(A − λI) = 0" as NSString).draw(at: CGPoint(x: 160, y: 288), withAttributes: [.font: math])
                    (lang("예제 1", "Example 1") as NSString).draw(at: CGPoint(x: 56, y: 380), withAttributes: [.font: sub, .foregroundColor: gray])
                    UIColor(red: 0.93, green: 0.95, blue: 1, alpha: 1).setFill()
                    UIBezierPath(roundedRect: CGRect(x: 56, y: 404, width: 483, height: 210), cornerRadius: 10).fill()
                    ("A = [ 2  1 ]\n      [ 1  2 ]" as NSString).draw(at: CGPoint(x: 80, y: 424), withAttributes: [.font: math])
                    (lang("λ₁ = 3,  v₁ = (1, 1)", "λ₁ = 3,  v₁ = (1, 1)") as NSString).draw(at: CGPoint(x: 80, y: 516), withAttributes: [.font: body])
                    (lang("λ₂ = 1,  v₂ = (1, −1)", "λ₂ = 1,  v₂ = (1, −1)") as NSString).draw(at: CGPoint(x: 80, y: 556), withAttributes: [.font: body])
                }
                ("\(page + 1)" as NSString).draw(at: CGPoint(x: 292, y: 800), withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: gray])
            }
        }
        return url
    }

    /// A project board: frames, a table, code and sticky notes.
    static func board(store: NoteStore, folder: Folder) {
        var note = Note(title: lang("앱 출시 보드", "Launch Board"), kind: .infinite,
                        paper: PaperStyle(color: .white, pattern: .dots, spacing: .medium), folderID: folder.id)
        note.isFavorite = true
        note.updatedAt = .now.addingTimeInterval(-600)
        let c = center
        let frames = [
            CanvasFrame(title: lang("이번 주 할 일", "This week"), rect: Rect(x: c.x - 620, y: c.y - 340, width: 560, height: 400)),
            CanvasFrame(title: lang("일정", "Schedule"), rect: Rect(x: c.x + 20, y: c.y - 340, width: 600, height: 400)),
            CanvasFrame(title: lang("메모", "Notes"), rect: Rect(x: c.x - 620, y: c.y + 120, width: 1240, height: 300)),
        ]
        var strokes: [PKStroke] = []
        let todo = [lang("스크린샷 다시 찍기", "Retake screenshots"), lang("iCloud 동기화 테스트", "Test iCloud sync"),
                    lang("TestFlight 배포", "Ship TestFlight"), lang("리뷰 답변", "Reply to reviews")]
        var texts: [CanvasText] = []
        for (i, item) in todo.enumerated() {
            let y = c.y - 260 + CGFloat(i) * 72
            strokes.append(shape(rect(CGRect(x: c.x - 580, y: y, width: 28, height: 28)), color: ink, width: 2.4))
            if i < 2 { strokes.append(check(CGPoint(x: c.x - 578, y: y + 12), color: green)) }
            texts.append(text(item, CGPoint(x: c.x - 532, y: y - 2), width: 420, size: 22))
        }
        strokes += arrow(CGPoint(x: c.x - 220, y: c.y + 30), CGPoint(x: c.x - 120, y: c.y - 60), color: red, width: 3, bend: -0.2)
        texts.append(text(lang("금요일까지!", "by Friday!"), CGPoint(x: c.x - 330, y: c.y + 30), width: 160, size: 20))
        var schedule = TableContent.empty(rows: 4, columns: 3, columnWidth: 180)
        schedule.rows = [[lang("주차", "Week"), lang("할 일", "Task"), lang("담당", "Owner")],
                         [lang("1주", "W1"), lang("디자인", "Design"), lang("민지", "Mina")],
                         [lang("2주", "W2"), lang("개발", "Build"), lang("인규", "Ingyu")],
                         [lang("3주", "W3"), lang("출시", "Launch"), lang("함께", "Team")]]
        let table = CanvasTable(id: BlockID(), origin: CGPoint(x: c.x + 50, y: c.y - 280), content: schedule)
        strokes.append(stroke(loop(CGPoint(x: c.x + 410, y: c.y - 129), 70, 26), color: red, width: 2.6))
        texts.append(text("let notes = try store.list()\n    .filter { $0.isFavorite }", CGPoint(x: c.x - 580, y: c.y + 180), width: 460, size: 20, code: true))
        texts.append(text(lang("즐겨찾기만 먼저 불러오기", "Load favorites first"), CGPoint(x: c.x - 80, y: c.y + 200), width: 300, size: 20))
        strokes += arrow(CGPoint(x: c.x - 90, y: c.y + 215), CGPoint(x: c.x - 120, y: c.y + 215), color: blue, width: 2.6, bend: 0)
        strokes.append(highlight(c.x + 260, c.y + 330, 300, color: pink))
        texts.append(text(lang("v0.2: 표 · 코드 블록 추가", "v0.2: tables and code blocks"), CGPoint(x: c.x + 260, y: c.y + 316), width: 340, size: 20))
        save(&note, store: store, drawing: PKDrawing(strokes: strokes), texts: texts, tables: [table], frames: frames)
    }

    /// A flowchart made with shape snapping.
    static func flowchart(store: NoteStore, folder: Folder) {
        var note = Note(title: lang("서비스 흐름도", "Service Flowchart"), kind: .infinite,
                        paper: PaperStyle(color: .ivory, pattern: .grid, spacing: .medium), folderID: folder.id)
        note.updatedAt = .now.addingTimeInterval(-1800)
        let c = center
        var strokes: [PKStroke] = []
        var texts: [CanvasText] = []
        let steps = [(lang("필기", "Write"), blue), (lang("자동 저장", "Autosave"), green), (lang("iCloud", "iCloud"), purple), (lang("다른 iPad", "Other iPad"), red)]
        for (i, step) in steps.enumerated() {
            let box = CGRect(x: c.x - 560 + CGFloat(i) * 300, y: c.y - 60, width: 200, height: 110)
            strokes.append(shape(i == 2 ? .ellipse(center: Point(x: box.midX, y: box.midY), radiusX: 110, radiusY: 62) : rect(box), color: step.1, width: 3.5))
            texts.append(text(step.0, CGPoint(x: box.minX + 20, y: box.midY - 16), width: 170, size: 24))
            if i < steps.count - 1 {
                strokes += arrow(CGPoint(x: box.maxX + 12, y: box.midY), CGPoint(x: box.maxX + 88, y: box.midY), color: ink, width: 3, bend: 0)
            }
        }
        strokes.append(shape(.polygon([Point(x: c.x - 160, y: c.y + 200), Point(x: c.x - 40, y: c.y + 280), Point(x: c.x - 160, y: c.y + 360),
                                       Point(x: c.x - 280, y: c.y + 280)]), color: Self.ink, width: 3))
        texts.append(text(lang("충돌?", "Conflict?"), CGPoint(x: c.x - 210, y: c.y + 264), width: 120, size: 22))
        strokes += arrow(CGPoint(x: c.x + 180, y: c.y + 70), CGPoint(x: c.x - 40, y: c.y + 260), color: ink, width: 3, bend: -0.2)
        strokes += arrow(CGPoint(x: c.x - 30, y: c.y + 290), CGPoint(x: c.x + 160, y: c.y + 330), color: green, width: 3, bend: 0.1)
        texts.append(text(lang("블록 단위로 합치기", "merge block by block"), CGPoint(x: c.x + 180, y: c.y + 310), width: 320, size: 22))
        strokes.append(stroke(line(CGPoint(x: c.x + 180, y: c.y + 346), CGPoint(x: c.x + 420, y: c.y + 348)), color: green, width: 2.4))
        texts.append(text(lang("노트가 동기화되는 과정", "How a note syncs"), CGPoint(x: c.x - 560, y: c.y - 200), width: 600, size: 34))
        strokes.append(highlight(c.x - 562, c.y - 168, 330, color: yellow))
        save(&note, store: store, drawing: PKDrawing(strokes: strokes), texts: texts)
    }

    /// A Cornell-style lab report with a table and a hand-drawn graph.
    static func labReport(store: NoteStore, folder: Folder) {
        var note = Note(title: lang("진자 실험 보고서", "Pendulum Lab"), kind: .page,
                        paper: PaperStyle(color: .white, pattern: .cornell, spacing: .medium), folderID: folder.id)
        note.pageSize = PageLayout.a4
        note.updatedAt = .now.addingTimeInterval(-3600 * 5)
        note.tags = [lang("실험", "lab")]
        var data = TableContent.empty(rows: 5, columns: 3, columnWidth: 120)
        data.fontSize = 15
        data.rows = [[lang("길이 (m)", "Length (m)"), lang("주기 (s)", "Period (s)"), "T²"],
                     ["0.25", "1.00", "1.00"], ["0.50", "1.42", "2.02"], ["0.75", "1.74", "3.03"], ["1.00", "2.01", "4.04"]]
        let table = CanvasTable(id: BlockID(), origin: CGPoint(x: 200, y: 160), content: data)
        // Axes, points and a fitted line.
        let o = CGPoint(x: 230, y: 500)
        var strokes: [PKStroke] = [
            stroke(line(o, CGPoint(x: o.x + 300, y: o.y)), color: ink, width: 3.2, wobble: 0.4),
            stroke(line(o, CGPoint(x: o.x, y: o.y - 160)), color: ink, width: 3.2, wobble: 0.4),
            stroke(line(CGPoint(x: o.x + 10, y: o.y - 7), CGPoint(x: o.x + 290, y: o.y - 146)), color: blue, width: 3, wobble: 0.3),
        ]
        for (i, y) in [37.0, 72, 107, 142].enumerated() {
            strokes.append(stroke(loop(CGPoint(x: o.x + 70 * CGFloat(i + 1), y: o.y - y), 5, 5), color: red, width: 3.2, wobble: 0.2))
        }
        strokes.append(highlight(200, 547, 300))
        let texts: [(page: Int, CanvasText)] = [
            (0, text(lang("진자 주기 측정", "Measuring a pendulum"), CGPoint(x: 200, y: 96), width: 360, size: 24)),
            (0, text(lang("목표\n\n측정값\n\n그래프", "Goal\n\nData\n\nGraph"), CGPoint(x: 40, y: 170), width: 120, size: 16)),
            (0, text(lang("T² ∝ L → 기울기 4π²/g", "T² ∝ L → slope 4π²/g"), CGPoint(x: 200, y: 535), width: 330, size: 18)),
            (0, text("g ≈ 9.8 m/s²", CGPoint(x: 250, y: 340), width: 150, size: 18)),
            (0, text("L", CGPoint(x: 540, y: 490), width: 30, size: 16)),
            (0, text("T²", CGPoint(x: 210, y: 318), width: 30, size: 16)),
            (0, text(lang("요약: 길이가 4배면 주기는 2배.", "Summary: 4× the length, 2× the period."), CGPoint(x: 40, y: 590), width: 500, size: 16)),
        ]
        savePages(&note, store: store, pageStrokes: [strokes, []], texts: texts, tables: [(0, table)])
    }

    static func weekly(store: NoteStore) {
        var note = Note(title: lang("이번 주 계획", "This Week"), kind: .infinite,
                        paper: PaperStyle(color: .mist, pattern: .lines, spacing: .medium))
        note.updatedAt = .now.addingTimeInterval(-3600 * 26)
        let c = center
        var plan = TableContent.empty(rows: 4, columns: 2, columnWidth: 220)
        plan.rows = [[lang("요일", "Day"), lang("할 일", "To do")], [lang("월", "Mon"), lang("선형대수 과제", "Algebra homework")],
                     [lang("수", "Wed"), lang("실험 보고서", "Lab report")], [lang("금", "Fri"), lang("앱 출시", "Ship the app")]]
        let table = CanvasTable(id: BlockID(), origin: CGPoint(x: c.x - 220, y: c.y - 120), content: plan)
        let strokes = [star(CGPoint(x: c.x + 260, y: c.y + 70), 16, color: red), highlight(c.x - 210, c.y + 82, 200, color: mint)]
        save(&note, store: store, drawing: PKDrawing(strokes: strokes), tables: [table])
    }

    static func vocabulary(store: NoteStore, folder: Folder) {
        var note = Note(title: lang("영어 단어장", "Vocabulary"), kind: .infinite,
                        paper: PaperStyle(color: .ivory, pattern: .lines, spacing: .wide), folderID: folder.id)
        note.updatedAt = .now.addingTimeInterval(-3600 * 50)
        let c = center
        let words = [("eigenvalue", lang("고유값", "λ")), ("diagonalize", lang("대각화하다", "make diagonal")),
                     ("pendulum", lang("진자", "swinging weight")), ("merge", lang("합치다", "combine"))]
        var texts: [CanvasText] = []
        var strokes: [PKStroke] = []
        for (i, word) in words.enumerated() {
            let y = c.y - 140 + CGFloat(i) * 70
            texts.append(text(word.0, CGPoint(x: c.x - 260, y: y), width: 220, size: 24))
            texts.append(text(word.1, CGPoint(x: c.x + 20, y: y), width: 240, size: 22))
            strokes.append(stroke(line(CGPoint(x: c.x - 30, y: y + 16), CGPoint(x: c.x + 5, y: y + 16), steps: 8), color: blue, width: 2.4))
        }
        strokes.append(highlight(c.x - 262, c.y - 124, 170))
        save(&note, store: store, drawing: PKDrawing(strokes: strokes), texts: texts)
    }
}
#endif
