---
id: "0030"
title: Finder-like library and manual order
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0030. The library browses like Finder, sorts folders and notes together, and keeps a manual order

## Status

accepted (maintainer, 2026-12-13): the maintainer asked for exactly this — folders and notes shown
together like Finder, the existing sort criteria kept, and a separate way to put items in the order
they want

## Context

The library grid showed folders and notes separately. "All Notes" listed every note flat and no
folders; a folder showed its subfolders (by name, whatever the sort) and then its notes. The sort
menu (date edited, date created, name) applied to notes only, and there was no way to put items in
an order of one's own.

The maintainer asked (translated): "Instead of the right pane showing only folders or only notes,
show folders and notes together like Finder, intuitively. Keep the existing sort criteria for notes
and folders, and add a separate way to move items into the order I want."

## Decision

### Browsing

- **All Notes is the top of the library**, a place like a Finder folder: it shows the top-level
  folders and the notes that aren't in any folder, mixed in one grid. A folder shows its subfolders
  and its notes the same way. Breadcrumbs start at All Notes.
- Nothing becomes unreachable: a folder whose parent is missing, a folder that names itself as its
  parent, and a note whose folder is missing (deleted on another device) show at the top level, as
  the sidebar outline already did for folders.
- **Recents** (a new sidebar entry under All Notes) lists every note, last edited first, so the old
  "all notes at once" view stays one tap away. Like Favorites, tags, Recently Deleted and search
  results, it is a flat list of notes.
- Search still searches everything below the current place and shows flat results.

### Sorting

- The sort menu keeps **Date Modified, Date Created, Name** and adds **Manual**. Folders and notes
  follow the same criterion:
  - Name: `localizedStandardCompare` on the folder name and the note title (Finder's order).
  - Date created: `Folder.createdAt` and `Note.createdAt`, newest first.
  - Date modified: for a note its `updatedAt`; for a folder the newest `updatedAt` of the notes
    anywhere inside it, or its `createdAt` when it has none. Newest first.
- **Keep Folders on Top** (on by default, like Finder's setting) keeps folders ahead of notes, each
  group in the chosen order; off, they interleave. Manual order ignores it, and the menu hides it
  there.
- The sort and the toggle are app settings in user defaults (`librarySort`, `libraryFoldersFirst`),
  like the sort before.
- Flat lists have no manual order (they mix places): under Manual they show the last edited first.
  Recents is always last edited first.

### Manual order

- In Manual, dragging a card **to the edge of another card** (its outer quarters for a folder, either
  half for a note) places it before or after that card; a bar in the gap shows where. Dropping on
  **the middle of a folder card** still moves the items into the folder, shown by an outline. Outside
  Manual a drop on a folder card moves into it, as before.
- For people who can't drag, a card's context menu (and its VoiceOver actions) in Manual has
  **Move Earlier** and **Move Later**, which place it at its neighbor's edge through the same code.
- Picked items in selection mode are dragged together and keep their relative order. Items dragged
  in from another place (say a folder in the sidebar) move into this place and land where dropped.
- **New items go on top.** A note or folder made in a place, moved there (Move to Folder, a drop,
  a deleted folder's contents moving up), imported or duplicated comes first in that place's manual
  order. In a place never arranged, unranked items are newest first, so a new item is on top without
  a rank; moved items always get one.
- Choosing another criterion leaves the ranks alone; going back to Manual shows the same order.

### Storage

- `Folder` (in `folders.json`) and the note (`Note` in `note.json` and `NoteMetadata` in `meta.json`)
  gain an optional **`rank: Double`**, a fractional index: smaller first. It is library metadata, not
  note content, so no note format version changes.
- It is written only when set and read with `decodeIfPresent` (an unreadable value is dropped), so
  files without it read and re-save byte for byte.
- Placing an item between two ranked items gives it a rank between theirs: only that item is
  rewritten — one `meta.json` (and `note.json`), or `folders.json` for a folder — which keeps iCloud
  merges small. Items without a rank sort after ranked ones, newest created first; when an item is
  placed among them, the unranked items before it get ranks too. When the gap between two ranks gets
  smaller than 1e-6, the whole place is renumbered 1, 2, 3, ….
- A note merged after edits on two devices takes the rank of the side that changed it (`NoteMerge`).
  An editor saving a note that the library changed meanwhile (another window) keeps the library's
  title, folder, favorite, rank and tags (`NoteMerge.keepingLibraryChanges`, read from `meta.json`).
- Renumbering writes many notes; more than eight are written in the background, in order, while the
  grid shows the new order at once. A note restored from Recently Deleted goes on top of its place
  (or loses its rank if the place has no manual order).
- **Older apps (0.3.x)** ignore `rank`, and may drop it when they rewrite a note or `folders.json`;
  the item then sorts with the unranked ones. Accepted, as for folder colors in
  [0029](0029-folder-colors-and-icons.md).

The ordering and ranking rules live in OpenInkCore (`LibraryOrder.swift`) with tests.

## Consequences

- All Notes no longer shows every note at once; Recents does.
- Arranging a place for the first time can write several notes (the unranked ones ahead of the drop);
  after that a reorder writes one item.
- New strings: Recents, Manual, Keep Folders on Top, the empty-folder state and a hint in the sort
  menu (Korean and English).
- `-debugUI libraryOrder` checks browsing, every sort and manual order on a device;
  `-debugSelfTest` round-trips ranks and old files without them.

## Alternatives considered

- **An order list per folder** (say `order.json` with ids): reordering would rewrite one shared file
  per place, which conflicts when two devices arrange the same folder; ids of deleted or moved items
  linger. Per-item ranks touch only what moved.
- **Integer positions**: moving one item renumbers everything after it, rewriting many notes.
- **New items at the bottom**: matches unranked items needing no rank, but a new note would land out
  of sight in a long folder; the grid starts at the top, so new items go there.
- **Folders always first in Manual**: simpler, but the maintainer asked to arrange items freely, so
  folders and notes mix in Manual.
