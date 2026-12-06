---
id: "0023"
title: Cover tape for self-testing
status: accepted
date: 2026-12-06
deciders: [Jangmyun]
supersedes: []
---

# 0023. Cover tape: strokes that hide what's under them until tapped

## Status

accepted (maintainer, 2026-12-06; exports show tapes as on screen)

## Context

Students cover answers to test themselves (problem sets, wrong-answer notes). The highlighter
can't do this: it's see-through and can't be toggled. PencilKit strokes can't be made tappable or
kept above everything (pictures, PDFs, formulas), and a new PencilKit ink type doesn't exist.

## Decision

- A new tool, **cover tape**, in the tool bar next to the highlighter. Drawing with it makes a
  thick, opaque band in one of a few colors, above everything on the page (ink, PDF, pictures,
  blocks).
- **Tap a tape** to reveal what's under it: the tape turns into a faint outline. Tap again to
  cover. A finger tap works with any tool; a pencil tap works with the tape tool (with a pen, a
  pencil tap is a dot of ink). A button covers or reveals every tape on the note at once.
- Each tape stroke is its own block, `tape`: its points (relative to the block), width, color and
  whether it's revealed. Drawn by OpenInk, not PencilKit. Notes with tape are **format version 5**
  (the version 0022 introduced; no released build reads 5 yet, so no further bump).
- Draw and hold snaps a tape to a line or shape, as with the pens.
- The eraser removes tapes it touches; the lasso moves them; undo covers drawing, toggling and
  erasing.
- Exports (PDF/PNG) show tapes as they are on screen: covered tapes print as tape, for printing a
  quiz; revealed ones aren't printed.

## Consequences

- One more canvas layer above the ink (tapes need to cover the ink).
- Revealed/covered is saved with the note, so a note reopens as it was left.

## Alternatives considered

- **Highlighter variant (PencilKit marker):** can't be toggled or kept above pictures and PDFs.
- **Rectangles instead of strokes:** simpler, but drawing over a word with the pencil is faster and
  fits odd shapes.
