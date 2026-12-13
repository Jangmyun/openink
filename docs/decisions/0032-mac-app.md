---
id: "0032"
title: Mac app
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0032. A Mac app through Mac Catalyst, from the same target and bundle id as the iPad app

## Status

accepted (maintainer, 2026-12-14):

- **Mac Catalyst** from the same app target, **same bundle id** (`io.github.jangmyun.openink`) and
  one App Store record, so a universal purchase.
- **"Optimize for Mac" idiom** (`TARGETED_DEVICE_FAMILY[sdk=macosx*]: "2,6"`; the iPad build keeps
  `"2"`), adopted after the review in the third pass below. Accepted first with the scaled idiom
  (77 %), which looked small.
- **Shortcuts on Mac and iPad:** New Infinite Note ⌥⌘N and Close Tab ⇧⌘W (⌘N and ⌘W stay with the
  system's New Window and Close), plus the menu commands listed in the second pass below.
- iCloud signing for the Mac is **not decided yet**: Mac builds are signed ad hoc without iCloud
  and keep notes in the app's sandbox container until it is.

## Context

The roadmap's stage 3 lists a Mac app, and the two-device sync test in `docs/todo.md` needs a second
device ("second iPad, or a Mac build"). Today OpenInk is iPad only:
[0005](0005-platform-and-tooling.md) fixes the target to iPadOS 26+, iPad only. A Mac app widens that
scope, so it needs a decision.

What is already in place:

- `OpenInkCore` declares `.macOS("26.0")` in `Package.swift` and has no UIKit dependency
  ([0006](0006-core-package.md)), so storage, merging, layout and recognition logic already build
  for the Mac.
- The app is SwiftUI with UIKit where needed, PencilKit for ink ([0004](0004-pencilkit.md),
  [0017](0017-canvas-renderer.md)), and a run-time-compiled Metal shader for paper
  ([0007](0007-paper-rendering.md)).
- Sync goes through the iCloud Drive container `iCloud.io.github.jangmyun.openink`
  ([0016](0016-sync.md)); any Mac app that joins it shares the same files and the same `NoteMerge`.

## Options

**A. "Designed for iPad" on Apple silicon Macs.** The unmodified iPad binary runs on M-series Macs;
it is an App Store Connect checkbox (and `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD`, on by default).

- Code: none. PencilKit, Metal and the iCloud container work as on the iPad (same bundle id,
  same entitlements, same purchase).
- Limits: Apple silicon only; the window behaves like a fixed-idiom iPad app (no Mac menus of our
  own, no Settings window, touch-style controls, iPad-sized layout scaled to the window); the app
  cannot be tailored for the Mac at all — any Mac-specific fix needs option B anyway.
- Can't be run from a local build without the App Store or Xcode's "My Mac (Designed for iPad)"
  destination, which still needs the maintainer's signing.

**B. Mac Catalyst** (`SUPPORTS_MACCATALYST: YES` on the existing app target).

- One target, one code base; `#if targetEnvironment(macCatalyst)` where behavior must differ.
- Two idioms: *scaled iPad* (`TARGETED_DEVICE_FAMILY: "2"`, the iPad layout drawn at 77 %, the
  smallest change) or *optimized for Mac* (`"2,6"`, Mac-sized controls and text at 100 %, which
  needs layout and control review).
- PencilKit: `PKCanvasView` draws with the mouse or trackpad (left button drags ink; there is no
  pressure or tilt, so pen width is the nominal width). `PKToolPicker` exists but OpenInk uses its
  own tool bar, so nothing changes. Apple Pencil APIs (`UIPencilInteraction` double-tap/squeeze,
  pencil hover, `UICanvasFeedbackGenerator`) compile and are simply never triggered.
- Metal: the paper shader compiles at run time on the Mac GPU as on the iPad.
- iCloud: same container and `ubiquity-container-identifiers`; Catalyst needs the App Sandbox
  entitlement and, for local signing, a Mac Catalyst provisioning profile for the same App ID.
- Menus, keyboard shortcuts, windows: Catalyst gives a standard menu bar (File › New Window, Edit ›
  Undo/Redo, Window, Help) and multiple windows from the existing scene support. App-specific
  commands (New Note, tools, Settings…) would be added with SwiftUI `.commands`/`UIKeyCommand`.
- Distribution: the same bundle id gives a universal purchase with the iPad app; one App Store
  Connect record, a Mac build uploaded from the same archive flow (`-destination 'generic/platform=macOS,variant=Mac Catalyst'`).
  Intel Macs are covered too.

**C. A native macOS target (SwiftUI/AppKit) sharing `OpenInkCore`.**

- Best Mac fit (real AppKit menus, toolbars, documents, windows), Intel and Apple silicon.
- PencilKit on macOS has `PKDrawing`/`PKStroke` (data and rendering) but **no `PKCanvasView`**, so
  the whole editor — ink input, eraser, lasso, ruler, shape snapping, undo — would be rewritten or
  ported to a custom NSView renderer. That is close to option C of
  [0017](0017-canvas-renderer.md) (months of work), for one platform.
- Every screen (library, editor, settings, import/export) is a second implementation to maintain.
- Same bundle id is possible for universal purchase, but this is a separate app target and a
  separate review surface.

## Recommendation

**B, Mac Catalyst, scaled iPad idiom first.** It builds today with no source changes (see the spike
results), runs the real editor with the real storage and merge code, and gives the maintainer the
second device for the two-device sync test as soon as it is signed with the iCloud container. A is a
subset of what B gives (and stops being offered once B ships, since the Catalyst build becomes the Mac
version); C costs a second editor and is not justified for a personal note app.

Then, in small, separately verified steps:

1. Sign the Catalyst build with the iCloud container and run the two-device sync test
   (iPad ⇄ Mac) from `docs/todo.md`.
2. Mac polish that doesn't touch the iPad: menu commands and shortcuts for the main actions, a
   Settings window (⌘,), a new window opening the library rather than a copy of the current note.
3. Decide later whether to move to the *optimized for Mac* idiom (`"2,6"`), after a layout review.

## Consequences if accepted

- [0005](0005-platform-and-tooling.md) gains "Mac via Mac Catalyst from the same target"; the iPad
  stays the primary platform and every change is still verified on the iPad first.
- `project.yml` sets `SUPPORTS_MACCATALYST: YES`, keeps the bundle id
  (`DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER: NO`, universal purchase), and signs the Mac build
  with `App/OpenInk-Mac.entitlements` (App Sandbox, user-selected files, network client, the same
  iCloud container).
- The verification gates add "builds for Mac Catalyst with no warnings" for `App/` changes.
  Mac-only behavior goes behind `#if targetEnvironment(macCatalyst)`.
- New Apple APIs must be checked for Catalyst availability before use (most UIKit/PencilKit API is
  available; a few iOS-only ones are not).
- Debug launch arguments work on the Mac (run the binary in `Contents/MacOS` with the arguments).

## Spike results (2026-12-13, Xcode 27.2, macOS 26.6.2, branch `feat/mac-catalyst-spike`)

How it was run (no team id in the repository; the Mac build was signed ad hoc with only the App
Sandbox entitlement, so it can't reach iCloud and uses its own container,
`~/Library/Containers/io.github.jangmyun.openink`):

```sh
xcodegen generate
xcodebuild -project OpenInk.xcodeproj -scheme OpenInk \
  -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath <dd> \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
  CODE_SIGN_ENTITLEMENTS=<a plist with only com.apple.security.app-sandbox and files.user-selected.read-write> build
NSUnbufferedIO=YES <dd>/Build/Products/Debug-maccatalyst/OpenInk.app/Contents/MacOS/OpenInk -sampleLibrary -debugOpen "선형대수 3주차"
```

Screenshots are in `/Users/chu-ingyu/projects/.openink-agents/mac-shots/` on the maintainer's Mac
(not in the repository).

**Builds**

- Mac Catalyst (scaled iPad and optimized-for-Mac idioms): builds with **no errors and no warnings,
  and no source changes** — `UIPencilInteraction`, hover, `UICanvasFeedbackGenerator`, Vision
  handwriting recognition and PDFKit are all available on Catalyst. No `#if` guards were needed.
- iPad build: unchanged and warning-free; its entitlements are still `App/OpenInk.entitlements`
  (the Mac file applies only to `sdk=macosx*`).

**Works**

- Launch, library with folders, tags, thumbnails (`01-library.png`).
- Opening notes: infinite (`02-note.png`), page note with ruled paper (`14-page-note.png`), dark grid
  paper; the log shows `paper renderer: Metal` (`15-dark-grid-paper.png`).
- Drawing with the mouse: the pen draws with the left button even with "Draw with Finger" off
  (`03-mouse-draw.png`); the thumbnail updates on returning to the library (`04-library-after-edit.png`).
- New infinite note from the + menu, drawing, Edit › Undo, ⌘Z and ⇧⌘Z, quit (⌘Q) and reopen keeps the
  strokes (`05-empty-library-new.png`, `06-new-note-drawn.png`, `08-menu-undo.png`, `10-cmd-z.png`,
  `11-reopened.png`). Files land in the sandbox container's `Documents/Notes`.
- Without iCloud entitlements the app falls back to the local library, inside its own sandbox
  container; Settings says "Saved on this device only" (`18-settings.png`).
- `-debugSelfTest`: every check passes (23 PASS lines, no FAIL), including undo, pages, PDF pages, image
  edits, sync merge, library move and folder style (`selftest.log`).
- Window resizing relayouts the editor (`16-resized.png`); File › New Window opens a second window.
- Optimized-for-Mac idiom (`TARGETED_DEVICE_FAMILY=2,6`, not committed): launches and shows the
  editor at 100 % with Mac-style pull-down buttons (`19-mac-idiom-note.png`).

**Looks wrong or is missing**

- File › New Window restores the current note, and the second window shows "Can't Open Note — This
  note is open in another window" (`17-second-window.png`). A new Mac window should open the library.
  *(Fixed in the second pass, below.)*
- Menus are only the Catalyst defaults: no New Note, tools, Export or Settings… (⌘,) commands; the
  app's own shortcuts aren't in the menu bar. *(Fixed in the second pass.)*
- iPad wording on the Mac (e.g. "only Apple Pencil writes and fingers move the page" in Settings).
  *(Fixed in the second pass.)*
- Scaled idiom: text and controls are small (77 %), as expected for that mode.

**Not verified**

- iCloud on the Mac and the two-device sync test: needs signing with the maintainer's team and the
  iCloud container (`DEVELOPMENT_TEAM=… -allowProvisioningUpdates`, which registers the Mac and a
  Mac Catalyst profile in the developer account — left to the maintainer).
- Trackpad/mouse-wheel scrolling and pinch zoom on the canvas: synthetic scroll events from a script
  didn't reach the app (the library didn't scroll either), so this needs a hand test.
