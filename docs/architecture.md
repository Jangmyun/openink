---
kind: canonical
status: active
last_verified: 2026-12-04
---

# Architecture

Where the code is and how data flows through it. The reasons behind these choices are in the
[decision records](decisions/README.md).

## Overview

```
┌───────────────────────── App (iPadOS, SwiftUI + UIKit) ─────────────────────────┐
│  LibraryView ── Library ─────────────┐                                           │
│      │ open                          │ list / save / trash                       │
│  NoteEditorView ── NoteDocument ─────┤                                           │
│      │                  │ blocks ⇄ canvas types (InkBridge, CanvasImage, …)      │
│  InfiniteCanvasView (CanvasContainerView)                                        │
│      paper ▸ PDF ▸ images ▸ text ▸ PKCanvasView(ink) ▸ selection ▸ text editor   │
└──────────────────────────────────────┬──────────────────────────────────────────┘
                                       │ Note, Block, NoteStore (Foundation only)
                         Packages/OpenInkCore  ── swift test
```

- **OpenInkCore**: the data model and storage. No UI frameworks ([0006](decisions/0006-core-package.md)).
- **Library**: state for the whole library (notes, folders, tags, Recently Deleted, search index). Wraps `NoteStore`.
- **NoteDocument**: editing state for one open note — converting blocks to and from screen types,
  scheduling saves, undo, scheduling handwriting recognition.
- **InfiniteCanvasView**: a `UIViewRepresentable`. `CanvasContainerView` stacks the layers; its
  `Coordinator` handles gestures and scrolling.

## Directories

### `Packages/OpenInkCore/Sources/OpenInkCore`

