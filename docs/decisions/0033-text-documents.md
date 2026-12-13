---
id: "0033"
title: Text documents — a document note kind with typed blocks and inline sketches
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0033. Text documents are a `document` note: an ordered flow of typed blocks and sketch strips, edited in one text view (format 9)

## Status

accepted (maintainer, 2026-12-14) — the recommendation, with **tables in the first version** (math
later) and **Apple's Writing Tools on**. The open questions are settled as recommended: one TextKit 2
text view, rich text as runs, full-width sketch strips of fixed height, format 9 (audio, 0031, takes 8).

## Context

Stage 2 of the [roadmap](../roadmap.md) lists "Text document format". Today every note is a canvas:
page notes and infinite notes, with text only in free-floating text boxes. That doesn't fit:

- **Typed lecture notes and meeting minutes**: fast keyboard typing with headings, lists and
  checklists, where the text reflows instead of sitting in boxes at fixed positions.
- **Typed text mixed with sketches**: a diagram or a worked example drawn with the pencil between
  two paragraphs, moving with the text when lines are added above it.
- **Reading later on a narrower screen**: the proposed Mac app (0032, on its own branch) and Split
  View; a canvas has to be zoomed and panned, a text flow just rewraps.

Apple Notes, Notion pages and Bear are the model: text first, other things inline.

The model is already prepared for this ([0002](0002-block-tree.md)): `NoteKind` has a `document`
case, `Placement` has `.flow` ("laid out in document order"), and blocks have ordered `children`.
Nothing creates document notes yet, and the app draws nothing placed `.flow`. That also means an
older app *would* open a document note as a canvas, show none of its blocks, and could save it
back — so the format must change (see Decision).

## Options

**(a) A `document` note kind with ordered child blocks.** The root's `children` are the document in
order, each placed `.flow`. Block kinds: paragraph, heading, bulleted/numbered list item, checklist
item, quote, code — and the existing image, math and table blocks, plus a **sketch strip**: a
full-width handwriting area of fixed height. Editing either with one `UITextView` (TextKit 2) over
the whole document, non-text blocks as attachments, or with one text view per block in a list.

**(b) A page note with one big text box.** Reuses text boxes. No structure (headings, lists) beyond
what's typed, no reflow when the page size changes, and sketches don't move with the text.

**(c) Markdown files** (`.md` in the note folder, or the library as a folder of Markdown). Readable by
any editor, but it leaves the block tree ([0002](0002-block-tree.md)): sync merge, search, export and
undo would all need a second path, and ink, math and tables have no Markdown form other than links to
files.

| | (a) document kind | (b) page + text box | (c) Markdown files |
| --- | --- | --- | --- |
| Editing | Notes-like: Return makes a new block, typed shortcuts (`# `, `- `, `[] `), inline sketches | A text box on paper; no lists, no inline sketches | A text editor; sketches are separate images |
| Storage | Existing JSON, new block kinds; images, math, tables reused as they are | Nothing new | A new store next to `note.json`, or instead of it |
| Sync | `NoteMerge` per block = per paragraph | Whole text box conflicts | Line merge of our own, or whole-file conflicts |
| Search | Text read directly, no recognition needed | Same | Same |
| Export | PDF, Markdown, plain text | PDF only | Markdown is the file; PDF needs a renderer anyway |
| Accessibility | `UITextView`: VoiceOver, Dynamic Type, keyboard, dictation, Scribble | Same, but one box | Same |
| Effort | Large (an editor), Core part small | Small | Medium, and a second model to maintain |

### How rich text is stored (within a)

- **Runs** (proposed): a block holds `runs: [{text, marks}]`, marks being `bold`, `italic`,
  `underline`, `strike`, `code`, `highlight`, `link(url)`. Maps directly to and from
  `NSAttributedString`, is unambiguous, and Core can test it without UIKit.
- **A Markdown string per block**: compact and readable, but needs a parser both ways, escaping
  (a typed `*` must stay a `*`), and isn't how the editor holds text. Markdown stays an export format.
