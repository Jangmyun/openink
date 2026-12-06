---
id: "0021"
title: Math blocks typeset with SwiftMath
status: accepted
date: 2026-12-06
deciders: [Jangmyun]
supersedes: []
---

# 0021. Math blocks: LaTeX typed into a box, typeset natively with SwiftMath

## Status

accepted (maintainer, 2026-12-06)

## Context

The roadmap lists math (LaTeX) blocks next to code boxes. Students write formulas all day, and a
typed formula stays sharp, searchable and editable where handwriting doesn't.

Two things need deciding before any code:

1. **How formulas are typeset.** iOS has no LaTeX math typesetter. Every option is either a
   third-party library — which [0005](0005-platform-and-tooling.md) rules out unless a record allows
   it — or a typesetter of our own.
2. **How a formula is stored.** It's a new kind of block, so older app versions must cope with notes
   that contain one ([0003](0003-local-first-storage.md)).

Candidates checked on 2026-12-06:

| Library | License | Last change | What it is |
| --- | --- | --- | --- |
| [SwiftMath](https://github.com/mgriebling/SwiftMath) | MIT | 2026-12 | Swift port of iosMath; draws with Core Text; math fonts bundled; no dependencies |
| [iosMath](https://github.com/kostub/iosMath) | MIT | 2026-08 | The Objective-C original |
| [KaTeX](https://github.com/KaTeX/KaTeX) | MIT | 2026-12 | JavaScript typesetter, would run in a WKWebView |

## Decision

- **Typesetting:** add [SwiftMath](https://github.com/mgriebling/SwiftMath) as a Swift package — the
  first third-party dependency, an exception to 0005 limited to this library. It is pinned to an
  exact version and updated on purpose, after reading its changes.
  - Formulas are drawn natively (Core Text): sharp at any zoom, vector paths in PDF exports, no web
    view, works offline.
  - Only the app target depends on it; OpenInkCore stays dependency-free and stores LaTeX as text.
- **Storage:** a new block kind, `math`, holding the LaTeX source, the font size and the color
  (placement as for text boxes). Notes containing math are written as format version 4; older
  versions keep the block as an unknown block and leave it alone, as they already do for tables.
- **Editing:** Insert › Math opens an editor with the LaTeX source, a live preview and buttons for
  common structures (fraction, root, power, subscript, sum, integral, matrix, Greek letters). A
  formula sits on the canvas like a text box: tap to edit, drag to move, lasso-able; it appears in
  PDF/PNG exports and its source in search.
- **Not included:** turning handwritten math into LaTeX (that needs a recognition model; generative AI
  is out of scope by [0001](0001-license-and-scope.md), and Vision doesn't read math).

## Consequences

- One external package in the build; its license is listed in the app's acknowledgements and README.
- If SwiftMath stops being maintained, the code is small enough (pure Swift, MIT) to vendor and keep.
- LaTeX that SwiftMath can't typeset (e.g. `\middle`) shows the source with an error mark instead
  of a formula; the source is never lost.

## Alternatives considered

- **KaTeX in a WKWebView:** the most complete LaTeX, but a web view per formula (or rendering to
  images) is slower and heavier on a canvas with many formulas, and PDFs would get pictures, not
  vector paths. Also a JavaScript dependency to bundle and update.
- **iosMath:** same engine, but Objective-C and less maintained than its Swift port.
- **A typesetter of our own:** no dependency, but TeX math layout (spacing classes, radicals,
  stacked scripts, delimiters, math fonts with an OpenType MATH table) is a large project of its own.
- **No math blocks; handwrite formulas:** stays the default, but gives no editable, searchable math.