| File | Contents |
| --- | --- |
| `Note.swift` | `Note` (block tree and metadata fields), `NoteMetadata` (for the library), tag parsing |
| `Chart.swift` | `ChartContent`: kind, title and a data table read into entries |
| `Diagram.swift` | `DiagramContent`: nodes and edges for mind maps and flowcharts, adding branches/steps, tree layout |
| `Sticky.swift` | `StickyContent`: text, color, size |
| `TextDocument.swift`, `Sketch.swift` | Text documents ([0033](decisions/0033-text-documents.md)): `SketchContent` (a strip's height and ink), `TextBlockContent` (paragraph style, indent, checked, runs with marks), typed shortcuts, `setDocument` (keeps paragraph ids), plain text and Markdown (tables as tab-separated lines and pipe tables); document notes are format 9 |
| `Tape.swift` | `TapeContent`: a cover tape's points, width, color and whether it's revealed ([0023](decisions/0023-cover-tape.md)) |
| `Graph.swift` | `GraphContent` and `MathExpression`, the expression parser/evaluator for function graphs |
| `Math.swift` | `MathContent`: a formula's LaTeX, size and color; notes with one are format 4 |
| `Block.swift` | `Block`, `BlockContent` (ink, text, frame, image, textBox), `Placement` (canvas, page, flow) |
| `Ink.swift` | `InkContent`, `InkStroke`, point data; points stored as packed Float32 ([0019](decisions/0019-compact-ink-encoding.md)) |
| `Pages.swift` | `PageLayout` (A4/Letter, margins, gaps, point ↔ page), splitting and joining ink per page |
| `Paper.swift` | `PaperStyle` (color, pattern, spacing), Cornell layout |
| `Frames.swift` | `CanvasFrame`: titled areas of infinite notes; membership computed by center ([0018](decisions/0018-frames.md)) |
| `Block.swift` | Block tree types; `BlockContent` is coded by hand so a block kind from a newer version is kept as `.unknown` and written back unchanged — add new kinds there without breaking older versions |
| `NoteMerge.swift` | Block-level three-way merge of two versions of a note, for sync ([0016](decisions/0016-sync.md)) |
| `InkTiles.swift` | Infinite-note ink stored as 1024 pt area tiles ([0015](decisions/0015-ink-block-splitting.md)) |
| `NoteStore.swift` | Reading and writing files, attachments, folders, Recently Deleted, restoring backups ([0003](decisions/0003-local-first-storage.md)); refuses notes with a newer `formatVersion` |
| `ShapeRecognizer.swift` | A hand-drawn stroke → line, polygon or ellipse |
| `Folder.swift`, `Geometry.swift` | The folder tree, with each folder's optional color and `LibraryIcon` (symbol or emoji, [0029](decisions/0029-folder-colors-and-icons.md)); `Point`, `Rect`, `Size` |
| `EraserGeometry.swift` | Whether the stroke eraser's round tip, dragged along a path, touches a line with a width of its own (an ink stroke or a cover tape) |
| `LibraryOrder.swift` | The Finder-like library ([0030](decisions/0030-finder-library-and-manual-order.md)): `LibraryEntry` (a folder or a note), what a location contains (`LibraryLocation`, orphans at the top level), sorting folders and notes together (`LibraryOrder`), manual order as fractional ranks (`LibraryRank`) and where a drop on a card lands (`LibraryDropZone`) |
| `LibraryIconCatalog.swift` | The SF Symbols offered as folder icons, by category, with Korean and English search words |
| `LibraryMove.swift` | Organizing the library: the folder outline (`tree`), valid move targets, `LibraryMove` (plans moving many notes and folders at once, refusing a folder into its own subtree) and the `LibraryDrag` text that dragged notes and folders carry |

### `App/`

| Path | Contents |
| --- | --- |
| `OpenInkApp.swift` | App entry point; the library window and per-note windows (`WindowGroup(for: UUID.self)`) |
| `Library.swift`, `LibraryView.swift`, `NoteCard.swift` | Library state and screens (sidebar with All Notes and Recents, a grid of folders and notes, search, sorting and manual order, Recently Deleted) |
| `LibraryOrganize.swift` | Selection mode state (`GridSelection`) and the folder picker used to move notes and folders |
| `FolderStyle.swift` | Folder colors and icons: `FolderAppearance` (what every folder list, card, breadcrumb and menu shows), the color presets and the Customize sheet (`FolderStyleEditor`) |
| `NoteDocument.swift` | Editing state, saving, undo and page edits for an open note |
| `TextDocument/` | The text document editor ([0033](decisions/0033-text-documents.md)): `TextDocumentModel` (saving, merging), `DocumentTextView` (one TextKit 2 `UITextView`, a paragraph per block, list markers drawn by `ListMarkerFragment`, Writing Tools sessions), the format menu; `SketchStrip` (sketch strips: attachment plus an overlaid `PKCanvasView`), `TableStrip` (tables as attachments drawn by `CanvasTable`), `DocumentExport` (thumbnail, PDF, Markdown, plain text) |
| `NoteEditorView.swift` | The editor: top menus (insert, view, export, pages), overlays, sheets |
| `Images/CanvasTapes.swift` | Cover tape (0023): `CanvasTape`, `TapeLayerView` above the ink, `TapeRecognizer` (draw with the tape tool, pencil tap toggles), `EraserWatcher` (the eraser's touches, in canvas points: the stroke eraser erases along them, on the page and in the zoom window, and the eraser removes tapes and stamps it passes), `EraserCursorView` (the ring showing the eraser's size around the tip) |
| `Images/CanvasItems.swift`, `Images/GraphEditorView.swift`, `Images/ChartBlock.swift`, `Images/DiagramBlock.swift`, `Images/StickyBlock.swift` | Drawn blocks of 0022 (`ItemContent`: graph, …), `ItemRenderer` (vector picture per item), `ItemLayerView`; the graph editor |
| `Images/CanvasMath.swift`, `Images/MathEditorView.swift` | Math blocks: `CanvasMath`, `MathRenderer` (SwiftMath → cached one-page vector PDF drawn by the canvas, exports and thumbnails), the formula layer and editor |
| `NoteWorkspace.swift` | Open notes: the tab strip and the one or two editor panes |
| `InfiniteCanvasView.swift` | Canvas layers, gestures (finger taps, shape snapping, long-press on photos, touch-and-hold paste), keyboard avoidance |
| `InkBridge.swift` | `PKDrawing` ⇄ `InkContent` |
| `Tools/` | The tool bar (`ToolBarView`, `EditorToolbarHost`), tool state (`ToolController`, `ToolSettings`), color editing, favorite pens, shape snapping, the stroke eraser (`StrokeEraser`: PencilKit's vector eraser takes no width, so OpenInk removes the strokes the tip touches, live, and the pass is one undo step), paste on the canvas (`CanvasPaste`: edit menu and ⌘V), lasso Convert to Text (`InkToText`: Vision band by band, lines and languages from Core `TextLayout` / `RecognitionLanguages`) |
| `Paper/` | Paper rendering (Metal `PaperMetalView` and `PaperShader`, CPU `PaperRenderer`), PDF page tiles, PDF outline, paper settings |
| `Sync/` | iCloud library location and first-run move (`CloudStorage`), download and conflict handling (`CloudSync`) |
| `Images/` | Photo layer, selection with the rotation handle and export drawing (`CanvasImages`), photo editor (`ImageEditorView`, crop/opacity/border/corners, 0028), text boxes (`CanvasTexts`), frames (`CanvasFrames`), excerpt and frame overlay |
| `Export/` | PDF and PNG export, region images (`NoteSnapshot`) |
| `Search/` | Vision handwriting recognition for search, in the same languages as Convert to Text; `HandwritingIndexState` keeps which languages each note of a library's index was read in (Core `IndexLanguages`, user defaults); `Library.indexHandwriting` re-reads stale notes off the main thread |
| `Settings/` | App settings, backup export and restore |
| `PageOverviewView`, `FindInNoteView`, `Minimap`, `ZoomWindow`, `NewPageNoteView` | Page overview, find in note, minimap, zoom window, new page note sheet |
| `Thumbnail.swift` | Library thumbnails |
| `Debug/` | Debug launch arguments, sample library, self-tests (`#if DEBUG`, [0009](decisions/0009-device-verification.md)) |
| `Localizable.xcstrings` | UI translations ([0008](decisions/0008-localization.md)) |

## Main flows

### Open → edit → save

1. `LibraryView` adds the note to its open tabs (`OpenTabs`, in Core) and shows `NoteWorkspaceView` in place of the library: a tab strip and one or two panes, each a `NavigationStack` with a `NoteEditorView`, which reads the `Note` with `NoteStore.load`.
2. `NoteDocument` turns blocks into screen types: ink → `PKDrawing`, image blocks → `CanvasImage`,
   text boxes → `CanvasText`. For page notes, each page's ink is placed into one tall canvas
   (`PageLayout.join`).
3. Every edit calls `scheduleSave()`, which saves a second later. Saving converts back to blocks in
   the background (`split`, `storeImages`, `storeTexts`), writes with `NoteStore.save` and refreshes
   the thumbnail.
4. After 4 seconds without changes, handwriting recognition runs and updates the search index
   (`recognizedText`).

### Canvas layers (bottom → top)

`paperView` (Metal paper) → `pdfView` (PDF tiles) → `imageView` (photos) → `textLayer` (text boxes) →
`canvas` (PencilKit ink) → `selectionView` (photo selection frame) → `textEditor` (text being edited).
The layers below the canvas follow its `contentOffset` and `zoomScale` (`syncPaper()`).

### Undo

One `UndoManager` — the canvas's — is shared by ink, photos and text boxes
([0010](decisions/0010-shared-undo.md)). Register with `NoteDocument.registerUndo`; the tool bar
updates through `ToolController.refreshUndoState()`.

### PDF notes

The original PDF is kept as an attachment; the `pdfPages` map records added, deleted and reordered
pages ([0011](decisions/0011-pdf-page-map.md)). The screen uses `PDFPagesView` (CATiledLayer);
export and thumbnails use `PDFPageRenderer`.