- **Ranges over a plain string** (`text` + `[{start, length, mark}]`): fine too, but offsets must be
  kept valid on every edit and are easy to get wrong across UTF-16/grapheme boundaries.

### How it's edited (within a)

- **One `UITextView` with TextKit 2** (proposed): each paragraph is one block, identified by a
  paragraph attribute carrying its `BlockID`; non-text blocks are attachments with a view provider
  (`NSTextAttachmentViewProvider`). Selection, copy, arrow keys, Return/Backspace across paragraphs,
  find, Scribble and VoiceOver come from the system. Cost: mapping the text storage back to blocks on
  save (by paragraph id, so unchanged paragraphs keep their ids and merge cleanly).
- **One text view per block** (Notion-style, in a collection view): the block ↔ view mapping is
  trivial, but selection across blocks, moving the cursor between them, merging paragraphs on
  Backspace and VoiceOver reading order all have to be rebuilt by hand.

## Recommendation

**(a)**, stored as runs, edited in one TextKit 2 text view.

### Model (Core, with tests)

- New content kind `textBlock(TextBlockContent)`: `style` (`paragraph`, `heading1`–`heading3`,
  `bullet`, `numbered`, `checklist`, `quote`, `code`), `indent` (0–5, for nested lists), `checked`
  (checklists), `runs`. Lists are flat: nesting is the indent, as in Apple Notes, so moving an item is
  a plain reorder.
- New content kind `sketch(SketchContent)`: `height` and `ink` (`InkContent`, points relative to
  the strip, in a fixed reference width of 768 pt and scaled to the column on screen).
- `image`, `math` and `table` blocks are reused unchanged with placement `.flow`; their size is the
  largest they show at, scaled down to the column width.
- The root stays a `.text` block with `.flow` placement, as every note's root is today; its
  `children` order is the document order.
- `NoteMerge` gets ordered-children merging for documents: an inserted block goes after its
  preceding neighbour instead of at the end (today `mergeChildren` appends remote-only ids). The same
  paragraph changed on two devices keeps the newer and puts the other right after it as a conflict
  copy, as text boxes do now.
- Plain-text and Markdown conversion of a document in Core, so search and export share it.

### First version (one feature commit each; as accepted)

1. Core: `TextBlockContent`, `SketchContent`, ordered merge, Markdown and plain-text conversion,
   format 9 — with tests.
