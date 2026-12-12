---
id: "0024"
title: Stamps, and frames as board sections
status: accepted
date: 2026-12-12
deciders: [Jangmyun]
supersedes: []
---

# 0024. Stamps are a new block kind; board sections are the existing frames

## Status

accepted (maintainer, 2026-12-12): format 6; sections are frames; voting moves to stage 3

## Context

The roadmap's last single-user board elements are stamps, sections and voting (FigJam-style).
Sticky notes are done ([0022](0022-structured-blocks.md)). Voting only makes sense with other
people, so it belongs to board collaboration (stage 3).

FigJam's sections are named regions that carry their contents — what frames on infinite notes
already are ([0018](0018-frames.md)).

## Proposal

- **Stamps**: a new tool, **stamp**, next to the cover tape. Pick a stamp (👍 ❤️ ⭐ ✅ ❓ ❗ 🔥 💡)
  in its palette, then tap the canvas to place it. Works on page and infinite notes.
- A stamp is its own block, `stamp`: the symbol (an emoji string) and its size. Drawn as text by
  OpenInk, above the ink like tapes (stamps mark things). Touch and hold or the lasso moves it, the
  eraser removes it, undo covers placing and erasing. Exports and thumbnails show it.
- Tapping an existing stamp with the stamp tool removes it (as toggling a reaction off).
- **Format**: a new block kind. Notes with a stamp are **format version 6**, so 0.2.x refuses to
  open them ("made by a newer version") instead of showing them without the stamps.
- **Sections** = frames: no new block. The roadmap item is marked done by pointing to frames.
- **Voting** moves to stage 3, board collaboration.

## Questions for the maintainer

1. Format 6 (older apps refuse the note) or stay at 5 (older apps open it and keep the stamps as
   unknown blocks, but don't show them)? Proposal: 6, as the format version means "oldest app that
   can read it".
2. Is the stamp set above right?

## Result (2026-12-12)

- Stamps are kept with the other drawn blocks (`ItemContent.stamp`), so moving, the lasso, frames,
  saving and copying work as for sticky notes; on screen and in exports they're drawn apart, above
  the ink and under the tapes.
- The stamp tool reuses the tape tool's touch handling: a pencil tap (or a finger tap) places or takes
  off a stamp; tapping a stamp with another tool opens a small sheet to change or delete it.
- While the tape or stamp tool is selected, PencilKit's repeated-tap menu (Select All, Insert Space)
  is switched off: it opened over the taps.

## Alternatives considered

- **Stamps as sticky notes with an emoji**: no new block, but sticky notes are big, editable text
  squares; a stamp is a quick mark.
- **Stamps as PencilKit ink**: can't be drawn as emoji or tapped off.
