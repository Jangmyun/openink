---
id: "0026"
title: Ruled pages with a margin line
status: accepted
date: 2026-12-12
deciders: [Jangmyun]
supersedes: []
---

# 0026. Ruled pages with a margin line are stored as ruled paper plus an optional flag

## Status

accepted (maintainer request, 2026-12-12)

## Context

The maintainer asked for a page paper like a school notebook: ruled lines with a red margin line
down the left, offered next to Cornell. `PaperPattern` is a plain string enum: a new case would make
older versions fail to read the note's paper, so the note would vanish from their library.

## Decision

- `PaperStyle` gains an optional `marginLine: Bool`, used only with the `lines` pattern. Papers
  without it are saved exactly as before; older versions ignore the field and show plain ruled
  pages. The format version doesn't change.
- The margin line sits at 20% of the page width, a full-height red line (fainter on dark paper),
  on screen (the paper shader), in PDF/PNG exports, thumbnails and swatches.
- In the paper popover it's its own choice, "여백 줄" (Margin Ruled), shown for page notes only,
  between Ruled and Cornell. Choosing any other pattern clears the flag.

## Alternatives considered

- **A new `PaperPattern` case**: simpler code, but notes with it disappear in older versions.
- **A Cornell option**: Cornell's title band and summary area don't belong on this paper.
