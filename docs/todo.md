---
kind: snapshot
status: active
last_verified: 2026-12-05
---

# OpenInk todo

## Next

### Decided 2026-12-05, to build in this order
- [x] Packed Float32 ink points — [0019](decisions/0019-compact-ink-encoding.md) — opening 20k strokes 3.1 s → 0.76 s
- [x] Ink blocks by 1024 pt area tiles — [0015](decisions/0015-ink-block-splitting.md)
- [x] Frames on infinite notes (no nesting) — [0018](decisions/0018-frames.md)
- [x] Frames: moving a frame again redraws its ink at once (it stayed behind on screen until the next zoom)
- [x] iCloud Drive sync with block-level merge — [0016](decisions/0016-sync.md); the library moved to iCloud on the maintainer's iPad (2026-12-05)
- [ ] Two-device sync test (second iPad, or a Mac build) — editing the same note on both
- Not planned: pages ⇄ frames conversion (until users ask, 0018); custom renderer (0017, revisit on a real problem)

### Known issues
- [ ] With the pen, a finger tap on a sticky note, stamp or other block opens its editor and also PencilKit's repeated-tap menu (Select All, Insert Space) when the spot was tapped just before

### Repository
- [x] GitHub settings: private vulnerability reporting on (2026-12-13); CI green on the macos-26 runner (2026-12-13). The app build had failed since stroke texture values: the runner's default Xcode 26.6 lacks iOS 27's `lateralJitter`; CI now picks the newest Xcode and that API is compiled only by Swift 6.4+

