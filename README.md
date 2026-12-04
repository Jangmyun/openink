# OpenInk

An open-source handwriting note app for iPad, where handwriting becomes blocks.

OpenInk aims to cover what GoodNotes and Notability do — pen feel, PDF annotation,
audio sync, handwriting search — and adds an infinite canvas plus block formats
(charts, mind maps, boards) that live either inline in a note or as their own note.

> Status: early. Usable day to day on one iPad; no sync yet.

## Features

- **Infinite notes** on a GPU-drawn sheet (dots, grid, lines, any color) that stays smooth while zooming.
- **Page notes**: A4 or Letter, portrait or landscape, lined/grid/dot/Cornell templates,
  automatic next page, page overview to jump, drag to reorder, insert and delete pages, page bookmarks.
- **PDF**: import a PDF and write on it (tiled, sharp at any zoom); its text is searchable,
  its table of contents is in the page menu, and blank pages can go between its pages.
- **Zoom window** for writing small, a **minimap** for infinite notes, and **find in note**.
- **Pens**: ballpoint, fountain pen, pencil, fineliner and highlighter, editable color slots,
  recent colors, favorite pens, two eraser modes.
- **Draw and hold** to turn a rough line, circle, rectangle or triangle into a clean shape.
- **Apple Pencil** double-tap and squeeze (quick palette), two-finger tap undo, three-finger redo.
- **Movable tool bar**: dock it to any edge or let it float.
- **Photos and text boxes** on notes, with undo, font sizes, and the box kept above the keyboard.
- **Library**: nested folders, favorites, sorting, and search across titles,
  handwriting (Vision, Korean and English) and PDF text.
- **Library extras**: tags, Recently Deleted (30 days), backup and restore, open notes in separate windows.
- **Share as PDF or PNG** with paper, PDF pages, pictures, text and ink.
- **Korean and English** UI.

## Principles

- **Everything is a block.** Ink clusters, text, frames and future formats share one block tree,
  so page notes, infinite notes and text documents convert into each other.
- **Local-first.** Notes live on the device and sync through iCloud. No server.
- **Free and open.** MIT licensed, no paid tier.

## Project layout

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model, platform-independent and unit-tested
docs/                     Roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
```

## Getting started

Requirements: Xcode 27+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open OpenInk.xcodeproj
```

Run the core tests without Xcode:

```sh
cd Packages/OpenInkCore && swift test
```

### Checking the UI on a device

Debug builds accept launch arguments that open screens without touching the device,
handy with `xcrun devicectl device process launch … -- <arguments>`:

| Argument | Effect |
| --- | --- |
| `-sampleLibrary` | Use a throwaway library of sample notes (your notes are untouched) |
| `-openFirstNote`, `-debugOpen <title>` | Open a note on launch |
| `-debugSelect <folder>` / `-debugSearch <text>` | Select a folder or search in the library |
| `-debugUI <name>` | Show a piece of UI: `colorPicker`, `penTypes`, `palette`, `paper`, `pages`, `pdfEdit`, `bookmark`, `outline`, `text`, `zoomWindow`, `minimap`, `find`, `settings`, `newPageNote`, … |
| `-debugToolbar <placement\|floatingVertical>` | Place the tool bar for this launch only (not saved) |
| `-debugSelfTest` | Round trips for ink, pages, pictures, PDF page edits and undo, logged as PASS/FAIL |
| `-debugOCR`, `-debugExport` | Log handwriting recognition / export every note as PDF and PNG to `tmp/DebugExport` |

## License

[MIT](LICENSE)
