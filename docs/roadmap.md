---
kind: canonical
status: active
last_verified: 2026-12-05
---

# OpenInk roadmap

Every feature in the spec, by stage. ✅ done · 🚧 in progress · ⬜ planned

## Stage 1 · MVP (writing fundamentals)

Gate: writing latency validated in a beta

### Note formats
- 🚧 Infinite notes — large PencilKit canvas, 10%–800% zoom, minimap, show all ink. Tile rendering and frames planned
- ✅ Paper settings — 5 colors plus a custom color, dot/grid/line patterns, 3 spacings, pattern spacing adapts to zoom
- ✅ Page notes — A4 and Letter, portrait and landscape, lined/grid/dot/Cornell templates, automatic next page, adding and deleting pages
- ⬜ Format conversion — pages ↔ frames

### Block model
- ✅ Block tree (`Note`, `Block`, insert/update/remove)
- ✅ Ink blocks (strokes, bounding box, room for recognized text)
- ✅ Placements (infinite canvas coordinates / page number and coordinates / document flow)
- ⬜ Rules for splitting strokes into multiple ink blocks

### Writing
- ✅ Tool bar (4 pens, highlighter, stroke and pixel erasers, lasso, undo)
- ✅ Color and width remembered per tool, pen type popover with icons
- ✅ Color slots (3 by default, up to 8 with +, tap the selected color again for the picker), recent colors
- ✅ Pencil double-tap and squeeze (follows the system setting)
- ✅ Two-finger tap to undo, three-finger tap to redo
- ✅ Tool bar placement (dock to any edge, or float)
- ✅ Favorite pens, squeeze palette
- ✅ Shape snapping (draw and hold)
- ✅ Zoom window
- ✅ Ruler

### Photos and text
- ✅ Photos (move, resize from any corner, delete, undo)
- ✅ Text boxes (font sizes, undo, kept above the keyboard)
- ✅ Area excerpt (copy as an image → paste)

### PDF
- ✅ PDF import and writing on PDFs (tiled rendering)
- ✅ Import images and documents (Word, PowerPoint, Excel, HTML, RTF, text) as page notes
- ✅ Export and share as PDF (vector ink) or PNG
- ✅ PDF page editing (add blank pages, hide, reorder), page bookmarks, PDF table of contents
- ✅ Split View and multiple windows

### Organizing and search
- ✅ Library (thumbnail grid, rename, duplicate, delete, Recently Deleted)
- ✅ Nested folders, favorites, title search, sorting
- ✅ Tags
- ✅ Handwriting search (Vision recognition, Korean and English)
- ✅ PDF text search

### Open source
- ✅ Contributing guide, issue and PR templates, code of conduct, security policy
- ✅ AGENTS.md and decision records (shared rules for people and AI agents)
- 🚧 CI (Core tests, app build), GitHub labels

### Languages
- ✅ Korean and English UI (String Catalog)

### Storage and sync
- ✅ Local storage (one folder per note: meta.json, note.json, thumbnail.png)
- ⬜ y-octo (Rust CRDT) iOS build and Swift bindings
- ⬜ iCloud sync

## Stage 2 · More formats

Gate: App Store release

- ⬜ Graph and chart blocks
- ⬜ Function graph blocks
- ⬜ Mind map blocks
- ⬜ Flowchart and diagram blocks
- ⬜ Table and database blocks
- ⬜ Math (LaTeX) and code blocks
- ⬜ FigJam-style board elements
- ⬜ Audio recording synced with ink, dictation
- ⬜ Text document format

## Stage 3 · Collaboration

- ⬜ Real-time co-editing
- ⬜ Board collaboration (sticky notes, voting, shared cursors)
- ⬜ External backup and link sharing
- ⬜ Mac app

## Out of scope

- AI features (summaries, block conversion, Siri integration) — [0001](decisions/0001-license-and-scope.md)
- Paid plans and payments
