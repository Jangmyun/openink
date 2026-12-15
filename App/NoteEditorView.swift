import OpenInkCore
import PencilKit
import PhotosUI
import SwiftUI

/// Loads a note from disk and shows its editor.
struct NoteEditorView: View {
    let id: UUID
    let library: Library
    /// Called when the note no longer exists (not even in Recently Deleted).
    var onMissing: (() -> Void)? = nil

    @State private var document: NoteDocument?
    @State private var textDocument: TextDocumentModel?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let textDocument {
                TextDocumentEditorView(model: textDocument, library: library)
            } else if let document {
                NoteEditorContent(document: document, library: library)
            } else if let loadError {
                ContentUnavailableView("노트를 열 수 없습니다", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .task(id: id) {
            guard document == nil, textDocument == nil else { return }
            // Two editors on one note would overwrite each other's saves. An editor
            // just closed on it (a tab switch, a split) is let go after its last save.
            for _ in 0..<60 where library.openNotes.contains(id) {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if library.openNotes.contains(id) {
                loadError = String(localized: "이 노트는 다른 창에서 열려 있습니다.")
                return
            }
            // A window restored by the system may outlive its note.
            guard library.notes.contains(where: { $0.id == id }) else {
                if library.trash.contains(where: { $0.note.id == id }) {
                    loadError = String(localized: "이 노트는 최근 삭제됨에 있습니다. 라이브러리에서 복원할 수 있습니다.")
                } else {
                    loadError = String(localized: "이 노트는 삭제되었거나 찾을 수 없습니다.")
                    onMissing?()
                }
                return
            }
            do {
                #if DEBUG
                let started = ContinuousClock.now
                #endif
                // Decoding a large note takes a while; keep the main thread free (a spinner shows meanwhile).
                let store = library.store
                let note = try await Task.detached(priority: .userInitiated) { try store.load(id) }.value
                #if DEBUG
                if DebugLaunch.stress != nil { DebugStress.log("decode note.json", since: started) }
                #endif
                if note.kind == .document {
                    textDocument = TextDocumentModel(note: note, store: library.store) { [library] meta in
                        library.didSave(meta)
                    }
                    return
                }
                document = NoteDocument(note: note, store: library.store) { [library] meta in
                    library.didSave(meta)
                }
                #if DEBUG
                if DebugLaunch.stress != nil { DebugStress.log("load + document", since: started) }
                #endif
            } catch NoteError.newerFormat {
                loadError = String(localized: "이 노트는 더 새로운 버전의 OpenInk에서 저장되었습니다. 앱을 업데이트한 뒤 열어 주세요.")
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

private struct NoteEditorContent: View {
    @Bindable var document: NoteDocument
    @Bindable var library: Library
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsPaperSettings = false
    @State private var tools = ToolController()
    @State private var audio = NoteAudio()
    @State private var confirmsPageDelete = false
    @State private var showsPages = false
    /// The pages panel opens with its search field active.
    @State private var pagesSearching = false
    @State private var viewCommand: CanvasViewCommand?
    @State private var photo: PhotosPickerItem?
    @State private var picksPhoto = false
    @State private var excerpting = false
    @State private var framing = false
    @State private var editingTable: BlockID?
    @State private var editingMath: BlockID?
    @State private var editingItem: BlockID?
    @State private var editingImage: BlockID?
    @State private var renamingFrame: BlockID?
    @State private var frameTitle = ""
    @State private var showsZoomWindow = false
    @State private var minimap = MinimapModel()
    @AppStorage("showsMinimap") private var storedShowsMinimap = false
    @State private var minimapForced = false
    private var showsMinimap: Bool { storedShowsMinimap || minimapForced }
    /// Live zoom while pinching.
    @State private var zoom: CGFloat?

    /// Ink colors as PencilKit shows them on this paper.
    private func displayColor(_ hex: String) -> UIColor {
        let color = UIColor(hexRGBA: hex) ?? .black
        return document.paper.isDark ? PKInkingTool.convertColor(color, from: .light, to: .dark) : color
    }

    /// `rect` in screen points over the canvas → canvas points.
    private func canvasRegion(_ rect: CGRect) -> CGRect? {
        guard let canvas = tools.canvas else { return nil }
        let zoom = canvas.zoomScale
        return CGRect(x: (rect.minX + canvas.contentOffset.x) / zoom, y: (rect.minY + canvas.contentOffset.y) / zoom,
                      width: rect.width / zoom, height: rect.height / zoom)
    }

    /// Copies what's inside `rect` (screen points over the canvas) as an image.
    private func excerpt(_ rect: CGRect) {
        guard let region = canvasRegion(rect) else { return }
        let snapshot = document.snapshot
        Task {
            let image = await Task.detached(priority: .userInitiated) { snapshot.image(of: region) }.value
            UIPasteboard.general.image = image
            tools.notify(String(localized: "발췌한 영역을 복사했습니다"), symbol: "crop")
        }
    }

    private func pasteImage() {
        guard let image = UIPasteboard.general.image else { return }
        document.addImage(image, at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000))
    }

    /// A frame of a standard size in the middle of the screen, shown whole.
    private func addFrame(_ preset: FramePreset) {
        guard let canvas = tools.canvas else { return }
        let center = canvas.visibleCenter
        let size = preset.size
        let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        document.addFrame(rect)
        viewCommand = CanvasViewCommand(kind: .fit(rect.insetBy(dx: -30, dy: -50)))
    }

    private func focus(frame id: BlockID) {
        guard let frame = document.frames.first(where: { $0.id == id }) else { return }
        // Room for the title tab above the frame.
        viewCommand = CanvasViewCommand(kind: .fit(CGRect(frame.rect).insetBy(dx: -30, dy: -50)))
    }

    /// Frames of an infinite note: go to one, or share it alone.
    private var frameMenu: some View {
        Menu {
            ForEach(document.frames) { frame in
                Menu(frame.title) {
                    Button { focus(frame: frame.id) } label: {
                        Label("프레임으로 이동", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    if let export = document.frameExport(frame.id) {
                        ShareLink(item: export.pdf, preview: SharePreview(frame.title, image: Image(systemName: "doc.richtext"))) {
                            Label("PDF로 내보내기", systemImage: "doc.richtext")
                        }
                        ShareLink(item: export.png, preview: SharePreview(frame.title, image: Image(systemName: "photo"))) {
                            Label("이미지로 내보내기", systemImage: "photo")
                        }
                    }
                }
            }
        } label: {
            Label("프레임", systemImage: "rectangle.dashed")
        }
    }

    private var tableSheet: Binding<TableSelection?> {
        Binding(get: { editingTable.map(TableSelection.init) }, set: { editingTable = $0?.id })
    }

    @ViewBuilder
    private func tableEditor(_ selection: TableSelection) -> some View {
        if let table = document.tables.first(where: { $0.id == selection.id }) {
            TableEditorView(table: table.content) { content in
                document.setTable(selection.id, content)
            } onDelete: {
                document.deleteTable(selection.id)
            }
        }
    }

    private var mathSheet: Binding<MathSelection?> {
        Binding(get: { editingMath.map(MathSelection.init) }, set: { editingMath = $0?.id })
    }

    @ViewBuilder
    private func mathEditor(_ selection: MathSelection) -> some View {
        if let math = document.maths.first(where: { $0.id == selection.id }) {
            MathEditorView(content: math.content, dark: document.paper.isDark) { content in
                document.setMath(selection.id, content)
            } onDelete: {
                document.deleteMath(selection.id)
            }
        }
    }

    private var imageSheet: Binding<ImageEditSelection?> {
        Binding(get: { editingImage.map(ImageEditSelection.init) }, set: { editingImage = $0?.id })
    }

    @ViewBuilder
    private func imageEditor(_ selection: ImageEditSelection) -> some View {
        if let image = document.images.first(where: { $0.id == selection.id }) {
            ImageEditorView(picture: UIImage(contentsOfFile: document.imageURL(image.file).path(percentEncoded: false)),
                            frameSize: image.frame.size, edits: image.edits) { edits in
                document.setImageEdits(selection.id, edits)
            } onDelete: {
                document.deleteImage(selection.id)
            }
        }
    }

    private var itemSheet: Binding<ItemSelection?> {
        Binding(get: { editingItem.map(ItemSelection.init) }, set: { editingItem = $0?.id })
    }

    @ViewBuilder
    private func itemEditor(_ selection: ItemSelection) -> some View {
        if let item = document.items.first(where: { $0.id == selection.id }) {
            switch item.content {
            case .graph(let graph):
                GraphEditorView(graph: graph, dark: document.paper.isDark) { graph in
                    document.setItem(selection.id, .graph(graph))
                } onDelete: {
                    document.deleteItem(selection.id)
                }
            case .chart(let chart):
                ChartEditorView(chart: chart, dark: document.paper.isDark) { chart in
                    document.setItem(selection.id, .chart(chart))
                } onDelete: {
                    document.deleteItem(selection.id)
                }
            case .diagram(let diagram):
                DiagramEditorView(diagram: diagram, dark: document.paper.isDark) { diagram, shift in
                    document.setItem(selection.id, .diagram(diagram), shift: shift)
                } onDelete: {
                    document.deleteItem(selection.id)
                }
            case .sticky(let sticky):
                StickyEditorView(sticky: sticky) { sticky in
                    document.setItem(selection.id, .sticky(sticky))
                } onDelete: {
                    document.deleteItem(selection.id)
                }
            case .stamp(let stamp):
                StampEditorView(stamp: stamp) { changed in
                    // Resized around its center.
                    let shift = CGPoint(x: (changed.size - stamp.size) / 2, y: (changed.size - stamp.size) / 2)
                    document.setItem(selection.id, .stamp(changed), shift: shift)
                } onDelete: {
                    document.deleteItem(selection.id)
                }
            }
        }
    }

    /// `-debugUI` values that drive the editor (DEBUG builds read them; release builds never set them).
    private func runDebugUI() async {
        if DebugLaunch.ui == "minimap" {
            // For this launch only: @AppStorage would save it.
            minimapForced = true
        }
        if DebugLaunch.ui == "zoomWindow" || DebugLaunch.ui == "eraserWidth" {
            try? await Task.sleep(for: .milliseconds(1000))
            showsZoomWindow = true
        }
        if DebugLaunch.ui == "text" {
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            document.addText(at: CGPoint(x: center.x, y: center.y - 200))
            if let id = document.editingText { document.changeText(id, to: "회의 메모\n· 다음 주 금요일까지 시안 공유\n· OpenInk 텍스트 상자 테스트") }
            if let id = document.editingText { document.setTextFontSize(id, 30) }
            document.addText(at: CGPoint(x: center.x, y: center.y + 150))
            if let id = document.editingText { document.changeText(id, to: "편집 중인 상자") }
        }
        if DebugLaunch.ui == "table" || DebugLaunch.ui == "tableEdit" {
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            let id = document.addTable(at: CGPoint(x: center.x, y: center.y - 250))
            var content = TableContent.empty(rows: 3, columns: 3)
            content.rows = [["과목", "요일", "강의실"], ["선형대수", "월·수", "공학관 301"], ["확률과 통계", "화·목", "자연관 112"]]
            document.setTable(id, content)
            if DebugLaunch.ui == "tableEdit" { editingTable = id }
        }
        if DebugLaunch.ui == "codeBox" {
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            document.addText(at: CGPoint(x: center.x, y: center.y - 250))
            if let id = document.editingText {
                document.changeText(id, to: "func greet(_ name: String) -> String {\n    \"Hello, \\(name)!\"\n}")
                document.setTextStyle(id, .code)
                document.endText(id)
            }
        }
        if DebugLaunch.ui == "math" || DebugLaunch.ui == "mathCanvas" {
            // Formulas on the canvas; `math` then opens the editor on the first.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            let first = document.addMath(at: CGPoint(x: center.x, y: center.y - 220))
            document.addMath(at: CGPoint(x: center.x - 200, y: center.y), latex: #"\int_{0}^{\infty} e^{-x^2}\, dx = \frac{\sqrt{\pi}}{2}"#)
            document.addMath(at: CGPoint(x: center.x + 220, y: center.y + 200),
                             latex: #"A = \begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}, \quad \det A = -2"#)
            document.addMath(at: CGPoint(x: center.x - 220, y: center.y + 220), latex: #"\sum_{k=1}^{n} k = \frac{n(n+1)}{2}"#)
            if DebugLaunch.ui == "math" {
                try? await Task.sleep(for: .milliseconds(500))
                editingMath = first
            }
        }
        if DebugLaunch.ui == "graph" || DebugLaunch.ui == "graphEdit" {
            // Two graphs; graphEdit opens the first's editor.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            var parabola = GraphContent(functions: [.init(expression: "x^2 - 3x + 1", color: GraphContent.colors[0]),
                                                    .init(expression: "2sin(x)", color: GraphContent.colors[1])],
                                        xMin: -4, xMax: 6, yMin: -4, yMax: 8)
            parabola.width = 520
            let first = document.addItem(.graph(parabola), at: CGPoint(x: center.x - 200, y: center.y - 120), undoName: "graph")
            document.addItem(.graph(GraphContent(functions: [.init(expression: "1/x", color: GraphContent.colors[2]),
                                                             .init(expression: "tan(x)", color: GraphContent.colors[3])],
                                                 xMin: -5, xMax: 5, yMin: -5, yMax: 5, width: 360, height: 300)),
                             at: CGPoint(x: center.x + 280, y: center.y + 180), undoName: "graph")
            if DebugLaunch.ui == "graphEdit" {
                try? await Task.sleep(for: .milliseconds(500))
                editingItem = first
            }
        }
        if DebugLaunch.ui == "chart" || DebugLaunch.ui == "chartEdit" {
            // A bar, a line and a pie chart; chartEdit opens the first's editor.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            var bar = ChartContent.starter
            bar.title = "월별 공부 시간"
            let first = document.addItem(.chart(bar), at: CGPoint(x: center.x - 250, y: center.y - 170), undoName: "chart")
            var line = ChartContent.starter
            line.kind = .line
            line.title = "점수 추이"
            document.addItem(.chart(line), at: CGPoint(x: center.x + 250, y: center.y - 170), undoName: "chart")
            var pie = ChartContent(kind: .pie, title: "시간 배분", data: TableContent(columnWidths: [120, 100],
                                   rows: [["", "시간"], ["수학", "5"], ["영어", "3"], ["과학", "2"]]))
            pie.width = 360
            document.addItem(.chart(pie), at: CGPoint(x: center.x, y: center.y + 200), undoName: "chart")
            if DebugLaunch.ui == "chartEdit" {
                try? await Task.sleep(for: .milliseconds(500))
                editingItem = first
            }
        }
        if DebugLaunch.ui == "diagram" || DebugLaunch.ui == "diagramEdit" {
            // A mind map and a flowchart; diagramEdit opens the mind map's editor.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            var map = DiagramContent.mindMap()
            if let first = map.children(of: map.nodes[0].id).first {
                map.addChild(of: first, text: "세부 A")
                map.addChild(of: first, text: "세부 B")
            }
            map.addChild(of: map.nodes[0].id, text: "생각 3")
            map.layOutTree()
            let first = document.addItem(.diagram(map), at: CGPoint(x: center.x - 220, y: center.y), undoName: "diagram")
            var flow = DiagramContent.flowchart()
            if let step = flow.nodes.dropFirst().first {
                flow.nodes[1].text = "입력 확인"
                let check = flow.addNext(after: step.id, text: "올바른가?", shape: .diamond)
                if let check { flow.connect(check, step.id, arrow: true) }
            }
            document.addItem(.diagram(flow), at: CGPoint(x: center.x + 330, y: center.y), undoName: "diagram")
            if DebugLaunch.ui == "diagramEdit" {
                try? await Task.sleep(for: .milliseconds(500))
                editingItem = first
            }
        }
        #if DEBUG
        if DebugLaunch.fuzzAudio != nil { DebugFuzzAudio.editor = (document, audio, tools) }
        if DebugLaunch.ui == "exportCompare" {
            await DebugExportCompare.run(document: document, tools: tools)
        }
        if DebugLaunch.ui == "imageEdit" {
            await DebugImageEdit.run(document: document, store: library.store,
                                     center: { tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000) })
        }
        if DebugLaunch.ui == "audioSync" {
            await DebugAudio.run(document: document, audio: audio, tools: tools, store: library.store)
        }
        if DebugLaunch.ui == "audioInterrupt" {
            await DebugAudio.runInterruptions(document: document, audio: audio)
        }
        if DebugLaunch.ui == "audioCrash" {
            await DebugAudio.runCrash(document: document, audio: audio)
        }
        if DebugLaunch.ui == "audioRecover" {
            await DebugAudio.runRecover(document: document, audio: audio, store: library.store)
        }
        if DebugLaunch.ui == "audioSaveFail" {
            await DebugAudio.runSaveFailure(document: document, audio: audio, store: library.store)
        }
        if DebugLaunch.ui == "audioCrashAfterStop" {
            await DebugAudio.runCrashAfterStop(document: document, audio: audio)
        }
        if DebugLaunch.ui == "audioBackground" {
            await DebugAudio.runBackground(document: document, audio: audio)
        }
        if DebugLaunch.ui == "audioLowSpace" {
            await DebugAudio.runLowSpace(document: document, audio: audio)
        }
        if DebugLaunch.ui == "audioOverlay" {
            await DebugAudio.runOverlay(document: document, audio: audio, tools: tools)
        }
        if DebugLaunch.ui == "audioPanel" {
            await DebugAudio.openPanel(document: document, audio: audio, tools: tools)
        }
        if DebugLaunch.ui == "imageEditor" {
            // An edited, turned picture, then its editor.
            try? await Task.sleep(for: .milliseconds(1200))
            document.addImage(DebugImageEdit.sample(), at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000))
            if let id = document.selectedImage {
                document.setImageEdits(id, ImageEdits(crop: Rect(x: 0.2, y: 0.1, width: 0.6, height: 0.8), opacity: 0.8, rotation: 12,
                                                      border: ImageBorder(color: ImageBorder.colors[2], width: 4), cornerRadius: 0.1))
                try? await Task.sleep(for: .milliseconds(500))
                editingImage = id
                let titles = [String(localized: "사진 편집"), String(localized: "자르기 초기화"), String(localized: "모서리를 끌어 자르기"),
                              String(localized: "불투명도"), String(localized: "테두리"), String(localized: "얇게"),
                              String(localized: "모서리 둥글기"), String(localized: "사진 회전"), String(localized: "편집"),
                              String(localized: "파랑"), String(localized: "빨강"), String(localized: "주황")]
                print("[OpenInk] image editor open: \(titles.joined(separator: " | "))")
            }
        }
        #endif
        if DebugLaunch.ui == "sticky" || DebugLaunch.ui == "blockTapMenu" {
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            for (i, text) in ["시험 범위\n3장–5장", "과제 금요일까지", "질문: 고유벡터?"].enumerated() {
                document.addItem(.sticky(StickyContent(text: text, color: StickyContent.colors[i])),
                                 at: CGPoint(x: center.x - 240 + Double(i) * 240, y: center.y), undoName: "sticky")
            }
        }
        if DebugLaunch.ui == "stamp" {
            // Three sticky notes marked with stamps of every size, and the stamp tool.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            for (i, text) in ["안 A: 주 4일", "안 B: 유연 근무", "안 C: 현행 유지"].enumerated() {
                let note = CGPoint(x: center.x - 240 + Double(i) * 240, y: center.y)
                document.addItem(.sticky(StickyContent(text: text, color: StickyContent.colors[i])), at: note, undoName: "sticky")
                for (j, symbol) in StampContent.symbols.prefix(3 - i).enumerated() {
                    document.stamp(StampContent(symbol: symbol, size: StampContent.sizes[j]),
                                   at: CGPoint(x: note.x - 60 + Double(j) * 50, y: note.y + 120))
                }
            }
            tools.select(.stamp)
        }
        if DebugLaunch.ui == "tape" || DebugLaunch.ui == "tapeLasso" || DebugLaunch.ui == "tapeShape" || DebugLaunch.ui == "tapeErase" {
            // A sticky note of answers, two tapes over it (one revealed), and the tape tool.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            document.addItem(.sticky(StickyContent(text: "정답: 42\n풀이: 6 × 7", color: StickyContent.colors[0])),
                             at: center, undoName: "sticky")
            document.addTape(through: [CGPoint(x: center.x - 90, y: center.y - 40), CGPoint(x: center.x + 90, y: center.y - 38)],
                             width: 30, color: TapeContent.colors[0])
            document.addTape(through: [CGPoint(x: center.x - 90, y: center.y + 10), CGPoint(x: center.x + 90, y: center.y + 12)],
                             width: 30, color: TapeContent.colors[1])
            if let id = document.tapes.last?.id { document.toggleTape(id) }
            if DebugLaunch.ui == "tapeErase" {
                document.stamp(StampContent(symbol: "⭐️", size: 60), at: CGPoint(x: center.x + 150, y: center.y + 120))
            }
            tools.select(DebugLaunch.ui == "tapeLasso" ? .lasso : .tape)
        }
        if DebugLaunch.ui == "database" || DebugLaunch.ui == "databaseEdit" {
            // A table as a database: checkbox, number, date and choice columns, sorted by score.
            try? await Task.sleep(for: .milliseconds(1200))
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            let id = document.addTable(at: center)
            var table = TableContent(columnWidths: [140, 70, 90, 140, 110], rows: [
                ["과제", "완료", "점수", "마감", "상태"],
                ["선형대수 3장", "1", "92", "2026-12-10", "끝"],
                ["물리 실험 보고서", "", "", "2026-12-12", "진행"],
                ["영어 에세이", "1", "78", "2026-12-08", "끝"],
                ["OS 과제", "", "85", "2026-12-15", "시작"],
            ])
            table.setType(.checkbox, of: 1)
            table.setType(.number, of: 2)
            table.setType(.date, of: 3)
            table.setType(.choice, of: 4)
            table.setChoices(["시작", "진행", "끝"], of: 4)
            table.sort(by: 2, ascending: false)
            document.setTable(id, table)
            if DebugLaunch.ui == "databaseEdit" {
                try? await Task.sleep(for: .milliseconds(500))
                editingTable = id
            }
        }
        if DebugLaunch.ui == "lassoObjects" {
            // A picture and a text box among the ink, for the lasso to take along.
            try? await Task.sleep(for: .milliseconds(1200))
            let sample = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { context in
                UIColor.systemTeal.setFill(); context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            }
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            document.addImage(sample, at: CGPoint(x: center.x - 250, y: center.y + 220))
            document.addText(at: CGPoint(x: center.x + 80, y: center.y + 200))
            if let id = document.editingText {
                document.changeText(id, to: "lasso text")
                document.endText(id)
            }
        }
        if DebugLaunch.ui == "image" {
            try? await Task.sleep(for: .milliseconds(1200))
            let sample = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).image { context in
                UIColor.systemTeal.setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
                UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: 200, y: 100, width: 200, height: 200)).fill()
            }
            let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
            document.addImage(sample, at: center)
        }
        if DebugLaunch.ui == "fit" {
            try? await Task.sleep(for: .milliseconds(1200))
            viewCommand = CanvasViewCommand(kind: .fitInk)
        }
        if DebugLaunch.ui == "jump" {
            try? await Task.sleep(for: .milliseconds(1200))
            document.jump(toPage: document.pageCount - 1)
        }
        if DebugLaunch.ui == "find" {
            try? await Task.sleep(for: .milliseconds(700))
            pagesSearching = true
            showsPages = true
        }
        if DebugLaunch.ui == "pages" || DebugLaunch.ui == "pagesBookmarks" || DebugLaunch.ui == "pagesOutline" {
            try? await Task.sleep(for: .milliseconds(700))
            showsPages = true
        }
        if DebugLaunch.ui == "excerpt" {
            // Excerpt the middle of the screen, then paste it.
            try? await Task.sleep(for: .milliseconds(900))
            if let canvas = tools.canvas {
                let b = canvas.bounds
                excerpt(CGRect(x: b.midX - 250, y: b.midY - 150, width: 500, height: 300))
                try? await Task.sleep(for: .milliseconds(800))
                pasteImage()
            }
        }
        if DebugLaunch.ui == "frames" || DebugLaunch.ui == "frameMove" || DebugLaunch.ui == "frameResize" || DebugLaunch.ui == "frameMenu" {
            // A frame around the middle of the screen; frameMove then moves it with its ink.
            try? await Task.sleep(for: .milliseconds(900))
            if let canvas = tools.canvas, document.frames.isEmpty {
                let c = canvas.visibleCenter
                document.addFrame(CGRect(x: c.x - 380, y: c.y - 260, width: 760, height: 520))
                document.addFrame(CGRect(x: c.x + 420, y: c.y - 260, width: 300, height: 300))
            }
            if DebugLaunch.ui == "frameMove", let id = document.frames.first?.id {
                try? await Task.sleep(for: .milliseconds(1200))
                document.moveFrame(id, by: CGPoint(x: -150, y: 220))
                // Then again after the first move was saved: the ink must follow every time.
                func report(_ step: String) {
                    let frame = document.frames.first { $0.id == id }.map { CGRect($0.rect) } ?? .null
                    let canvasInside = tools.canvas?.drawing.strokes.filter { frame.contains(CGPoint(x: $0.renderBounds.midX, y: $0.renderBounds.midY)) }.count ?? -1
                    let documentInside = document.snapshot.drawing.strokes.filter { frame.contains(CGPoint(x: $0.renderBounds.midX, y: $0.renderBounds.midY)) }.count
                    print("[OpenInk] frameMove \(step): frame \(frame.origin), strokes inside: canvas \(canvasInside), document \(documentInside)")
                }
                report("after 1st")
                for step in ["2nd", "3rd"] {
                    try? await Task.sleep(for: .milliseconds(2500))
                    document.moveFrame(id, by: CGPoint(x: 120, y: -80))
                    try? await Task.sleep(for: .milliseconds(300))
                    report("after \(step)")
                }
            }
            if DebugLaunch.ui == "frameResize", let id = document.frames.last?.id {
                try? await Task.sleep(for: .milliseconds(1200))
                document.resizeFrame(id, to: CGSize(width: 500, height: 200))
            }
            if DebugLaunch.ui == "frameMenu", let id = document.frames.first?.id {
                try? await Task.sleep(for: .milliseconds(600))
                frameTitle = document.frames.first?.title ?? ""
                renamingFrame = id
            }
        }
        if DebugLaunch.ui == "framePreset" {
            try? await Task.sleep(for: .milliseconds(900))
            addFrame(.a4Portrait)
        }
        if DebugLaunch.ui == "frameOverlay" {
            try? await Task.sleep(for: .milliseconds(700))
            framing = true
        }
        if DebugLaunch.ui == "frameExport" {
            // Exports the first frame and logs the PDF page and PNG sizes.
            try? await Task.sleep(for: .milliseconds(900))
            if let canvas = tools.canvas, document.frames.isEmpty {
                let c = canvas.visibleCenter
                document.addFrame(CGRect(x: c.x - 380, y: c.y - 260, width: 760, height: 520))
            }
            if let id = document.frames.first?.id, let export = document.frameExport(id),
               let snapshot = export.pdf.snapshot() {
                let url = try? await Task.detached { try snapshot.writePDF() }.value
                let page = url.flatMap { CGPDFDocument($0 as CFURL)?.page(at: 1)?.getBoxRect(.mediaBox) }
                let png = await Task.detached { snapshot.png(page: nil) }.value
                let image = png.flatMap(UIImage.init(data:))
                let pdfName = url?.lastPathComponent ?? "nil"
                let pageSize = page.map { "\($0.size)" } ?? "nil"
                let pngSize = image.map { "\($0.size)" } ?? "nil"
                print("[OpenInk] frame export: pdf \(pdfName) page \(pageSize), png \(pngSize)")
                if let png { try? png.write(to: URL.temporaryDirectory.appending(path: "frame.png")) }
            }
        }
        if DebugLaunch.ui == "excerptOverlay" {
            try? await Task.sleep(for: .milliseconds(700))
            excerpting = true
        }
        #if DEBUG
        if DebugLaunch.stress != nil, DebugLaunch.ui == "stress" {
            try? await Task.sleep(for: .seconds(2))
            print("[OpenInk] stress opened: memory \(DebugStress.memoryMB()) MB")
            if let canvas = tools.canvas { await DebugStress.measurePan(canvas) }
        }
        #endif
        if DebugLaunch.ui == "bookmark" {
            try? await Task.sleep(for: .milliseconds(700))
            document.toggleBookmark(document.visiblePage)
        }
        if DebugLaunch.ui == "pdfEdit" {
            // Blank page after page 1, then the last page moved to the front.
            try? await Task.sleep(for: .milliseconds(700))
            document.toggleBookmark(0)   // should stay on 1강
            document.insertPage(after: 0)
            document.movePage(document.pageCount - 1, to: 0)
            showsPages = true
        }
    }

    var body: some View {
        EditorToolbarHost(tools: tools, paper: document.paper) {
            InfiniteCanvasView(
                initialDrawing: document.initialDrawing, paper: document.paper, pages: document.pages, pdf: document.pdf,
                tool: tools.pkTool, tools: tools, replacement: document.replacement, pageJump: document.pageJump,
                viewCommand: viewCommand, onZoom: { zoom = $0 },
                images: document.images, selectedImage: document.selectedImage, imageURL: document.imageURL,
                onSelectImage: { document.selectedImage = $0 },
                onChangeImage: { document.moveImage($0, to: $1) },
                onDeleteImage: { document.deleteImage($0) },
                onCommitImage: { document.imageMoved($0, from: $1) },
                onEditImage: { editingImage = $0 },
                onRotateImage: { document.rotateImage($0, to: $1) },
                onImageRotated: { document.imageRotated($0, from: $1) },
                texts: document.texts, editingText: document.editingText,
                onEditText: { document.editText($0) },
                onChangeText: { document.changeText($0, to: $1) },
                onMoveText: { document.moveText($0, to: $1) },
                onTextFontSize: { document.setTextFontSize($0, $1) },
                onTextStyle: { document.setTextStyle($0, $1) },
                onEndText: { document.endText($0) },
                onVisiblePage: { document.visiblePageChanged($0) },
                zoomWindow: showsZoomWindow,
                minimap: showsMinimap && document.pages == nil ? minimap : nil,
                tables: document.tables,
                onOpenTable: { editingTable = $0 },
                onMoveTable: { document.moveTable($0, to: $1) },
                onTableMoved: { document.tableMoved($0, from: $1) },
                maths: document.maths,
                onOpenMath: { editingMath = $0 },
                onMoveMath: { document.moveMath($0, to: $1) },
                onMathMoved: { document.mathMoved($0, from: $1) },
                items: document.items,
                onOpenItem: { editingItem = $0 },
                onMoveItem: { document.moveItem($0, to: $1) },
                onItemMoved: { document.itemMoved($0, from: $1) },
                tapes: document.tapes,
                onAddTape: { document.addTape(through: $0, width: $1, color: $2) },
                onReshapeTape: { document.reshapeTape($0, through: $1) },
                onToggleTape: { document.toggleTape($0) },
                onEraseTapes: { document.eraseMarks($0) },
                onStamp: { document.stamp(StampContent(symbol: tools.settings.stamp.symbol, size: tools.settings.stamp.size), at: $0) },
                frames: document.frames,
                frameActions: FrameActions(
                    move: { document.moveFrame($0, by: $1) },
                    resize: { document.resizeFrame($0, to: $1) },
                    rename: { id in
                        frameTitle = document.frames.first { $0.id == id }?.title ?? ""
                        renamingFrame = id
                    },
                    delete: { document.deleteFrame($0) },
                    focus: { focus(frame: $0) }
                ),
                onTransformObjects: { document.transformObjects($0, by: $1) },
                onDeleteObjects: { document.deleteObjects($0) },
                onPaste: { content, point in
                    switch content {
                    case .image(let image):
                        let count = document.images.count
                        document.addImage(image, at: point)
                        return document.images.count > count
                    case .text(let text):
                        return document.pasteText(text, at: point) != nil
                    }
                }
            ) { drawing in
                document.drawingChanged(drawing)
            }
            .overlay {
                if let location = tools.paletteLocation {
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.001)
                            .onTapGesture { tools.paletteLocation = nil }
                        QuickPalette(tools: tools, displayColor: displayColor)
                            .position(x: location.x, y: location.y - 70)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .animation(.snappy(duration: 0.2), value: tools.paletteLocation)
            .overlay(alignment: .top) {
                if let zoom {
                    Text("\(Int((zoom * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: .capsule)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: zoom == nil)
            .overlay(alignment: .bottomTrailing) {
                if showsMinimap && document.pages == nil && !showsZoomWindow {
                    MinimapView(model: minimap, paper: document.paper) { point in
                        viewCommand = CanvasViewCommand(kind: .center(point))
                    }
                    .padding(16)
                }
            }
            .overlay {
                if excerpting {
                    ExcerptOverlay { rect in
                        excerpt(rect)
                        excerpting = false
                    } onCancel: {
                        excerpting = false
                    }
                } else if framing {
                    ExcerptOverlay(prompt: "프레임으로 만들 영역을 끌어서 고르세요", symbol: "rectangle.dashed") { rect in
                        if let region = canvasRegion(rect) { document.addFrame(region) }
                        framing = false
                    } onCancel: {
                        framing = false
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if document.pages != nil {
                    // Tap for the page overview.
                    Button { showsPages = true } label: {
                        HStack(spacing: 4) {
                            if document.bookmarks.contains(document.visiblePage) {
                                Image(systemName: "bookmark.fill").foregroundStyle(.red)
                            }
                            Text("\(document.visiblePage + 1) / \(document.pageCount)")
                        }
                        .font(.footnote.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 16)
                    .accessibilityLabel("\(document.pageCount)페이지 중 \(document.visiblePage + 1)페이지")
                    .accessibilityHint("페이지 목록 열기")
                }
            }
            // Gesture feedback sits on the canvas, below the tool bar.
            .overlay(alignment: .top) {
                if let feedback = tools.feedback {
                    Label(feedback.text, systemImage: feedback.symbol)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .id(feedback.id)
                        .allowsHitTesting(false)
                }
            }
            .animation(.snappy(duration: 0.25), value: tools.feedback)
            // Recordings (0031): tap-to-seek mode, then the player.
            .overlay {
                if audio.jumpsFromInk && audio.showsPanel { InkJumpOverlay(audio: audio) }
            }
            .overlay(alignment: .bottom) {
                if audio.showsPanel {
                    AudioPanel(audio: audio, document: document)
                        .padding(.horizontal, 16)
                        .padding(.bottom, document.pages != nil ? 56 : 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: audio.showsPanel)
            .ignoresSafeArea(edges: .bottom)
        }
        .navigationTitle($document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                RecordControls(audio: audio)
            }
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: Binding(get: { audio.showsPanel }, set: { $0 ? (audio.showsPanel = true) : audio.close() })) {
                    Label("녹음 목록", systemImage: "waveform")
                }
                .toggleStyle(.button)
                .accessibilityHint("녹음을 재생하고 받아쓰기를 봅니다")
            }
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $showsZoomWindow) {
                    Label("확대 필기창", systemImage: "rectangle.and.pencil.and.ellipsis")
                }
                .toggleStyle(.button)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        document.addText(at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000))
                    } label: {
                        Label("텍스트 상자", systemImage: "character.textbox")
                    }
                    Button { picksPhoto = true } label: {
                        Label("사진", systemImage: "photo")
                    }
                    Button {
                        editingTable = document.addTable(at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000))
                    } label: {
                        Label("표", systemImage: "tablecells")
                    }
                    Button {
                        editingMath = document.addMath(at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000))
                    } label: {
                        Label("수식", systemImage: "function")
                    }
                    Button {
                        editingItem = document.addItem(.graph(.starter), at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000),
                                                       undoName: String(localized: "그래프 넣기"))
                    } label: {
                        Label("함수 그래프", systemImage: "chart.xyaxis.line")
                    }
                    Button {
                        editingItem = document.addItem(.chart(.starter), at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000),
                                                       undoName: String(localized: "차트 넣기"))
                    } label: {
                        Label("차트", systemImage: "chart.bar")
                    }
                    Button {
                        editingItem = document.addItem(.diagram(.mindMap(topic: String(localized: "주제"),
                                                                                         ideas: [String(localized: "생각 1"), String(localized: "생각 2")])), at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000),
                                                       undoName: String(localized: "마인드맵 넣기"))
                    } label: {
                        Label("마인드맵", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    Button {
                        editingItem = document.addItem(.diagram(.flowchart(start: String(localized: "시작"), step: String(localized: "처리"),
                                                                                           end: String(localized: "끝"))), at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000),
                                                       undoName: String(localized: "순서도 넣기"))
                    } label: {
                        Label("순서도", systemImage: "flowchart")
                    }
                    Button {
                        let colors = StickyContent.colors
                        let count = document.items.filter { if case .sticky = $0.content { true } else { false } }.count
                        editingItem = document.addItem(.sticky(StickyContent(color: colors[count % colors.count])),
                                                       at: tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000),
                                                       undoName: String(localized: "스티커 메모 넣기"))
                    } label: {
                        Label("스티커 메모", systemImage: "note.text")
                    }
                    if document.pages == nil {
                        Menu {
                            Button { framing = true } label: {
                                Label("영역을 끌어서 만들기", systemImage: "rectangle.dashed")
                            }
                            Divider()
                            ForEach(FramePreset.allCases) { preset in
                                Button { addFrame(preset) } label: {
                                    Label(preset.label, systemImage: preset.symbol)
                                }
                            }
                        } label: {
                            Label("프레임", systemImage: "rectangle.dashed")
                        }
                    }
                    Divider()
                    Button { excerpting = true } label: {
                        Label("영역 발췌 (이미지로 복사)", systemImage: "crop")
                    }
                    if LassoController.canPaste {
                        Button { tools.pasteInk?() } label: {
                            Label("필기 붙여넣기", systemImage: "doc.on.clipboard")
                        }
                    }
                    Button { pasteImage() } label: {
                        Label("이미지 붙여넣기", systemImage: "doc.on.clipboard")
                    }
                    .disabled(!UIPasteboard.general.hasImages)
                } label: {
                    Label("넣기", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { viewCommand = CanvasViewCommand(kind: .fitInk) } label: {
                        Label("필기 전체 보기", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    Button { viewCommand = CanvasViewCommand(kind: .actualSize) } label: {
                        Label("실제 크기 (100%)", systemImage: "1.magnifyingglass")
                    }
                    if document.pages == nil {
                        Toggle(isOn: $storedShowsMinimap) {
                            Label("미니맵", systemImage: "map")
                        }
                        if !document.frames.isEmpty {
                            frameMenu
                        }
                    }
                } label: {
                    Label("보기", systemImage: "viewfinder")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ShareLink(item: document.export, preview: SharePreview(document.title, image: Image(systemName: "doc.richtext"))) {
                        Label("PDF로 내보내기", systemImage: "doc.richtext")
                    }
                    ShareLink(item: document.imageExport, preview: SharePreview(document.title, image: Image(systemName: "photo"))) {
                        Label(document.pages == nil ? String(localized: "이미지로 내보내기") : String(localized: "이 페이지를 이미지로"), systemImage: "photo")
                    }
                } label: {
                    Label("내보내기", systemImage: "square.and.arrow.up")
                }
            }
            if document.pages != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        pagesSearching = false
                        showsPages = true
                    } label: {
                        Label("페이지", systemImage: "square.grid.2x2")
                    }
                    .accessibilityHint("모든 페이지와 북마크, 목차, 찾기")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsPaperSettings = true
                } label: {
                    Label("종이 설정", systemImage: "square.grid.3x3.topleft.filled")
                }
                .popover(isPresented: $showsPaperSettings) {
                    PaperSettingsView(
                        paper: $document.paper,
                        isDefault: library.defaultPaper == document.paper,
                        makeDefault: { library.defaultPaper = document.paper },
                        isPaged: document.pages != nil
                    )
                }
            }
        }
        .onAppear {
            // Pictures and text boxes share the canvas's undo history with ink.
            let tools = tools
            document.undoManager = { [weak tools] in tools?.canvas?.undoManager }
            document.onUndoChange = { [weak tools] in tools?.refreshUndoState() }
            let note = document
            tools.setAllTapes = { [weak note] in note?.setAllTapes(revealed: $0) }
            audio.document = document
            audio.tools = tools
            audio.isClosing = false
            // Parts left from a recording the app didn't finish.
            Task { [audio] in await audio.recoverPending() }
        }
        .alert("녹음", isPresented: Binding(get: { audio.recorder.problem != nil }, set: { if !$0 { audio.recorder.problem = nil } })) {
            Button("확인") { audio.recorder.problem = nil }
        } message: {
            Text(audio.recorder.problem ?? "")
        }
        .task {
            if DebugLaunch.ui == "outline" {
                print("[OpenInk] outline", document.pdfOutline.map { "\($0.level):\($0.title)→p\($0.page + 1)" })
            }
            if DebugLaunch.ui == "paper" {
                try? await Task.sleep(for: .milliseconds(600))
                showsPaperSettings = true
            }
        }
        .alert("프레임 이름", isPresented: Binding(get: { renamingFrame != nil }, set: { if !$0 { renamingFrame = nil } })) {
            TextField("이름", text: $frameTitle)
            Button("취소", role: .cancel) { renamingFrame = nil }
            Button("확인") {
                if let renamingFrame { document.renameFrame(renamingFrame, to: frameTitle) }
                renamingFrame = nil
            }
        }
        .confirmationDialog("\(document.visiblePage + 1)페이지를 삭제할까요?", isPresented: $confirmsPageDelete, titleVisibility: .visible) {
            Button("페이지 삭제", role: .destructive) { document.deletePage(document.visiblePage) }
        } message: {
            Text("페이지의 필기도 함께 삭제됩니다.")
        }
        .photosPicker(isPresented: $picksPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                let center = tools.canvas?.visibleCenter ?? CGPoint(x: 10_000, y: 10_000)
                document.addImage(image, at: center)
            }
        }
        .sheet(isPresented: $showsPages) {
            PageOverviewView(document: document, startsSearching: pagesSearching)
                .presentationSizing(.page)
        }
        .sheet(item: tableSheet, content: tableEditor)
        .sheet(item: mathSheet, content: mathEditor)
        .sheet(item: itemSheet, content: itemEditor)
        .sheet(item: imageSheet, content: imageEditor)
        .task { await runDebugUI() }
        .onReceive(NotificationCenter.default.publisher(for: .openInkSyncedFilesChanged)) { _ in
            document.reloadIfChangedOnDisk()
        }
        .onAppear { library.didOpen(document.note.id) }
        .onDisappear {
            // A recording in progress is kept before the note closes.
            audio.isClosing = true
            audio.recorder.stop()
            audio.close()
            document.close()
            #if DEBUG
            if DebugFuzzAudio.editor?.document === document { DebugFuzzAudio.editor = nil }
            #endif
            // The note counts as open until its last save is on disk, so an editor
            // opening it next (another tab, pane or window) reads what was written.
            let id = document.note.id
            Task { [document, library] in
                await document.waitForWrites()
                library.didClose(id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { document.saveNow() }
        }
    }
}

/// Identifies the table whose editor sheet is open.
private struct TableSelection: Identifiable {
    let id: BlockID
}

/// Identifies the graph, chart, diagram or sticky note whose editor sheet is open.
private struct ItemSelection: Identifiable {
    let id: BlockID
}

/// Identifies the picture whose editor sheet is open.
private struct ImageEditSelection: Identifiable {
    let id: BlockID
}

/// Identifies the formula whose editor sheet is open.
private struct MathSelection: Identifiable {
    let id: BlockID
}
