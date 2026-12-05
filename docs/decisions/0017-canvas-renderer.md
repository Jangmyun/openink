---
id: "0017"
title: Infinite canvas renderer
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0017. Keep PencilKit; load ink by tiles before considering a custom renderer

## Status

accepted (2026-12-05) — keep PencilKit (option A). Revisit B or C only when a real problem shows up in use or in the stress test.

## Context

The canvas is one `PKCanvasView` ([0004](0004-pencilkit.md)). Measured on an iPad Air M2: saving
2000 strokes costs 0.03 ms on the main thread after moving conversion off it, and zooming is smooth.
Very large infinite notes (tens of thousands of strokes) haven't been measured; PencilKit keeps the
whole drawing in memory and redraws what's visible.

### Measurements (2026-12-05, iPad Air 13 M2, `-debugStress`)

Handwriting-like strokes (24 points each), pen ink:

| Strokes | Open (decode + document) | Memory after open | Panning | Zoom out and back |
| --- | --- | --- | --- | --- |
| 2 000 | 0.3 s | 250 MB | 60 fps, 0 slow frames | 51 fps, 18/113 slow |
| 20 000 | 3.1 s (decode 2.7 s) | 341 MB | 60 fps, 0 slow frames | 49 fps, 29/134 slow |
| 50 000 | 7.8 s | 385 MB | 60 fps, 0 slow frames | 49 fps, 29/134 slow |

Drawing scales well: panning stays at 60 fps and zoom hitches don't grow with the stroke count.
The bottleneck is **opening**: decoding `note.json` is ~87 % of it and grows linearly. That is a
storage-format problem (see [0019](0019-compact-ink-encoding.md)), not a renderer problem.

## Options

**A. Keep PencilKit as is.** No work; unknown ceiling for huge notes.

**B. PencilKit + tiled loading.** Keep the editing canvas, but load only the ink tiles near the
viewport (with 0015's area tiles) into the `PKDrawing`, and draw far-away tiles from cached images.

**C. Custom Metal renderer and input.** Full control and no size ceiling, but latency, pressure,
palm rejection, lasso, ruler, eraser and accessibility all have to be rebuilt. Months of work.

## Recommendation

**A now, B when a measurement says so.** Add a stress test (`-debugSelfTest` with 20 000 and
50 000 strokes: load time, memory, frame time while zooming). If it stays within budget
(proposal: open < 1 s, 60 fps while panning), keep A. Otherwise do B. C only if B can't meet it.

## Consequences if accepted

- A stress test is added before any renderer work.
- The roadmap's "tile rendering" item becomes "measure, then tile loading if needed".

After [0019](0019-compact-ink-encoding.md): 20 000 strokes open in 0.76 s (decode 0.34 s), panning 60 fps, zoom 49 fps.
