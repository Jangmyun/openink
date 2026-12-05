---
id: "0015"
title: How strokes are grouped into ink blocks
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0015. Group strokes into ink blocks by area, not by time

## Status

accepted (2026-12-05) — option B as recommended: 1024 pt tiles, a stroke stays whole in the tile of its center, existing notes are split on their next save.

## Context

Today an infinite note stores **all** its strokes in one `ink` block, and a page note stores one
`ink` block per page. The whole `note.json` is rewritten on every save. That is simple, but:

- Sync (0016) can only see "the ink changed", so two devices editing different corners conflict.
- Frames (0018), search snippets and future block types (charts, tables) need to know which strokes
  belong to which region.
- Saving cost grows with the size of the note, not the size of the change.

The block tree ([0002](0002-block-tree.md)) already allows many ink blocks; only the grouping rule is missing.

## Options

**A. By time gaps.** A new block whenever the pen rests longer than N seconds.
Matches "one thought, one block", but two blocks can overlap on the page, and moving or erasing
across them gets messy. Undo and lasso moves don't follow time.

**B. By area (spatial tiles).** Each stroke belongs to the block of the fixed tile (for example
1024 × 1024 pt) containing its center; page notes keep one block per page as today.
Deterministic, no overlap between blocks, small and local changes for sync, easy to load only the
visible tiles later. Blocks don't match "thoughts".

**C. By clustering.** Strokes close in space *and* time join a cluster; clusters become blocks.
Closest to how people see notes, but expensive to keep stable as strokes are added, erased and
moved, and hard to make deterministic across devices.

## Recommendation

**B (area tiles)** for storage, because sync, loading and conflict handling care about stable,
local units. "Thought" grouping (A or C) can still be computed on the fly for search snippets or
selection without being the storage unit.

Details to settle with the decision:

- Tile size (proposal: 1024 pt) and whether a stroke crossing tiles stays whole in the tile of its center (proposal: yes).
- Migration: existing single-block infinite notes are split on first save; `formatVersion` bumps.

## Consequences if accepted

- `NoteDocument` saves only tiles whose strokes changed; Core gets the tiling function with tests.
- Sync (0016) and frames (0018) build on these blocks.

## Result (2026-12-05)

Implemented in `InkTiles.swift` (`Note.canvasInk()` / `Note.setCanvasInk(_:)`):

- A tile block is placed at its tile's corner and its strokes are in tile coordinates.
- Tiles don't record the order between them, so strokes are read back ordered by `createdAt`
  (stable within a tile). Overlap order can differ from PencilKit's only for strokes drawn earlier
  but moved to the front, which PencilKit doesn't do on its own.
- Unchanged tiles aren't rewritten and keep their block ids; the editor adopts the saved block tree
  after each background save so ids stay stable across saves.
- A single ink block from before tiles becomes tile (0, 0) plus new tiles on the next save; no
  `formatVersion` bump was needed because older notes read the same way.
- 20 000 strokes on an iPad Air M2: open 0.76 s → 0.88 s (offset and ordering cost); panning 60 fps.
