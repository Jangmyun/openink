---
id: "0010"
title: One shared undo history
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0010. Ink, photos and text boxes share the canvas's undo history

## Decision

- Photos (insert, move, resize, delete) and text box edits register with the PencilKit canvas's
  `UndoManager`. Whatever the user did last, one undo should take it back.
- A text box edit, from starting to finishing, is one undo step.
- A deleted photo's file is kept until the note closes, so undo can bring it back.
- Two-finger tap = undo, three-finger tap = redo — except while the note is scrolling or zooming and
  for 0.5 s afterwards (a short pinch used to register as a tap and undo the last change).

## Consequences

Every new editing action registers undo and gets a round trip in `-debugSelfTest`.
