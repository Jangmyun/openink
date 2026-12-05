---
id: "0018"
title: Frames on infinite notes and converting between pages and frames
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0018. Frames are named regions on infinite notes; pages and frames convert into each other

## Status

accepted (2026-12-05), **frames only**. Converting between page notes and infinite notes is deferred:
a note keeps the format chosen when it was created. Conversion is reconsidered only when users ask for it.

## Context

The roadmap lists frames on infinite notes and "format conversion — pages ↔ frames". The block model
already has `BlockContent.frame(title:size:)` and `Placement.canvas(origin:)`
([0002](0002-block-tree.md)) but nothing uses them yet.

## Proposal

- **Frame** = a titled rectangle on an infinite note. Its children are the blocks whose center is
  inside it (ink tiles from 0015, photos, text boxes). Moving a frame moves its children.
- **Creating**: Insert → Frame, then drag a rectangle (same overlay as the area excerpt), or pick a
  size (A4, Letter, 16:9).
- **Using**: a frame list in the View menu to jump between frames; export a frame alone as PDF/PNG.
- **Page note → infinite note**: each page becomes a frame of the page size, laid out top to bottom
  with the same gap; ink, photos and text keep their positions inside.
- **Infinite note → page note**: each frame becomes a page (scaled to fit the chosen page size);
  content outside frames goes to extra pages, or the user is asked first.
- Conversion creates a **new note** and leaves the original untouched (undo-free and safe).

## Questions for the maintainer

1. Should frames be allowed to nest? (Proposal: no, not in the first version.)
2. Should conversion copy (new note) or convert in place? (Proposal: copy.)
3. Do PDF notes convert too? (Proposal: yes — each PDF page becomes a frame with the PDF page as its background.)

## Consequences if accepted

Implementation order: frame block and its rendering → creating and moving → frame list and export →
page ↔ frame conversion. Each step is one verified commit.

## Maintainer decision

- Frames on infinite notes: accepted as proposed (creating, moving with their contents, frame list, exporting a frame).
- Frames don't nest (question 1, as proposed).
- Page ↔ frame conversion (questions 2 and 3): **not now**. A note keeps the format chosen when it
  was created. When users ask for conversion, a new record revisits it, starting from this proposal.
