---
id: "0004"
title: PencilKit is the ink engine for now
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0004. Ink input and rendering use PencilKit for now

## Context

Building Apple Pencil latency, pressure, palm rejection, lasso and a ruler ourselves would be costly.

## Decision

- One `PKCanvasView` per note (a large canvas for infinite notes; pages stacked vertically for page notes).
- Ink is saved as Core's `InkContent` (strokes and points), not in PencilKit's format, so the data
  survives a renderer change.
- Paper, PDF pages, photos and text boxes are separate layers below and above the canvas.

## Open question

Whether very large infinite notes need a Metal tile renderer is not decided yet (`docs/todo.md`).
