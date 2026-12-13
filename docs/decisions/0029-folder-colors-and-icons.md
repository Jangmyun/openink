---
id: "0029"
title: Folder colors and icons
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0029. Colors and icons for folders

## Status

accepted (maintainer, 2026-12-13): SF Symbols and emoji; no icons on notes (cards keep the first-page thumbnail); older apps may drop a color or icon they rewrite

## Context

While organizing notes, the maintainer asked for Noteful-style icons on notes and colors on folders.
Today a folder is a name and a parent (`Folder` in `folders.json`), and a note card shows its
first-page thumbnail and title (`NoteMetadata` in each note's `meta.json`). Every folder shows the
same blue symbol, which is hard to scan once there are many.

How other iPad note apps do it (web research, December 2026):

| App | Folders | Notebooks |
| --- | --- | --- |
| Noteful | Color from a palette and an icon from a searchable symbol set, chosen when creating or editing a folder | A preset cover when created; afterwards the first page is the cover |
| GoodNotes 6 | A Color/Icon sheet; icons **or emoji**. Had 9 preset colors; after 3,292 votes, added a full color picker with HEX (March 2026) | The first page is the cover; custom covers are imported templates |
| Notability | Press and hold › Edit: color and emoji (emoji for its cloud users only) | Preset cover pages (cloud only) |

The most common complaints are too few colors, too few icons, and covers tied to the first page.
None of the three puts an icon on individual notes.

## Proposal

### Folders: color and icon

- One **Customize** sheet with two parts, Color and Icon, reached from the folder's context menu
  (sidebar row and folder card) and from the new-folder prompt.
- **Color**: 12 presets that read in light and dark mode, plus **Custom** (the system color picker,
  which gives an eyedropper and HEX). Stored as sRGB hex.
- **Icon**: a curated, searchable set of SF Symbols (school, work, subjects, travel, …) **or an
  emoji** typed with the emoji keyboard. Stored as `{"symbol": "book"}` or `{"emoji": "📚"}`.
- Shown in the sidebar row (tinted icon), on folder cards in the grid (tinted card with the icon),
  in the folder picker of "Move to Folder", and in breadcrumbs.

### Notes: no icon

- Note cards keep the first-page thumbnail and title only (maintainer's choice). Custom covers (an
  image or color instead of the first page) are left for later; if they come, they're metadata, not
  an inserted page.

### Storage

- `Folder` gains optional `color: String?` and `icon: LibraryIcon?`. Encoded only when set, decoded with
  `decodeIfPresent`; `LibraryIcon` is in OpenInkCore with tests.
- They are library metadata, not note content: no note format version changes, and they sync
  through iCloud Drive with `folders.json`.
- **Older apps (0.3.x)** read `folders.json` and ignore the new fields. If an older app rewrites it
  (creating, renaming or moving a folder), the colors and icons are dropped; folders and notes are
  not otherwise affected. Accepted by the maintainer rather than keeping them in a separate file.

## Decided

1. Icons: SF Symbols and emoji.
2. Notes get no icon; the first-page thumbnail stays.
3. Older apps dropping colors and icons when they rewrite `folders.json`: accepted.
4. Covers: later.

## Consequences if accepted

- New strings for the sheet, colors and icon categories (Korean and English).
- The folder picker, sidebar, grid, tabs and search results read the new fields.
- `-debugSelfTest` gets a round trip of a colored folder with an icon, and of an old `folders.json`
  without the fields.