2. Library: "New document" next to page and infinite notes; the thumbnail shows the first lines.
3. Editor: paragraphs, three heading levels, bulleted, numbered and checklist items with indent,
   quote, code; bold, italic, underline, strikethrough, inline code, links; typed shortcuts
   (`# `, `- `, `1. `, `[] `, `> `, ```` ``` ````); a format menu in the keyboard bar.
4. Sketch strips: insert below the cursor; only the strip being written in is a live `PKCanvasView`,
   the others are drawn as images; drag the bottom edge to change height. Same pens and tool bar.
5. Images inline (insert, paste, drag in), resized to fit the column.
5a. **Tables** inline (accepted 2026-12-14): the table block of [0022](0022-structured-blocks.md) as
   an element of the flow, drawn by the canvas table renderer and scaled down to the column, edited
   (tap, or Format › Edit Table) in the existing table editor; exported as a picture in the PDF, a pipe
   table in Markdown and tab-separated lines in plain text; its cell text is searchable.
6. Undo through the text view's `UndoManager` for the whole document, sketches included
   ([0010](0010-shared-undo.md)); search over the text and recognized sketch ink; find in note.
7. Export: PDF (A4/Letter, paginated by TextKit), Markdown (sketches embedded as PNG data URIs, so the
   one shared file carries them), plain text.
8. **Writing Tools** on (`writingToolsBehavior = .complete`, plain-text results). Strips and tables are
   excluded from what it reads; edits it makes are taken in when the session ends (nothing is saved
   halfway), and a strip or table a rewrite dropped anyway is put back.

### Later

- Math and the other [0022](0022-structured-blocks.md) blocks inline in the flow.
- Import `.md` and `.txt` as document notes instead of PDF pages (changes [0020](0020-import-scope.md)
  for those two types).
- Collapsible headings, an outline sidebar, links between notes, block drag handles.
- Converting a page note's text boxes into a document, or a document into a page note.

### Format

A note of kind `document` is **format 9**, whatever it contains. Older apps then say it needs a newer
version instead of opening it as an empty canvas and saving it back. Format 7 is picture editing
([0028](0028-image-editing.md)); **8 is audio recordings (0031)**, as the maintainer decided;
collaboration votes ([0025](0025-collaboration.md)) move again, to 10.

**Conflict with 0031 to settle at merge time:** the 0031 branch (audio) and this record's spike
branch both raise `NoteMetadata.currentFormatVersion` (to 8 and 9). Whichever is accepted first
takes 8, the other 9. The spike reads every format up to 9, so on its own it would open an audio
note (format 8) without knowing its recordings; when the branches meet, `formatVersion` must
return the highest rule of both and the reader must know both features before reading 9.
Format numbers are assigned in the order features are accepted and shipped, never by branch. A
note's format is the highest any of its features needs (the spike computes the maximum, so a
document with edited pictures is still 9). The risk to guard against: a build that reads format N
must never open notes written by a different, unmerged feature that also used N — so spike and
test builds that raise the number stay off real libraries until the numbers are settled.

### What the spike learned (2026-12-13)

- `NSTextList` in the paragraph style makes `UITextView` insert marker characters on Return, which
  breaks the paragraph ↔ block mapping. The spike draws list markers itself in a layout fragment.
- An empty paragraph has no characters to hold its id and style; the editor keeps them aside until
  text is typed.
- A TextKit 2 attachment view provider for sketch strips was created but never loaded its view in
  `UITextView` on iPadOS 26. The spike's strip is an attachment that reserves the area, and the
  editor lays a `PKCanvasView` over it after each layout; ink is stored relative to the strip.

## Consequences

- A third editor next to the canvas; `NoteDocument` branches on `kind == .document` rather than
  growing the canvas code.
- Document notes have no paper style, frames, tapes or stamps; the tool bar shows pens only while a
  sketch strip is active.
- Search needs no handwriting recognition for typed text; `meta.json` stores the plain text for the
  library search, as `pdfText` does for PDFs.
- **Writing Tools and [0001](0001-license-and-scope.md):** 0001 rules out generative-AI features of
  the app's own. Writing Tools is a system feature of iPadOS that the text view offers, as in every
  text field of the system; the app adds no AI feature, model, account or service of its own and pays
  for nothing. Apple runs it on the device (Apple Intelligence); text leaves the device only if the
  user chooses Apple's ChatGPT integration, under Apple's and OpenAI's terms. On iPads or systems
  without Apple Intelligence nothing appears and nothing changes.

## Alternatives considered

- **(b) A page note with a big text box**: cheap, but none of the structure, reflow or inline
  sketches the request is about.
- **(c) Markdown files**: portable, but a second storage model beside the block tree, with no place
  for ink; Markdown export covers the portability.
- **One text view per block**: easier mapping, but cross-block selection, keyboard movement and
  VoiceOver would be rebuilt by hand.
- **A free-height `ink` block in the flow** instead of a new `sketch` kind: older apps (format 5–8)
  would see an `ink` block with no usable position; a new kind is kept as `.unknown` and the format
  bump stops them anyway.

## Questions (settled 2026-12-14)

1. **Editor**: one TextKit 2 text view for the whole document.
2. **Rich text storage**: runs.
3. **Sketch strips**: full column width, fixed height.
4. **First-version scope**: tables in the first version; math later.
5. **Writing Tools**: on.
6. **Format number**: 9; audio (0031) takes 8.
