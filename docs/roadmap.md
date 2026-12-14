---
kind: canonical
status: active
last_verified: 2026-12-05
---

# OpenInk roadmap

Every feature in the spec, by stage. ✅ done · 🚧 in progress · ⬜ planned · ⏸ deferred

## Stage 1 · MVP (writing fundamentals)

Gate: writing latency validated in a beta

### Note formats
- 🚧 Infinite notes — large PencilKit canvas, 10%–800% zoom, minimap, show all ink. frames (move with contents, list, export; [0018](decisions/0018-frames.md)); PencilKit kept ([0017](decisions/0017-canvas-renderer.md))
- ✅ Paper settings — 5 colors plus a custom color, dot/grid/line patterns, 3 spacings, pattern spacing adapts to zoom
- ✅ Page notes — A4 and Letter, portrait and landscape, lined/grid/dot/Cornell templates, automatic next page, adding and deleting pages
- ⏸ Format conversion — pages ↔ frames, deferred until users ask ([0018](decisions/0018-frames.md))

### Block model
- ✅ Block tree (`Note`, `Block`, insert/update/remove)
- ✅ Ink blocks (strokes, bounding box, room for recognized text)
- ✅ Placements (infinite canvas coordinates / page number and coordinates / document flow)
- ✅ Ink blocks by 1024 pt area tiles ([0015](decisions/0015-ink-block-splitting.md))

### Writing
- ✅ Tool bar (4 pens, highlighter, stroke and pixel erasers, lasso, undo)
- ✅ Lasso of our own: resizable box at once, move with finger or pencil, copy/duplicate/delete
- ✅ Cover tape for self-testing: opaque bands, tap to reveal or cover, cover/reveal all, printed when covered ([0023](decisions/0023-cover-tape.md))
- ✅ Color and width remembered per tool; editable color and width slots (typed widths, 0.1 pt); tap the selected pen again for pen types
- ✅ Color slots (3 by default, up to 8 with +, tap the selected color again for the picker), recent colors
- ✅ Pencil double-tap and squeeze (follows the system setting)
- ✅ Two-finger tap to undo, three-finger tap to redo
- ✅ Tool bar placement (dock to any edge, or float)
- ✅ Tool bar editing: touch and hold to show, hide and reorder items
- ✅ Favorite pens, squeeze palette
- ✅ Shape snapping (lines, bent lines, arcs and half ellipses, polygons, circles and tilted ellipses): hold the pencil still mid-stroke and the shape snaps; keep moving to size it; then resize or move it with handles
- ✅ Zoom window
- ✅ Ruler

### Photos and text
- ✅ Photos (move, resize from any corner, delete, undo)
- ✅ Photo editing: crop, opacity, border, rounded corners, free rotation ([0028](decisions/0028-image-editing.md))
- ✅ Touch and hold to paste pictures, text and ink (Universal Clipboard)
- ✅ Text boxes (font sizes, undo, kept above the keyboard)
- ✅ Area excerpt (copy as an image → paste)

### PDF
- ✅ PDF import and writing on PDFs (tiled rendering)
- ✅ Import images and documents (Word, PowerPoint, Excel, HTML, RTF, text) as page notes
- ✅ Export and share as PDF (vector ink) or PNG
- ✅ PDF page editing (add blank pages, hide, reorder), page bookmarks, PDF table of contents — all in one pages panel with thumbnails and search (handwriting too, per page)
- ✅ Split View and multiple windows
- ✅ Tabs and side by side in one window, browser style (joined pair in the tab strip, resizable panes, choose what goes beside)

### Organizing and search
- ✅ Library (thumbnail grid, rename, duplicate, delete, Recently Deleted)
- ✅ Nested folders, favorites, title search, sorting
- ✅ Select many notes and folders to move, favorite or delete; move folders into folders; breadcrumbs
- ✅ Folder colors and icons (SF Symbols or emoji) ([0029](decisions/0029-folder-colors-and-icons.md))
- ✅ Tags
- ✅ Handwriting search (Vision recognition, Korean and English)
- ✅ PDF text search

### Open source
- ✅ Contributing guide, issue and PR templates, code of conduct, security policy
- ✅ AGENTS.md and decision records (shared rules for people and AI agents)
- ✅ CI (Core tests, app build), GitHub labels, private vulnerability reporting
- 🚧 Optional tips in Settings — three consumables through StoreKit 2, nothing unlocked, no server ([0034](decisions/0034-tips.md)); in the app, waiting for the products in App Store Connect and a sandbox check

### Languages
- ✅ Korean and English UI (String Catalog)
- ✅ Japanese, Traditional Chinese (Taiwan), German, French, Spanish, Brazilian Portuguese and Italian UI; README in all nine languages

### Storage and sync
- ✅ Local storage (one folder per note: meta.json, note.json, thumbnail.png)
- ✅ Compact ink point encoding ([0019](decisions/0019-compact-ink-encoding.md))
- ✅ iCloud Drive sync, block-level merge ([0016](decisions/0016-sync.md))
- ⏸ CRDT (y-octo) — only if conflicts demand it, after a Rust dependency review

## Stage 2 · More formats

Gate: App Store release

- ✅ Graph and chart blocks — bar, line and pie charts from a small table, drawn with Swift Charts ([0022](decisions/0022-structured-blocks.md))
- ✅ Function graph blocks — functions of x (own expression parser in Core), ranges, grid, colors; vector on the canvas and in exports ([0022](decisions/0022-structured-blocks.md))
- ✅ Mind map blocks — a diagram block: branches, automatic tree layout ([0022](decisions/0022-structured-blocks.md))
- ✅ Flowchart and diagram blocks — boxes (rectangle, rounded, ellipse, diamond) and arrows; steps insert into the flow
- ✅ Table and database blocks — tables: insert, tap to edit cells/rows/columns/header, touch and hold to move, in exports; database view: column types (text, number, date, checkbox, choice), sort and filter ([0022](decisions/0022-structured-blocks.md))
- ✅ Math (LaTeX) and code blocks — code: text boxes in a code style (monospaced, tinted, no autocorrect); math: typed LaTeX typeset with SwiftMath ([0021](decisions/0021-math-blocks.md)), vector on the canvas and in PDFs
- ✅ FigJam-style board elements — sticky notes ([0022](decisions/0022-structured-blocks.md)), stamps; sections are frames ([0024](decisions/0024-stamps.md)); voting moves to board collaboration
- ⬜ Copy handwriting as text — lasso ink → "Copy as Text" (and Share), recognized on the device with Vision. The app ships in every App Store country except mainland China, so it isn't limited to the Korean and English that search uses today: recognition languages follow the user's preferred languages among those Vision reads (Latin-script European languages, Korean, Japanese, Chinese, Thai, Vietnamese, Russian, Ukrainian, Arabic, Turkish, Indonesian, …), with a language choice in Settings; scripts Vision can't read (e.g. Hindi) say so instead of copying garbage. Line breaks follow the written lines; the recognized text is shown for a quick fix before copying
- ⬜ Audio recording synced with ink, dictation
- ⬜ Text document format

## Stage 3 · Collaboration

Proposed approach, not yet decided: CloudKit sharing and SharePlay, no server of our own ([0025](decisions/0025-collaboration.md)).

- ⬜ Real-time co-editing
- ⬜ Board collaboration (sticky notes, voting, shared cursors)
- ⬜ External backup and link sharing
- ⬜ Mac app

## Out of scope

- AI features (summaries, block conversion, Siri integration) — [0001](decisions/0001-license-and-scope.md)
- Paid plans, ads and locked features; payments other than optional tips ([0034](decisions/0034-tips.md))
