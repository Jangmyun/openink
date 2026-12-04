---
id: "0002"
title: Everything is a block tree
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0002. Everything in a note lives in one block tree

## Context

Ink, text, photos, frames — and later charts, tables and math — must work the same whatever the
note's format (infinite, paged, document).

## Decision

- `Note` in `OpenInkCore` holds a tree: `rootID` and `blocks: [BlockID: Block]`.
- A block has **content** (`BlockContent`: `ink`, `text`, `frame`, `image`, `textBox`, …) and a
  separate **placement** (`Placement`: `canvas(origin)`, `page(index, origin)`, `flow`), so the same
  content can move between infinite notes, page notes and documents by changing only its placement.
- New formats (charts, tables, …) are new `BlockContent` cases, not separate models per note type.

## Consequences

- A new block type comes with a Core case, backward-compatible decoding (`decodeIfPresent`) and tests.
- Screen-side types (`CanvasImage`, `CanvasText`, …) are built from blocks and turned back into
  blocks on save.
