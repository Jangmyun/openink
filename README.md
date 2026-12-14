<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="OpenInk app icon">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a> · <a href="README.pt-BR.md">Português (Brasil)</a> · <a href="README.it.md">Italiano</a>
</p>

# OpenInk

An open-source handwriting note app for iPad, where handwriting becomes blocks.

**[Download on the App Store](https://apps.apple.com/app/id6843277494)** (free, iPadOS 26 or later)

OpenInk aims to cover what GoodNotes and Notability do — pen feel, PDF annotation,
audio sync, handwriting search — and adds an infinite canvas plus block formats
(charts, mind maps, boards) that live either inline in a note or as their own note.

> Status: early. On the App Store; notes sync between devices through iCloud Drive.

## Features

- **Infinite notes** on a GPU-drawn sheet (dots, grid, lines, any color) that stays smooth while zooming, with
  **frames**: named areas you move with their contents, jump to, and share on their own.
- **Page notes**: A4 or Letter, portrait or landscape, lined/grid/dot/Cornell templates,
  automatic next page, page overview to jump, drag to reorder, insert and delete pages, page bookmarks.
- **Import** PDFs, images and documents (Word, PowerPoint, Excel, HTML, RTF, text) as page notes.
- **PDF**: write on imported PDFs (tiled, sharp at any zoom); its text is searchable,
  its table of contents is in the page menu, and blank pages can go between its pages.
- **Zoom window** for writing small, a **minimap** for infinite notes, and **find in note**.
- **Pens**: ballpoint, fountain pen, pencil, fineliner and highlighter, editable color and width slots,
  recent colors, favorite pens, two eraser modes.
- **Cover tape** for self-testing: draw an opaque band over an answer, tap it to reveal or cover it again;
  cover or reveal every tape at once; draw and hold for a straight band or a shape, as with the pens. Exports print covered tapes, for a quiz.
- **Stamps**: tap 👍 ❤️ ⭐️ ✅ ❓ ❗️ 🔥 💡 onto a note to mark it, tap again to take one off.
- **Lasso**: circle ink, pictures, text boxes and tables to select them, then drag the box to move it, its corner to
  resize it or its top handle to turn ink;
  tap it for cut, copy, duplicate and delete, or **Convert to Text**: the handwriting is read on the device (Vision, in the
  device's languages or one picked in Settings), kept in its written lines, and shown for fixing before Copy or Share.
- **Draw and hold** to turn a rough line, circle, rectangle or triangle into a clean shape.
- **Apple Pencil** double-tap and squeeze (quick palette), two-finger tap undo, three-finger redo.
- **Movable tool bar**: dock it to any edge or let it float; touch and hold it to choose and reorder its items.
  Tap the pen again to switch between ballpoint, fountain pen, pencil and monoline.
- **Photos and text boxes** on notes, with undo, font sizes, and the box kept above the keyboard.
  Touch and hold an empty spot (or press ⌘V) to paste a picture, text or copied ink there, including from another
  Apple device through Universal Clipboard.
- **Photo editing**: crop (non-destructive, can be reset), opacity, a border, rounded corners, and free rotation
  with a handle above the picture (snaps to right angles) — the same on screen, in exports and thumbnails.
- **Library**: browse it like Finder — All Notes and each folder show their folders and notes together —
  with nested folders (breadcrumbs, collapsible sidebar, move a folder by
  menu or drag, a color and an SF Symbol or emoji icon per folder), selection mode to move, favorite or delete many notes at once
  (or drag them onto a folder), Recents, favorites, sorting folders and notes by date or name (folders on top or mixed)
  or in your own order by dragging, and search across titles, handwriting (Vision, in the same languages as Convert to Text;
  the index is read again gradually when they change) and PDF text.
- **Audio recording** synced with your ink: record a lecture or meeting while you write; playback highlights the ink written at that moment, and tapping ink jumps to it. Low-bitrate AAC kept inside the note, recording can go on while the screen is locked, and on-device dictation turns it into searchable text.
- **Text documents**: a typed note with headings, lists, quotes, tables and handwritten sketch strips in one flowing page, Apple Writing Tools where the device supports them, exported as PDF, Markdown or plain text.
- **Math**: typed LaTeX formulas, typeset sharp on the canvas and in PDFs, with a live-preview editor; function graphs, charts, mind maps, flowcharts, sticky notes, and tables that work as small databases (typed columns, sort, filter).
- **Tabs and side by side**, the way a browser does it: open notes stay as tabs; two notes can share a
  tab side by side (a joined pair in the tab strip), with a handle to change their widths.
- **Library extras**: tags, Recently Deleted (30 days), backup and restore, open notes in separate windows.
- **Share as PDF or PNG** with paper, PDF pages, pictures, text and ink, matching the screen — ballpoint and monoline ink stay vector in PDFs.
- UI in **Korean, English, Japanese, Traditional Chinese, German, French, Spanish, Brazilian Portuguese and Italian**.

## Principles

- **Everything is a block.** Ink clusters, text, frames and future formats share one block tree,
  so page notes, infinite notes and text documents convert into each other.
- **Local-first.** Notes live on the device and sync through iCloud. No server.
- **Free and open.** AGPL-3.0 licensed, no paid tier: whoever builds on OpenInk publishes their source too.

## Project layout

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model and storage, platform-independent and unit-tested
docs/                     Architecture, development guide, decision records, roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
AGENTS.md                 Working rules for contributors and AI agents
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

Building, device checks with debug launch arguments, self-tests and localization are covered in
[docs/development.md](docs/development.md).

## Contributing

Bug reports, ideas and pull requests are welcome — in Korean or English.

- [CONTRIBUTING.md](CONTRIBUTING.md): how to file issues and send pull requests
- [AGENTS.md](AGENTS.md): working rules shared by people and AI agents (Claude Code, Codex, Copilot, …)
- [Decision records](docs/decisions/README.md): what the maintainer has decided, and why
- [Architecture](docs/architecture.md) and the [document map](docs/README.md)

## License

[GNU AGPL-3.0](LICENSE) (or later), with an additional permission to distribute through app stores such as Apple's App Store as long as the full source is published; see [NOTICE.md](NOTICE.md) ([0027](docs/decisions/0027-copyleft-license.md)). Code published before 2026-12-13 was MIT.

Third-party: [SwiftMath](https://github.com/mgriebling/SwiftMath) (MIT) with its math fonts (GUST Font License, SIL OFL 1.1), for math blocks ([0021](docs/decisions/0021-math-blocks.md)). The app lists them under Settings › Open Source Licenses.
