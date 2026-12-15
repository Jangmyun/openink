---
kind: canonical
status: active
last_verified: 2026-12-04
---

# Development

Building, testing, checking on a device and localization. The contribution process is in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## Setup

- macOS with Xcode 27 or later (iPadOS 26 SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

```sh
xcodegen generate          # project.yml → OpenInk.xcodeproj (not committed)
open OpenInk.xcodeproj
```

Run `xcodegen generate` again after changing `project.yml` or adding or removing files.

## Tests

### Core unit tests (no Xcode needed)

```sh
cd Packages/OpenInkCore && swift test
```

### Building the app

```sh
xcodebuild -project OpenInk.xcodeproj -scheme OpenInk \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

For a device, pass your own team ID as an argument (it never goes into the repository):

```sh
xcodebuild -project OpenInk.xcodeproj -scheme OpenInk \
  -destination 'id=<device UDID>' -allowProvisioningUpdates DEVELOPMENT_TEAM=<team ID> build
xcrun devicectl device install app --device <UDID> build/Build/Products/Debug-iphoneos/OpenInk.app
```

> Deleting the app deletes the notes on the device. Reinstall over it with `install app`.

The app syncs through the iCloud container `iCloud.io.github.jangmyun.openink`
([0016](decisions/0016-sync.md)), which only the maintainer's team can sign. With your own team,
build without iCloud by clearing the entitlements; the app then keeps notes on the device:

```sh
xcodebuild … DEVELOPMENT_TEAM=<team ID> CODE_SIGN_ENTITLEMENTS= build
```

## Checking screens with debug launch arguments

Debug builds open screens straight from launch arguments, so the same screen can be reproduced and
captured without touching the device — for PR screenshots and for AI agents checking their work
([0009](decisions/0009-device-verification.md)).

```sh
xcrun devicectl device process launch --device <UDID> --terminate-existing \
  io.github.jangmyun.openink -- -sampleLibrary -debugOpen "회의 메모" -debugUI text
xcrun devicectl device capture screenshot --device <UDID> --destination shot.png
```

App arguments go after `--` (without it devicectl swallows them). In the simulator:
`xcrun simctl launch <device> io.github.jangmyun.openink -sampleLibrary …`.
Sample note titles are Korean (`회의 메모`, `샘플 강의자료`, `강의 필기 (페이지)`, …); see
`App/Debug/DebugSampleLibrary.swift`.

| Argument | Effect |
| --- | --- |
| `-sampleLibrary` | Use a sample library in a temporary folder (real notes are never touched) |
| `-openFirstNote`, `-debugOpen <title>` | Open a note on launch |
| `-debugSelect <folder name\|recents\|favorites\|#tag\|trash>` | Select an item in the library sidebar |
| `-debugSearch <text>` | Search the library |
| `-debugScrollY <value>` | Scroll vertically after opening a note |
| `-debugToolbar <top\|bottom\|leading\|trailing\|floating\|floatingVertical>` | Place the tool bar for this launch only (not saved) |
| `-debugWindowSize <W>x<H>` | Lay the app out in a window of that size (points) at the top-left, to check other iPads on this one: `834x1180` 11-inch upright, `1133x744` / `744x1133` mini |
| `-debugUI <name>` | Open a piece of UI: `colorPicker` `colorAdd` `widthEdit` (width slot editor) `lasso` (lassoes the first strokes, moves and enlarges them, undoes; logs `lasso PASS/FAIL`) `lassoSelect` (what's on screen selected with the lasso, for touch tests) `lassoBench` (with `-sampleLibrary -debugStress <count> -debugOpen "스트레스 <count>"`: lassoes what's on screen, drags it and logs how long lifting, moving and dropping block the main thread, `[OpenInk] lasso bench …`) `lassoStyle` (lassoes what's on screen, makes it a red 6 pt fountain pen, checks and undoes it, logs `lasso style PASS/FAIL`, then opens Style) `lassoObjects` (adds a picture and a text box, lassoes all, moves, undoes, then turns ink 30°; logs `lasso objects PASS/FAIL`) `inkToText` (with `-sampleLibrary`: writes "Hello world", "안녕하세요 노트", "Buy milk 2026", "こんにちは世界" and "Grüße aus München" as pen strokes tracing glyph outlines below the open note's ink, lassoes each block and reads it in ko+en, ja, de and a five-language mix; logs the languages Vision supports and the automatic choice, then `ink to text PASS/FAIL <case>` with the lines read, line count and similarity) `inkToTextSheet` (the same, then opens the Convert to Text popover on the first block and logs `ink to text sheet PASS/FAIL` and the new strings in the running language) `searchLanguages` (with `-sampleLibrary`: adds a note with Japanese and German ink, indexes in ko+en, switches the index to ja+de+en, checks every indexed note is marked stale once and not again for the same set, lets the background indexer read them again and checks search finds the words and that the main thread is held under 16 ms per note (add `-debugStress 3000` for a big note), logs `search languages PASS/FAIL`; then switches to German mid-pass and back and checks only the notes re-read in between are read again, `search languages switch PASS/FAIL`; and logs the time to read every note with and without the extra readings) `penTypes` `palette` `placement` `toolbarEdit` `shapeEdit` `shapeResize` `shapeArc` (places a rectangle as if drawn and held and logs `shape corners PASS/FAIL`: the stroke starts mid-edge and every corner renders alike; resize also checks undo and logs `shape edit PASS/FAIL`) `paper` `pages` `pdfEdit` `bookmark` `outline` `jump` `fit` `image` `imageEdit` (adds a red/blue picture, crops it to the right half, 50 % opacity, a red border, rounded corners and a 90° turn; checks the stored values, format 7, a save and reload, pixels in the PNG and PDF exports and a thumbnail, and undo/redo; logs `image edit PASS/FAIL` and `image edit pixels …`) `imageEditor` (an edited, turned picture and its editor) `text` `codeBox` `table` `tableEdit` `zoomWindow` `minimap` `find` (pages panel with search) `pagesBookmarks` `pagesOutline` `ruler` `excerpt` `excerptOverlay` `tabs` (with `-debugOpen`: two more notes as tabs) `split` (and the first in the same tab, side by side) `database` (a table with typed columns, sorted) `databaseEdit` (and its editor) `sticky` (three sticky notes) `tape` (a sticky note with two cover tapes, one revealed, and the tape tool) `tapeLasso` (the same, everything on screen lassoed) `tapeShape` (a wobbly circle and line drawn with tape and held, snapped to shapes) `tapeErase` (the tape scene plus a stamp; the eraser hovers over the first tape and the stamp, which fade; logs `eraser hover PASS/FAIL`) `eraserCursor` (with `-sampleLibrary -openFirstNote`: the ring around the eraser's tip, for the stroke and the pixel eraser at the current zoom and twice it, while hovering and while erasing: as wide on screen as the eraser's width times the zoom and centred on the tip, gone when the pencil lifts or leaves and with another tool; logs `eraser cursor PASS/FAIL` and leaves the ring mid-screen for a screenshot) `eraserWidth` (with `-sampleLibrary -openFirstNote`, or `-debugOpen "강의 필기 (페이지)"` for a page note: the pixel eraser is PencilKit's `.fixedWidthBitmap` with each width slot's width, read back from the canvas's tool, `eraser width pixel PASS/FAIL`; then the stroke eraser is driven through its touch callbacks along a straight path at the thinnest and thickest slot, and at the thinnest in the zoom window, which this value opens: red test strokes 1.5 pt inside the tip's reach must go as the tip passes, those 1.5 pt outside stay, a tape under the path goes too, one undo brings them all back and redo takes them again, and with Back to Previous Tool the pen comes back; in the zoom window the ring follows the tip at the panel's magnification and every ring goes on lift; logs `eraser width stroke PASS/FAIL` per pass, then `eraser width bench` (the thickest tip zigzagged across the screen, milliseconds per move; add `-debugStress 3000 -debugOpen "스트레스 3000"` for a dense note) and `eraser width PASS/FAIL`) `stamp` (three sticky notes with stamps of each size, and the stamp tool) `blockTapMenu` (with `-sampleLibrary -debugOpen "회의 메모"`: the sticky scene with the pen; lists every gesture recognizer in the canvas as `block tap menu recognizer: …`, then checks that PencilKit's repeated-tap menu recognizer (`com.apple.PencilKit.progressiveTaps`) is enabled and waits for OpenInk's block tap gate, and that the gate claims a finger tap on a sticky note but not on empty canvas; logs `block tap menu PASS/FAIL`. Real taps still need a hand check) `exportCompare` (fills the visible area with every tool and saves the screen, the PDF export and the PNG export of the same area at the same pixel size, plus a per-stroke width report, to the app's `tmp/ExportCompare`; copy it off with `xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier io.github.jangmyun.openink --source tmp/ExportCompare …` and diff them. With `-debugOpen @page` or `@darkPage`, `@marginPage`, `@darkMarginPage` (and `-sampleLibrary`) it runs on a new A4 page note) `diagram` (a mind map and a flowchart) `diagramEdit` (and the mind map's editor) `chart` (bar, line and pie charts) `chartEdit` (and the first's editor) `graph` (two function graphs) `graphEdit` (and the first's editor) `math` (four formulas, then the editor on the first) `mathCanvas` (the formulas only) `frames` (two frames) `frameMove` (moves one with its ink) `frameResize` `framePreset` `frameMenu` (rename dialog) `frameOverlay` `frameExport` (logs the exported frame's PDF and PNG size) `pasteClipboard` (with `-sampleLibrary`: puts a picture, then text, then OpenInk ink on a private pasteboard — never the real clipboard — opens the touch-and-hold paste menu at a spot and pastes through it, checks each lands there and one undo removes it, and that an empty pasteboard shows no menu; logs `paste PASS/FAIL`) `importImages` `importDocs` (imports every file in the app's `tmp/DebugImportDocs`; copy them there with `xcrun devicectl device copy to … --destination tmp/DebugImportDocs`) `newWindow` `settings` `tips` (Settings scrolled to Support OpenInk, decision 0034, for a screenshot: waits up to 20 s for StoreKit and logs `tips PASS/FAIL` with how many of the three tips loaded, their names and prices, or why none did, and whether the launch listener for `Transaction.updates` is on; then the section's strings in the running language as `tips strings: …`. Never buys anything. An app launched with `devicectl` doesn't use `OpenInk.storekit`, and the products exist only for the App Store bundle ID once they're live, so a test build logs `products loaded: 0 of 3` and shows the unavailable note; see [Testing tips](#testing-tips)) `newPageNote` `librarySelect` (with `-sampleLibrary`: selection mode picks two notes and moves them to a folder through the folder picker's move, makes a folder inside 수업 through the New Folder prompt, moves the 물리 folder into 아이디어, tries to move 수업 into its own subfolder (refused), drops a note and a folder on All Notes, then rereads the library from disk and checks every note's folder and every folder's parent; logs `library PASS/FAIL`) `librarySelecting` (with `-sampleLibrary`: the 수업 folder in selection mode with a subfolder and two notes picked; logs the new strings in the running language as `library strings: …`) `folderPicker` (the same, with the folder picker open) `folderStyle` (with `-sampleLibrary`: gives 수업 a preset color and a symbol, 수학 a custom color and an emoji, styles and then clears 아이디어, rereads the library from disk and checks the values, that other folders and every note are unchanged, what the sidebar, cards, pickers and menus read, and that every catalog symbol exists on the device; logs `folder style PASS/FAIL` and the new strings as `folder style strings: …`) `folderStyleEditor` (with `-sampleLibrary`: the Customize sheet for 수업) | `libraryOrder` (with `-sampleLibrary`: checks that All Notes shows the top-level folders and loose notes, including a note whose folder is gone, and 수업 its subfolders and notes together; that each sort (edited, created, name) orders folders and notes as decision 0030 says, with and without folders first; reorders 수업 in manual order three times (one note to the front, a folder after a note, two picked items together to the end) through the grid's card drop handler, rereads the library from disk and checks the order, and that switching sort and back keeps it; drops a note on the middle of a folder card (moves into it) and checks that items arriving in a folder, moved or new, go on top of its manual order; checks Move Earlier/Later (the menu and VoiceOver alternative to dragging) through the same handler; that a refused drop on a card's edge (수업 into 물리) shows the error; that a note restored from Recently Deleted goes on top; deletes 수학 (after giving it a subfolder) and checks that its notes and subfolder land in 수업 on top of its manual order, in their old order, with nothing else changed; and that Recents lists every note, last edited first. Puts the sort settings back; logs `library order PASS/FAIL`, the order under each sort, the new strings as `library order strings: …`, and the library's count strings for 1 and 2 as `library order counts 1: …` / `counts 2: …` to check English plurals) `audioSync` (with `-sampleLibrary -openFirstNote`, decision 0031: makes a synthetic recording with the speech synthesizer — a tone if that yields nothing — instead of the microphone, whose prompt can't be answered from a console; adds three strokes dated inside it and one before it, attaches it, saves and reloads and checks the recording, the strokes' dates and format 8; seeks to just after the second stroke and checks which strokes are highlighted and that the overlay paints over the stroke being played but not over ink after the playhead or from before the recording; taps the third stroke and checks playback jumped to one second before it, and that a stroke from before the recording doesn't jump; transcribes the audio on the device only if speech recognition is already allowed for the app (no prompts), else logs why not; logs `audio PASS/FAIL` and `audio dictation: …`) `audioInterrupt` (with `-sampleLibrary -openFirstNote`: records a synthetic tone in place of the microphone, posts an audio interruption and later a route change (headphones gone); each must end the part, add it to the note and leave the recorder paused and interrupted with the elapsed time right; then playback must pause on both; logs `audio interrupt PASS/FAIL`) `audioCrash` then `audioRecover` (two launches, each with `-sampleLibrary -openFirstNote`: the first records a synthetic tone for 2.5 s and terminates the app mid-recording; the second gives the part left pending to the open note, recovers it and checks it plays, saves as format 8 and is no longer pending; logs `audio recover PASS/FAIL`) `audioSaveFail` (with `-sampleLibrary -openFirstNote`: makes the save that should list a finished part fail; the part must stay pending, marked attached, with its audio, the next save must write it, reopening must not add it twice, and deleting the recording while its part is still pending must not bring it back on the next open; logs `audio save failure PASS/FAIL`) `audioCrashAfterStop` (records 2 s, stops and terminates before the part is encoded or saved; run `audioRecover` next) `audioBackground` (with `-sampleLibrary -openFirstNote`: with "Keep Recording When Locked" injected off — the saved setting isn't touched — leaving the foreground must pause recording and keep the part; injected on, recording must go on; logs `audio background PASS/FAIL` and the setting's strings) `audioLowSpace` (with `-sampleLibrary -openFirstNote`: injects 400 MB of free space — recording must not start — then 2 GB, records a synthetic tone and drops it to 400 MB; recording must stop with a message and keep what was recorded, with nothing left pending, and a start refused after that must leave the recorded time shown; logs `audio low space PASS/FAIL`) `audioOverlay` (with `-sampleLibrary -debugStress 3000 -debugOpen "스트레스 3000"`: dates the strokes across a 30 s synthetic recording, then pans without and with playback; logs `audio overlay: …` frame rates and `audio overlay work: …` sync and render times) `audioPanel` (with `-sampleLibrary -openFirstNote`: the same recording with a stand-in transcript, the player open and paused halfway, the ink being played highlighted; logs the new strings as `audio panel open: …`) `textDocument` (with `-sampleLibrary`, 0033 spike: makes a new text document, types headings, a paragraph, list, checklist, quote and code through the text view with typed shortcuts, ticks the checklist item, bolds a word and undoes/redoes it, saves, reloads from disk and compares the blocks, checks format 9, the search text and that a store reading only up to format 7 refuses the note; logs `text document PASS/FAIL` and the note as Markdown; then sketch strips, exports, cut and composed text, tables (insert, edit, undo, kept by marks/styles, drawn, searchable, exported) and a simulated Writing Tools session, each logging its own `text document … PASS/FAIL` line, the last with whether Writing Tools is available on the iPad) |
| `-debugSelfTest` | Run round-trip checks in a temporary store (among them `folder style`: an old `folders.json` re-saves byte for byte, styled folders round-trip; `library ranks`: old `meta.json`, `note.json` and `folders.json` without ranks re-save byte for byte, arranging rewrites only what moved, and the manual order survives reopening; `library while open`: a note open in an editor is moved, favorited, renamed, tagged and reordered by the library, and the editor's next saves keep all of it; `rank renumber`: renumbering 150 notes leaves the main thread at once and the order survives reopening); logs `[OpenInk] selftest … PASS/FAIL` || `-debugFuzz <seed> <steps>` | With `-sampleLibrary`: random, interleaved editing and library steps through `NoteDocument` and `Library` in a temporary store (ink, erasing, lasso move/resize/rotate/style/copy/paste/duplicate/delete, shapes, undo/redo bursts, pictures and their edits, text boxes, sticky notes, stamps, tapes, tables, frames, pages, save and reload, reopening; creating, renaming, duplicating, deleting, restoring and moving notes and folders, manual order, sorts, folder style, favorites, tags). After each step checks undo-all/redo-all, save → reload, the format version and that the library stays whole; logs `[OpenInk] fuzz PASS/FAIL seed … step … op …` and the last steps. `-debugFuzzSeeds <n>` runs n seeds, `-debugFuzzList <a,b,…>` runs just those seeds, `-debugFuzzRemote` makes the store synced (coordinated) and adds an "another device" step that writes a stroke (and maybe a title or tags) into an open or closed note, then has the open editor reload or merge and checks the stroke shows and is saved, `-debugFuzzVerbose` logs every step. `-debugRenderRace` renders ink and reads handwriting on several threads at once and logs `render race PASS/FAIL` Audio: `audio recovery` (a pending recording cut off mid-write still encodes up to its last sample) and `audio` (a note without recordings re-saves byte for byte, a note with a recording and transcript round-trips as format 8, deleting the recording removes its files, transcript text a merge left behind is rebuilt and saved on open). |
| `-debugAudioOrphans` | With `-sampleLibrary`: writes four pending recording parts (two days old for an existing note, one for a note that doesn't exist, one a minute old, one already listed by a note in Recently Deleted) and runs the launch sweep: the first must be attached to its note on disk and kept until a sweep an hour later sees the note still lists it, the second must become a new "복구된 녹음 …" note, the third must be left alone and the fourth removed without a new note; logs `audio orphans PASS/FAIL` |
| `-debugFuzzAudio <seed> <steps>` | With `-sampleLibrary` (decision 0031): opens a new note (a page note for odd seeds) and mixes, at random, recording with a synthetic tone (start, pause, resume, stop, minutes of audio at once, quick bursts), interruptions, route changes, backgrounding with "Keep Recording When Locked" on or off, low space, failed saves, simulated termination (the part's file left unclosed) with recovery on open or by the launch sweep, playback (play, pause, seek, scrub, speed), jumps from ink, deleting recordings (also the one playing), sharing, drawing, erasing, undo, closing and reopening (also mid-encode), duplicating, trash and restore, transcripts, merges with another device's version (open or closed) and launch sweeps. After each step it checks: every listed recording has its file, plays for its listed length and matches what was recorded; every part is listed once or still pending; deleted recordings stay deleted; elapsed time never goes back and matches the parts; format 8 iff recordings; save → reload equality (recordings, stroke dates, transcript text); the playback highlight covers exactly the strokes of the last 3 s; other notes unchanged. Logs `[OpenInk] fuzz audio FAIL seed … step … op …` (with the last ops) or `PASS seed …`. `-debugFuzzSeeds <n>` runs n seeds from `<seed>`; `-debugFuzzKill` then terminates the app mid-recording, and the next fuzz launch checks the part became a playable recovered note; `-debugFuzzPace <f>` scales the waits between steps (0.5 fits 300 steps in one launch); `-debugFuzzVerbose` logs every step with its time, pending parts at each reopen and each delete |
| `-debugFuzzDocument <seed> <steps>` | With `-sampleLibrary`: random, interleaved edits of a new text document (0033) through its real text view in its own temporary folder — typing (emoji, Korean composed through marked text, CJK, RTL, long paragraphs), pastes with line breaks, typed shortcuts, marks and styles over random ranges, indents, checklists, strips and tables (inserted, deleted, drawn on, edited), undo/redo bursts, Writing Tools sessions, cut attempts, saves mid-edit, a second store changing the note on disk, reopening, exports. After every step the view and the model must hold the same blocks and a reload must give the same blocks (ids too); strips and tables go only when deleted; every few steps all is undone back to where the stretch began and redone; saves reload equal at format 9; exports hold every paragraph. Logs `[OpenInk] fuzz document PASS/FAIL seed … step … op …` with the last operations, and `fuzz document DONE`. `-debugFuzzSeeds <n>` runs n seeds from `<seed>` on; `-debugFuzzVerbose` logs every step; `-debugFuzzUndoText` only asks undo to bring back text, strips and tables (not paragraph styles and marks); `-debugFuzzKeyboard` makes the text view first responder, which can hang the run in UIKit's keyboard task queue. A run stalled for 20 s logs `fuzz watchdog` with its phase and the main thread's stack |
| `-debugStress <count>` | With `-sampleLibrary`: add a note `스트레스 <count>` with that many handwriting-like strokes; with `-debugOpen "스트레스 <count>" -debugUI stress` it logs open time, memory, and frame times while panning and zooming (`[OpenInk] stress …`) |
| `-debugOCR` | Log handwriting recognition for the library |
| `-debugListFiles` | Log every file in the library folder with size and iCloud upload state (read-only) |
| `-debugFingerLasso` | A finger draws the lasso too (UI tests can't touch with a pencil); settings untouched |
| `-debugFingerDraw` | A finger draws ink for this launch (UI tests); settings untouched |
| `-debugInkSequence` | With `exportCompare`: after each stroke the pen switches to the next of every pen type at a thin, middle and thick width, then the highlighter, so a UI test drawing plain lines gets real PencilKit strokes of each |
| `-debugCaptureAfter <s>` | With `exportCompare`: no made-up ink; capture after this many seconds (a UI test draws meanwhile) |
| `-debugWidths` | Log the width PencilKit keeps for each requested pen width (0.5–6 pt in 0.1 steps) and each ink's valid range |
| `-debugMarker` | Log a highlighter stroke's color, thickness and see-through look on screen and in the PDF export, side by side (`[OpenInk] marker …`) |
| `-debugExport` | Export every note as PDF and PNG to the app's `tmp/DebugExport` |
| `-AppleLanguages "(en)"` | Run with the English UI (a system argument) |

To see the self-test log:

```sh
xcrun devicectl device process launch --device <UDID> --terminate-existing --console \
  io.github.jangmyun.openink -- -debugSelfTest | grep selftest
```

When you add a screen or behavior, add a `-debugUI` value that opens it and, where possible, a
`-debugSelfTest` check. Keep debug code inside `#if DEBUG` and never save the user's notes or settings.

### Testing tips

The tip jar ([0034](decisions/0034-tips.md)) uses StoreKit 2 only. `App/OpenInk.storekit` holds the
three consumables (`io.github.jangmyun.openink.tip.small`, `.medium`, `.large`; US$0.99, $2.99,
$9.99) and is the OpenInk scheme's StoreKit configuration (`storeKitConfiguration` in
`project.yml`). It applies only when you Run from Xcode: purchases are then local and free, and
Xcode › Debug › StoreKit › Manage Transactions shows them. It isn't in the app bundle, and archives
and Release builds use the App Store. To test against App Store Connect instead, clear the scheme's
StoreKit configuration and sign in to a sandbox account under Settings › Developer on the device.

## Measuring CPU and power use

Record every process for a while with Instruments' Activity Monitor template, then read OpenInk's
rows (`cpu-total`, `idle-wakeups`, `preventing-sleep`):

```sh
xcrun xctrace record --device <UDID> --template "Activity Monitor" --all-processes --time-limit 30s --output idle.trace
xcrun xctrace export --input idle.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="activity-monitor-process-live"]' > live.xml
```

Baseline (2026-12-05, iPad Air M2): library idle 0.0 % CPU; a note open and idle 6 ms of CPU in 30 s;
in the background `cpu-total` doesn't move, 1 wakeup in 24 s, not preventing sleep. A change that
raises these (a display link left running, a repeating timer, a background task never ended) is a bug.



Korean is the UI source language; English is in `App/Localizable.xcstrings` ([0008](decisions/0008-localization.md)).

1. Use SwiftUI literals as they are (`Text("…")`, `Label("…", systemImage:)`, `Button("…")`).
2. Wrap strings passed as `String` in `String(localized: "…")` (UIKit, enum `label`s, messages).
3. Check which keys are extracted:

   ```sh
   xcodebuild -exportLocalizations -project OpenInk.xcodeproj -localizationPath /tmp/loc \
     -exportLanguage en SWIFT_EMIT_LOC_STRINGS=YES
   ```

4. Add each new key to `strings` in `Localizable.xcstrings` with an English (`en`) value. Keep the
   format specifiers of the key (`%lld`, `%@`); when the order changes, number them (`%1$@`, `%2$lld`).
5. Run with `-AppleLanguages "(en)"` to check.

## Documentation

- Canonical docs are in English ([0013](decisions/0013-documentation-language.md)).
- When a feature is done, tick it in `docs/todo.md` and `docs/roadmap.md`, and in the `README.md`
  feature list if users can see it.
- Maintainer decisions go in [docs/decisions/](decisions/README.md).
- Update `last_verified` in a canonical document's front matter when you check its content against the code.