### Check by hand on a device
- [ ] Tool bar: tap the selected pen for pen types; touch and hold the bar (also on a button) for the editor; hide, show and reorder items, including on a vertical and a floating bar
- [ ] Frames: drag a frame's title tab (contents follow on release), drag the corner handle to resize, touch and hold the tab for the menu, View › Frames › share PDF/PNG
- [ ] Photos: touch and hold to select, move, resize from each corner; resize then pinch-zoom keeps the size
- [ ] Tables: insert, tap to edit (cells, add/remove rows and columns, header), touch and hold then drag to move, undo; library thumbnails don't show tables yet
- [ ] Text boxes: typing, moving, font sizes; the Code option (no autocorrect while typing code)
- [ ] Zoom window: writing with the Pencil
- [ ] Eraser with a real Pencil, at the smallest and largest width of each mode: the stroke eraser takes exactly the strokes the ring touches, as the tip passes, and one undo brings the whole stroke back; the pixel eraser cuts a band as wide as the ring, also zoomed in and out (if PencilKit's `.fixedWidthBitmap` width is in screen points rather than canvas points, the ring is wrong when zoomed); the ring while hovering (Apple Pencil Pro / 2nd generation), on the page and in the zoom window
- [ ] Pages panel: tap a page's ribbon to bookmark, search narrows to matching pages (including handwriting), contents tab, bottom buttons; drag to reorder, area excerpt drag, moving and rotating the ruler with two fingers
- [x] Pencil scribbles keep their shading after reopening and in PDF export (maintainer, build 2, 2026-12-06): captures of the stroke as drawn, after reopening and in the exported PDF overlap, with 96.5% and 95% of the drawn dark pixels. Strokes saved by build 1 lost their texture values and stay thinner
- [x] Shape snapping with a real Pencil (maintainer, 2026-12-05): hold still mid-stroke → the rough stroke disappears and the shape appears; keep moving to size it; lift; drag corner/end handles, drag the body with a finger; undo order
- [ ] Lasso with a real Pencil: select, drag with finger and pencil, resize from the corner, menu, undo; width slots: adjust, add, delete
- [ ] Tabs and side by side on a device: switch, close, split, write in both panes, relaunch restores
- [ ] Math with a real Pencil/keyboard: insert, edit, structures, size/color, lasso, PDF export
- [ ] Squeeze palette
- [ ] Pencil double-tap and squeeze, two- and three-finger taps, moving the tool bar
- [ ] App icon, backup export and restore, two windows side by side (Stage Manager, Split View)
- [ ] Save and reload after quitting; returning to the open note after iOS ends the app in the background
- [ ] Dark paper inverts ink; pattern spacing when zoomed out
- [ ] How Pencil writing latency feels
- [ ] Eraser hover with Apple Pencil Pro / 2nd generation: tapes and stamps under the hovering eraser fade (as PencilKit's strokes do), and fade while the eraser passes over them
- [ ] Lasso › Style on real handwriting: pencil → ballpoint and back, widths with pressure, colors on dark paper
- [ ] Stamps with a real Pencil: pencil taps place and take off stamps, a tap that slides a little still places one, the eraser removes them, the lasso moves and resizes them
- [ ] Touch-and-hold paste with a real finger: the menu opens on empty canvas only (not while drawing, scrolling, pinching, moving stickers/stamps or holding a picture); an image and text copied on an iPhone/Mac (Universal Clipboard, HEIC too) land where you held; no "Allow Paste" prompt; ⌘V with a keyboard
- [ ] Photo editing with a real finger: the rotation dot (snaps at right angles), resizing a turned picture from its corners, crop handles in the editor; how the editor sheet looks; a 0.3.x app refuses a format-7 note
- [ ] Snapped rectangles with a real Pencil: all four corners look alike for each pen type
- [ ] Library by hand: Select mode (tap to pick, checkmarks, bottom bar), Move to Folder picker and New Folder… there, dragging several cards and a folder onto sidebar rows/cards/breadcrumbs, collapsing sidebar folders; Customize sheet (swatches, custom color, symbol search, emoji keyboard), how colored folders look in light and dark, "Create and Customize…" opening the sheet
- [ ] Tips (0034), once the three products are live in App Store Connect (Ready to Submit or approved): in a build with the App Store bundle ID (TestFlight, or Run from Xcode with the scheme's StoreKit configuration cleared) and a sandbox account on the iPad, Settings › Support OpenInk lists the three tips with names and local prices; each opens the purchase sheet; a completed purchase shows the thank-you and the transaction is finished (no repeat sheet on the next launch); Cancel and Ask to Buy show nothing; with Wi-Fi off the buttons hide and the note and Try Again appear. Take the App Review screenshot of the section with the prices showing
- [ ] PDF ink width with pressure (needs an Apple Pencil with pressure; the maintainer's stylus has none): write lightly and firmly with ballpoint and monoline, export a PDF and compare widths with the screen (`-debugUI exportCompare` reports each stroke's width on screen and in the PDF). So far checked only with constant-force strokes

## Done
- [x] Project setup (XcodeGen, MIT license, OpenInkCore package)
- [x] Block model (`Note`, `Block`, `InkContent`) with tests
- [x] PencilKit canvas ⇄ ink blocks (`InkBridge`)
- [x] First run on a device (iPad Air 13 M2): writing, pressure, stroke counter
- [x] Saving and loading (`NoteStore`, one `<id>.oink/` folder per note, autosave after 1 s)
- [x] Library screen (thumbnail grid, new note, rename, duplicate, delete)
- [x] Ink conversion: point size and opacity, 7 pen types, timestamps, lasso moves, pixel eraser
- [x] Per-note paper (5 colors, 4 patterns, 3 spacings, independent of system dark mode, default for new notes)
- [x] Paper patterns drawn by a Metal shader compiled at run time (no full CPU redraw while zooming or scrolling)
- [x] Korean as the app's default language (date formats)
- [x] Public GitHub repository and first push
- [x] Tool bar (4 pens, highlighter, 2 eraser modes, lasso; color and width per tool; Pencil double-tap and squeeze; undo)
- [x] Notes open as tabs, browser style (kept while back in the library, restored after relaunch; drag to reorder; open in a new window); two notes can share a tab side by side (a joined pair in the strip, rounded panes, the pane in use outlined, a handle to resize, swap sides); while the split's handle is dragged a guide shows the new split and the panes resize on release (resizing two editors every frame ran at about 30 fps; the guide keeps 60, and debug builds log `[OpenInk] frames split handle …`); the split button asks what goes beside, like a browser: with one open note any note from the library (folders, search), with two the other one, with more one of the open notes or any other; "open beside" from a note card; no sidebar while notes are open
- [x] Exports checked against the screen (`-debugUI exportCompare`, real strokes from a UI test): PDF ballpoint and monoline widths now match PencilKit (each stroke calibrated against PencilKit's own drawing; they were up to 2.4× off), fountain pen drawn as an image (its width follows the stroke's direction), highlighters multiply with ink but not with paper, pictures or PDF pages (dark paper was screened), a page's paper pattern starts at its corner in PDF/PNG (8 pt off before), text boxes wrap the same on screen, in the editor and in exports, and exports stack pictures, tables, blocks, formulas and text as the screen does. Debug launches no longer save tool settings
- [x] Eraser: the stroke eraser takes the width slots too (its tip size decides which strokes it removes); tapping the selected eraser again opens Eraser Options (mode, and "Back to Previous Tool": after one eraser stroke the tool used before comes back, as GoodNotes' Auto-Deselect)
- [x] The eraser erases with the width picked in the tool bar (it didn't: on iPadOS 26 PencilKit's `.vector` and `.bitmap` erasers take no width, their valid range is 0...0). The pixel eraser is `.fixedWidthBitmap` (16.4–80.4 pt; slots 18, 36, 72). The stroke eraser is OpenInk's own: strokes the round tip touches go as it passes, on the page and in the zoom window, tapes and stamps with them, and the pass is one undo step; 4 ms a move on a 3,000-stroke note. `-debugUI eraserWidth` checks it
- [x] A ring around the pencil tip shows the eraser's size (its width times the zoom) while erasing and while the pencil hovers, for both erasers, on the page and in the zoom window. `-debugUI eraserCursor` checks it
- [x] Tool bar on smaller iPads (tester report: the third width dot ran off screen and the bar couldn't be scrolled): a bar longer than its edge now scrolls along its length, docked on any edge or floating (a floating bar is never longer than the editor). The floating bar's shadow sits on its panel only, as on the whole bar it hid the handle, undo and redo while scrolling. `-debugWindowSize WxH` lays the app out at another iPad's size on this one; checked at 834×1180 (11-inch), 1133×744 and 744×1133 (mini)
- [x] Tool bar buttons take a tap anywhere on their square: thin width slots only answered on their small dot (a corner tap on the 1.5 pt slot did nothing); the same for tool, ruler, pen, favorite, eraser mode, "+", stamp and lasso Style buttons
- [x] Ruled pages with a margin line ([0026](decisions/0026-margin-ruled-paper.md)): a page paper choice "여백 줄" between Ruled and Cornell; a red line at 20% of the page width, on screen, in exports, thumbnails and swatches; stored as ruled paper with `marginLine`, so older versions show plain ruled pages. The paper popover's six page patterns fit its width
- [x] Library selection: Select (or a card's menu) picks notes and folders; Move to Folder (tree picker, New Folder… there), favorite, delete (with the count); dragging a picked card carries all; one batched write. Folders move into folders (menu or drag; never into their own subtree), breadcrumbs, New Folder inside the open folder, collapsible sidebar. `-debugUI librarySelect`
- [x] Folder colors and icons ([0029](decisions/0029-folder-colors-and-icons.md)): Customize… on a folder (or Create and Customize…): 12 colors or a custom one, 149 searchable SF Symbols in 8 categories or an emoji; shown in the sidebar, folder cards, pickers and breadcrumbs. `-debugUI folderStyle`
- [x] Snapped shapes draw every corner alike: the stroke started and ended at a corner, which PencilKit's spline reaches exactly while it shaved the other corners by ~0.7 pt; closed shapes now start mid-edge and each corner is repeated so the spline goes through it (`selftest shape corners`, `-debugUI shapeResize` logs `shape corners`)
- [x] Touch-and-hold paste: a finger hold on empty canvas shows the system Paste when the clipboard has OpenInk ink, a picture, text or a URL (Universal Clipboard included) and pastes it there in one undo step; ⌘V pastes in the middle of the view. `-debugUI pasteClipboard` checks it with a private pasteboard
- [x] Photo editing ([0028](decisions/0028-image-editing.md)): Edit in a picture's menu crops (non-destructive, resettable), sets opacity, a border and rounded corners; a dot above the picture turns it to any angle (snaps at right angles); the same on screen, in PDF/PNG exports, thumbnails and excerpts; notes with edited pictures are format 7. `-debugUI imageEdit` checks it
- [x] Lasso drag on dense ink is immediate: lifting and dropping 1,320 of 3,000 strokes blocked the app for 6.3 s and 8.8 s (the box and the ink followed seconds late), because the selection was taken off and put back one stroke at a time and `PKDrawing.strokes` copies every stroke on each access. Now one pass: 29 ms and 58 ms (under 0.1 s with 10,000 strokes); delete and Style use the same pass. `-debugUI lassoBench` measures it
- [x] Lasso › Style: change lassoed ink's pen type (ballpoint, fountain pen, pencil, monoline), color (the pen's slots and recent colors, or any color) and width (the pen's width slots or a slider) in a popover; each change applies at once as one undo step; widths scale every point (pressure still shows) within the new pen's range; a pencil's faint points become solid in another pen; highlighter strokes are left as they are. `-debugUI lassoStyle` checks it, `lassoSelect` for touch tests
- [x] A tool bar docked at the bottom was cut off at half height again: the tab panes (since tabs and side by side) stopped at the home indicator's safe area and clipped the bar reaching over it. The panes now go down to the screen's edge; checked on a device at the bottom (one note and side by side), top and left
- [x] Eraser over cover tapes and stamps: they fade while a hovering pencil's eraser is over them and while the eraser passes over them, as PencilKit's strokes do (reported on Apple Pencil Pro: tapes gave no sign they'd be erased); `-debugUI tapeErase`
- [x] Stamps ([0024](decisions/0024-stamps.md)): a stamp tool after the tape (👍 ❤️ ⭐️ ✅ ❓ ❗️ 🔥 💡, three sizes); tap to place, tap a stamp again to take it off; drawn above the ink and under tapes, on screen, in PDF/PNG exports and thumbnails; tap with another tool to change or delete it, touch and hold to move, lasso to move and resize, the eraser removes them, frames carry them; notes with one are format 6 (0.2.x says the note needs a newer version). With the tape and stamp tools PencilKit's repeated-tap menu (Select All, Insert Space) is off, as it opened over the taps
- [x] Cover tape ([0023](decisions/0023-cover-tape.md)): a tool next to the highlighter draws opaque bands (4 colors, width slots) above everything; tap one to reveal it (a dashed outline) or cover it again — a finger tap with any tool, a pencil tap with the tape tool; cover all / reveal all buttons; draw and hold snaps to a line or shape like the pens (keep moving to size it; once placed, handles resize or move it); the eraser removes tapes, the lasso moves and scales them, undo covers each step; covered tapes print in PDF/PNG exports and thumbnails, revealed ones don't; saved with the note (format 5)
- [x] Database view of tables (0022): each column's menu sets its type (text, number, date, checkbox, choice with editable options), sorts ascending/descending and filters (text contains; checked rows only); the canvas and exports show rows sorted and filtered, checkboxes as ☑/☐, numbers right-aligned; plain tables are saved exactly as before (format 3)
- [x] Sticky note blocks (0022): Insert › Sticky Note (colors rotate); editor for text, six colors and three sizes; ink writes on top
- [x] Diagram blocks (0022): Insert › Mind Map / Flowchart; an editor to drag boxes, change text, shape and color, add branches (mind maps, laid out as a tree) or next steps (flowcharts, inserted into the flow, boxes below make room), connect boxes, delete, tidy up; curves for mind maps, arrows for flowcharts
- [x] Chart blocks (0022): Insert › Chart; bar, line or pie from a small table (first row series, first column labels), title, live preview; drawn with Swift Charts as vectors; same canvas behavior as graphs
- [x] Function graph blocks ([0022](decisions/0022-structured-blocks.md)): Insert › Function Graph; editor with functions (color each), x/y ranges, grid and a live preview; curves break at poles; tap to edit, touch and hold to move, lasso, frames, exports, search; notes with one are format 5. Drawn blocks share `CanvasItem`/`ItemRenderer`/`ItemLayerView` (charts, diagrams, sticky notes next)
- [x] Math blocks ([0021](decisions/0021-math-blocks.md)): Insert › Math, an editor with live preview, structure and symbol buttons, size and color; tap a formula to edit it, touch and hold then drag to move it; lasso moves and scales it; vector in PDF/PNG exports and thumbnails; its LaTeX is searchable; notes with math are format 4. Settings › Open Source Licenses
- [x] Lasso takes pictures, text boxes and tables along (middle inside the lasso): they move and resize with the ink (text scales, tables move), one undo step; delete removes them too; cut/copy/duplicate stay ink-only. Rotation handle above the box for ink (snaps to quarter turns)
- [x] Lasso of our own: the selection shows at once as a dashed box with a corner handle; drag to move (finger or pencil), drag the handle to resize, tap for a bar with cut, copy, duplicate, delete; copied ink pastes back (tap an empty spot with the lasso, or Insert › Paste Ink) selected in the same box; one undo step each
- [x] Width slots like color slots: tap the selected width to adjust it (slider or typed number, 0.1 pt steps), "+" adds one (up to 6), favorites keep the width
- [x] Pen type icons (ballpoint, fountain pen, pencil, monoline) and a popover to choose
- [x] Editable color slots (3 by default, add, remove, system color picker) and the last 10 colors used
- [x] Finger gestures: two-finger tap undo, three-finger tap redo, with on-screen feedback
- [x] Tool bar placement: dock top, bottom, left or right, or float; drag the handle; remembered
- [x] No main-thread work while writing: stroke conversion and thumbnails run in the background on save (2000 strokes: 95 ms → 0.03 ms on the main thread)
- [x] Debug launch arguments (`-openFirstNote`, `-debugUI …`, `-debugSelfTest`) for checking device screens
- [x] Library organization: sidebar (all notes, favorites, nested folders), create/rename/delete folders (notes move up), favorites, moving notes (menu and drag), title search, sorting (modified, created, name)
- [x] Custom paper color (color picker; ink inversion chosen by brightness)
- [x] Page notes: A4 pages stacked vertically, a blank page added when writing on the last one, ink saved per page in page coordinates, first-page thumbnail
- [x] Metal paper: fixed a stale frame when drawing several times in one transaction
- [x] Handwriting search: Vision recognition (Korean and English) 4 s after writing stops and when closing a note, existing notes indexed, matching lines shown in results
- [x] Page notes: page indicator, add a blank page after this one, delete a page (later ink moves up)
- [x] PDF import: pick a PDF in Files → page note (PDF copied into the note folder), write on pages, sharp tiled rendering, first page as thumbnail
- [x] Export and share as PDF: paper, PDF background and ink merged per page (infinite notes as one page around the ink), latest ink at share time
- [x] Favorite pens: save the current pen or highlighter with ☆ (up to 8), switch with one tap, touch and hold to remove
- [x] Pencil squeeze (when set to the palette): tools and favorites palette at the pen
- [x] Shape snapping: hold the pen still (0.45 s) before lifting to turn a stroke into a line, circle, ellipse, triangle, rectangle or polygon; undo restores the original stroke (recognizer in OpenInkCore, with tests)
- [x] PDF text search: PDF text extracted on import and included in library search
- [x] Settings: draw with finger, shape snapping, finger-tap undo, default paper for new notes, version, license, GitHub
- [x] New page note sheet: A4/Letter, portrait/landscape, paper preview, Cornell template (title, cue column, summary)
- [x] Page overview: thumbnails (paper, PDF, ink), tap to jump, move earlier/later, add a blank page, delete
- [x] View menu: show all ink, actual size (100%), zoom level while pinching
- [x] Photos: pick from the photo library, placed in the middle (under the ink); touch and hold with a finger to select → drag to move, resize, delete; included in export and thumbnails
- [x] App icon (fountain pen nib and an ink stroke, redrawn with `tools/AppIcon.swift`)
- [x] Text boxes: insert in the middle and type right away, tap with a finger to edit again, move with the handle, empty boxes removed, included in search, export and thumbnails
- [x] Tags: "Tags…" in the note menu (comma, space or # separated), tag list with counts in the sidebar, #tags on cards, `#tag` search
- [x] Floating tool bar can stand upright (placement menu)
- [x] Backup export (the whole notes folder to Files) and restore (adds missing notes, leaves existing ones)
- [x] Keyboard shortcuts: ⌘N infinite note, ⇧⌘N page note, ⌘1–4 pen, highlighter, eraser, lasso
- [x] Zoom window: a bottom panel shows a box of the page enlarged and ink written there lands small in the box; the box moves along near the right edge and wraps to the next line; ◀ ▶ ↵ buttons; drag the box with a finger
- [x] Editor toolbar: Insert (+) menu (text box, photo), Page menu (overview, add, delete)
- [x] Find in note (Page menu): search PDF text and text boxes, results by page, tap to jump
- [x] Minimap (infinite notes, View menu): all ink and the visible area; tap to go there
- [x] Multiple windows: "Open in New Window" puts two notes side by side (Stage Manager, Split View); a note opens in one window at a time
- [x] Recently Deleted: deleted notes kept for 30 days (restore or delete from the sidebar), cleaned up automatically
- [x] Text boxes scroll above the keyboard; the keyboard no longer pushes the tool bar
- [x] Undo for photos and text boxes: insert, move, resize, delete; one text box edit = one step (shares the ink undo history; deleted photo files are removed when the note closes)
- [x] Text box options: font size (small, medium, large, title), delete box
- [x] Page overview: drag a page onto another to reorder
- [x] PDF note page editing: blank pages between PDF pages, delete (the PDF file is untouched; the page is hidden), reorder by dragging or menu; table of contents, find, export and thumbnails follow the new order
- [x] PDF table of contents: Page menu → Contents (PDF outline, 2 levels, tap to jump)
- [x] Page bookmarks: bookmark and jump from the Page menu, ribbon in the overview and page indicator, follows its page through moves and deletes
- [x] Tap the page indicator (1 / 3) for the page overview
- [x] Share as image: current page as PNG (2×), or a whole infinite note as one image
- [x] Ruler: ruler button in the tool bar (PencilKit ruler)
- [x] Area excerpt: Insert → Excerpt Area copies a dragged rectangle (paper, PDF, photos, text, ink) as an image; Insert → Paste Image (works across notes)
- [x] Returns to the open note when iOS relaunches the app after ending it in the background (SceneStorage)
- [x] New windows: ‹ turns the window into the library; a restored window whose note is gone shows the library
- [x] UI String Catalog (`App/Localizable.xcstrings`): Korean source, English for every string; `String(localized:)` for UIKit and `String` values
- [x] Finger-tap undo ignored while the note scrolls or zooms (a short pinch used to undo the last change)
- [x] Photos resize from any of the four corners (opposite corner fixed, proportions kept)
- [x] Build with no warnings
- [x] Contributor structure: AGENTS.md (the single entry for people and AI agents), document map, decision records, architecture and development guides, CONTRIBUTING, code of conduct, security policy, issue templates (4) and PR template, CI (Core tests, app build)
- [x] PDF export draws ink as vector paths (pen, monoline, fountain pen; pencil, crayon and watercolor stay images in stroke order); Cornell template now appears in exports
- [x] PDF export: highlighter keeps its see-through look (multiplied onto what's under it) and its chisel-tip thickness
- [x] Stroke stress test (`-debugStress`): panning 60 fps at 50k strokes; opening is the bottleneck (decode). Notes now decode off the main thread
- [x] Import images (0020): pick several images in the library's Import → one page note, a page per image (A4 in the first image's orientation)
- [x] Import documents (0020): Word, PowerPoint, Excel, HTML (WebKit print), RTF and text (text print formatter) → PDF pages; presentations and spreadsheets on landscape A4. Checked on device: docx 2 pages, pptx 3 (one slide per page), xlsx 1, html 3, rtf 3, txt 1
- [x] Canonical docs in English (0013)
- [x] GitHub: labels `decision` and `needs-triage` added; Discussions enabled and linked from the issue chooser (Q&A, Ideas) and CONTRIBUTING