- Lasso, eraser, shapes, text boxes, import/export and share sheet with the mouse.
- Mac App Store packaging (archive, upload, review).

### Second pass (2026-12-13): windows, menus, Mac wording

Changes (the iPad build stays warning-free; Mac-only behavior is behind
`#if targetEnvironment(macCatalyst)`):

- **New windows start at the library.** The "Can't Open Note" window came from the debug launch
  arguments: every new window ran `-debugOpen`/`-openFirstNote` again and tried to open the note the
  first window had. Debug launch arguments (and `-debugSelfTest`) now act once per launch, on the
  first window. A window the system opens later (File › New Window on the Mac, a second Stage
  Manager window on iPad) starts at the library; scene restoration (`@SceneStorage`) is unchanged
  and still skips notes open in another window. Checked on the Mac with a note open:
  `30-new-window-library.png`.
- **Menu bar and ⌘ shortcut list** (`App/AppCommands.swift`, SwiftUI `.commands` with
  `focusedSceneValue`, so each item acts on the window in front and is disabled when it can't):
  - OpenInk › Settings… ⌘, (`31-settings-mac.png`).
  - File › New Infinite Note ⌥⌘N (`27-opt-cmd-n-new-note.png`), New Page Note… ⇧⌘N, Import… ⌘O,
    Export as PDF… ⇧⌘E (the save panel on the Mac, `32-export-pdf-panel.png`; cancelled, nothing
    saved), Close Tab ⇧⌘W (`28-shift-cmd-w-close-tab.png`).
  - View › Zoom In ⌘+, Zoom Out ⌘−, Actual Size ⌘0, Show All Ink ⌥⌘0, Minimap (infinite notes),
    Show Pages ⌥⌘P (page notes) (`26-lasso-zoomed-in.png`).
  - Tools › Pen, Highlighter, Eraser, Lasso ⌘1–⌘4 (`25-cmd-1-pen.png`). These shortcuts moved from
    the tool bar buttons to the menu; ⌘N/⇧⌘N moved from the + menu's buttons the same way.
  - **⌘N and ⌘W stay with the system's File › New Window and Close.** A SwiftUI command with ⌘N
    stops the app at launch ("Replacement elements contain duplicates"), one with ⌘W is silently
    dropped, and moving the system items to other keys in `buildMenu` showed the new keys in the menu
    but left them unhandled. The maintainer should decide whether ⌥⌘N / ⇧⌘W are acceptable.
- **Mac clicks on cards.** A click on a note or folder card in the library didn't open it: the
  card's drag interaction (`.draggable`) swallows the click on the Mac. Cards and tab chips aren't
  draggable on the Mac (`App/MacCatalyst.swift`); moving notes and folders goes through the context
  menu and selection mode there. Clicking a card opens it now (`29-card-click-opens.png`).
- **Tool changes crashed on the Mac.** Choosing another tool (click or ⌘1–4) stopped the app: SwiftUI
  ran the tool bar's change animation on its render thread, where Swift 6's main-actor check traps.
  The tool bar changes without that animation on the Mac only.
- **Mac wording.** Settings hides "Draw with Finger" and the two/three-finger tap toggles (the mouse
  always draws; there are no finger taps) and says "Drag with the mouse or trackpad to write; scroll to
  move around." (`31-settings-mac.png`); the storage row shows a laptop; the backup footer doesn't
  mention the Files app; the empty Favorites view says "Control-click a note to add it to Favorites."
  (`23-favorites-mac-hint.png`). New strings are in the catalog with English.

Checks: `-debugSelfTest` on the Mac, 23 PASS and no FAIL (`selftest-mac2.log`); the iPad device build
(`build-test.sh`) has no warnings, and the iPad test app on the device passes `-debugSelfTest` too
(23 PASS, no FAIL, `selftest-ipad.log`).

Trackpad scrolling and pinch zoom: the canvas is a `PKCanvasView`, a `UIScrollView` with minimum
and maximum zoom scales (0.1–8 on infinite notes, 0.3–6/8 on page notes), and Catalyst turns
two-finger scrolling and trackpad pinches into that scroll view's pan and zoom; the lasso and tape
tools only change the pan gesture's *touch* types, not its scroll types. Scroll events posted from
a script never reached the app (nor the library's scroll view), so this is a **hand test** before
release.

Still open on the Mac: the hand test above; dragging notes onto
folders isn't possible (by design above); a menu item's checkmark for the current tool; the
optimized-for-Mac idiom.

### Third pass (2026-12-14): "Optimize for Mac" idiom

The Mac build now uses the Mac idiom (100 % scale, Mac controls); the iPad build is unchanged.
Reviewed with screenshots (`m01`–`m15` in the screenshot folder):

- Library (`m01-library.png`), editor (`m02-editor.png`), tool bar at the top, bottom, leading
  edge, floating and floating vertically (`m03-toolbar-*.png`): right sizes, no changes needed.
- Popovers: pen types, color, width, palette, paper, eraser options, lasso Style
  (`m04-*.png`, `m06-lasso-style.png`, `m12-eraser-options.png`): fine. The color popover shows the
  Mac's own color grid with "Show Colors…". The lasso's edit menu (Style, Cut, Copy, Duplicate,
  Delete) is a compact Mac bar (`m05-lasso-menu.png`).
- **Sheets were too small**: on the Mac a sheet takes its content's ideal size, so Settings,
  Customize Folder, Move to Folder, New Page Note, Edit Tool Bar and the photo, math, table, graph,
  chart, diagram and sticky editors opened as small boxes. They now get a form-sheet size on the
  Mac (`macSheetSize`, `App/MacCatalyst.swift`): `m07-settings.png`, `m08-folderStyleEditor.png`,
  `m09-folderPicker.png`, `m10-imageEditor.png`, `m11-newPageNote.png`, `m14-toolbarEdit.png`,
  `m15-mathEdit.png`. The pages panel keeps its page size (`m13-pages.png`).
- **Cancel showed as "C…"**: the Mac bar draws a sheet's cancel item as a round icon button. Sheet
  Cancel buttons show the xmark symbol on the Mac (`SheetCancelButton`), text on iPad.
- Menus are the same as in the second pass.
- The `-debugUI lassoStyle` check selects nothing on the Mac in both idioms (it lassoes before the
  note is centered); Style itself works when lassoed by hand (`m06-lasso-style.png`). Not a user
  problem; the debug check's timing should be fixed separately.

Checks: `-debugSelfTest` 23 PASS / 0 FAIL on the Mac (`selftest-mac3.log`) and on the iPad test app
(`selftest-ipad2.log`); the iPad device build (family 2, unchanged) and the Mac build have no
warnings.

## Mac App Store submission checklist

What the maintainer prepares for the Mac version in the existing App Store Connect record:

- **Platform:** add macOS to the same app record (App Store Connect › the app › Add Platform ›
  macOS). The Catalyst build uses the same bundle id, so it becomes a universal purchase with the
  iPad app; no new record or price.
- **Build:** archive with `-destination 'generic/platform=macOS,variant=Mac Catalyst'` and upload
  as for iOS. Automatic signing needs the App ID's Mac Catalyst capability and a Mac App Store
  profile, created when the maintainer first archives with the team (not done in the spike).
- **Entitlements review:** `App/OpenInk-Mac.entitlements` has App Sandbox (required on the Mac App
  Store), user-selected files read-write (import, export, backup), network client (iCloud), and the
  same iCloud container keys as the iPad app. Apple asks no extra questions for these; any
  temporary-exception entitlement would need a justification (none are used).
- **Idiom:** "Optimize for Mac" (`UIDeviceFamily` 6 in the Mac build).
- **Screenshots:** Mac screenshots at 16:10 — one of 1280×800, 1440×900, 2560×1600 or 2880×1800
  pixels; 1 to 10 images. They can be taken from a window at that size with `screencapture -l`.
- **Category:** the same primary category as iOS (Productivity, from
  `INFOPLIST_KEY_LSApplicationCategoryType: public.app-category.productivity`).
- **Export compliance:** same as iOS (`ITSAppUsesNonExemptEncryption: NO` is in the Info.plist).
- **Privacy:** the privacy label and `PRIVACY.md` are the same (no data collected); the Mac adds no
  tracking or data collection.
- **Age rating, description, keywords, support URL:** shared with the iOS version; mention the Mac
  in the description (mouse and trackpad drawing, menu shortcuts).
- **Minimum macOS:** `LSMinimumSystemVersion` 26.0, from the iOS 26 deployment target.
- **Review notes:** say that the Mac draws with the mouse or trackpad and that iCloud sync uses the
  same container as the iPad app (once iCloud signing is decided).

## Alternatives considered

- A, "Designed for iPad": zero work but no way to fix anything Mac-specific, and Apple silicon only.
- C, native macOS target: no `PKCanvasView` on macOS, so the editor would be rewritten.

## What the maintainer must decide

Decided on 2026-12-14 (see Status): 1, 2 and 3. Item 4 (iCloud signing for the Mac) is still open.

1. Whether to widen [0005](0005-platform-and-tooling.md) to include the Mac (and through which option).
2. Scaled iPad idiom now and the Mac idiom later, or the Mac idiom from the start.
3. Same bundle id and universal purchase (recommended), or a separate Mac app record.
4. Whether to sign the Mac build with the iCloud container now, for the two-device sync test.
