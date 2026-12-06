---
id: "0022"
title: Function graphs, charts, diagrams and sticky notes as blocks
status: accepted
date: 2026-12-06
deciders: [Jangmyun]
supersedes: []
---

# 0022. Function graphs, charts, diagrams and sticky notes are new block kinds, built without new dependencies

## Status

accepted (maintainer, 2026-12-06)

## Context

The roadmap's remaining block types are function graphs, graphs and charts, mind maps, flowcharts and
diagrams, board elements (sticky notes) and database views of tables. Each is a new `BlockContent`
case ([0002](0002-block-tree.md)), so the storage format grows and older versions must cope
([0003](0003-local-first-storage.md)). This record settles their shapes and the order, so each can be
built and committed on its own.

## Decision

All of them sit on the canvas like tables and formulas: insert from Insert, tap to edit in a sheet,
touch and hold to move, lasso-able, carried by frames, drawn as vectors in PDF/PNG exports and
thumbnails, their text in search. Notes that contain any of them are **format version 5**; older
versions keep them as unknown blocks and don't change them.

| Block | Stored content | Drawn with |
| --- | --- | --- |
| `graph` — function graph | functions as expressions in `x` (`sin(x)`, `x^2 - 3x + 1`, …) with a color each; x and y ranges; size; grid on/off | Core Graphics. The expression parser and evaluator live in OpenInkCore, with tests (no dependency) |
| `chart` — bar, line or pie chart | kind; its data as a small table (first row: series names, first column: labels; `TableContent` reused); title; size | Swift Charts (an Apple framework, not a third-party dependency) |
| `diagram` — mind map and flowchart | nodes (text, frame, shape: rectangle, rounded, ellipse, diamond; color) and edges (from, to, arrow or line, label); mind maps add "add child/sibling" and an automatic tree layout | Core Graphics |
| `sticky` — sticky note | text, color, size | UIKit/Core Graphics |

**Database views** don't need a new block: tables gain optional column types (text, number, date,
checkbox, choice) and a sort/filter per table, stored as optional fields in `TableContent`
(`decodeIfPresent`, still format 3).

**Order:** function graph → chart → diagram (mind map, flowchart) → sticky note → database views.
Each is one feature commit with its Core tests and a `-debugUI` screen.

## Consequences

- No third-party dependency is added (0005 holds; 0021's SwiftMath stays the only one).
- Function expressions are a small math language of our own: numbers, `x`, `+ - * / ^`, parentheses,
  implicit multiplication (`3x`, `2sin(x)`), `pi`, `e`, and `sin cos tan asin acos atan sqrt abs ln log exp`.
  LaTeX input for graphs is out of scope.
- Diagrams are edited in their own sheet, not freely on the canvas, to keep the canvas tools simple.

## Alternatives considered

- **One generic "shape canvas" block for diagrams and sticky notes:** more flexible, but a second
  canvas inside the canvas; the separate kinds are simpler to edit and to export.
- **Charts drawn by hand with Core Graphics:** no framework, but Swift Charts gives axes, legends and
  accessibility for free and ships with iPadOS.
- **A computer algebra library for graphs:** a dependency for what a small evaluator does.
