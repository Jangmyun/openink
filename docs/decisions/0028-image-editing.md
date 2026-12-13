---
id: "0028"
title: Picture editing — non-destructive crop, opacity, turn, border and corners (format 7)
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0028. Pictures are edited non-destructively; edited pictures make a note format 7

## Status

accepted (maintainer, 2026-12-13)

## Context

A tester asked to edit pictures placed in a note: crop them, fade them, turn them, give them a
frame and rounded corners. A picture is an `image` block ([0002](0002-block-tree.md)): a JPEG file
in the note's folder, shown at a size, placed on the canvas or a page. It had no other attributes,
and the lasso only rotated ink because "objects keep no angle".

Two things had to be settled: whether an edit changes the picture's file, and how notes with edits
behave in older versions (0.3.x), which would read the block and silently drop fields they don't
know — and then write the note back without them.

## Decision

- **Crop is non-destructive.** The original file is never changed. The block stores the visible
  part as a rectangle in the original picture's coordinates scaled to 0–1. Crop can be changed again
  later or reset to the whole picture. Cropping keeps the picture's scale, and the kept part stays
  where it was on the canvas.
- **Opacity** 0–100 % (applies to the picture; a border stays solid).
- **Border**: optional, on or off, a few fixed colors (dark, white, blue, red, orange) and three
  widths; drawn inside the picture's frame. **Corner radius** as a fraction of the shorter side
  (0–50 %), so it keeps its look when the picture is resized.
- **Free rotation**: the selected picture shows a dot handle above its top edge (a short line from
  the top middle to a dot, like the lasso's), dragged to any angle, snapping to 0°/90°/180°/270°
  within 4°. The angle (degrees, clockwise) is stored on the block. The block's size and position
  stay the picture's frame before turning; it turns about its middle. Hit testing and resizing
  follow the turned shape.
- **Storage**: one optional `edits` object on the image block — `crop`, `opacity`, `rotation`,
  `border` (`color`, `width`), `cornerRadius` — each written only when it differs from the default,
  and read with `decodeIfPresent`. An unedited picture is written exactly as before.
- **Format 7**: a note with at least one edited picture is format version 7; other notes keep the
  version they had (2–6). `NoteMetadata.currentFormatVersion` is 7. Apps that read up to format 6
  (0.3.x) say the note needs a newer version instead of opening it without the edits.
- The lasso keeps rotation for ink only: with pictures selected it moves and scales them (a turned
  picture keeps its angle), which needs no new rule.

## Consequences

- Screen, PDF and PNG export, thumbnails and excerpts draw the same crop, opacity, turn, border and
  corners from the same values.
- Undo: one step per editor session (Done), one per rotation drag, like the other block editors.
- Sync merge needs nothing new: an image block's edits are part of its content.
- The proposed collaboration record [0025](0025-collaboration.md) planned "format 7" for votes; that
  becomes format 8.
- Cropped-away pixels still take space in the note; a later "apply crop" could write a new file if
  that matters.

## Alternatives considered

- **Destructive crop into a new file**: simpler to draw everywhere and old apps would show the
  cropped picture, but the crop could never be widened again and each re-crop loses quality. Turn,
  opacity and borders would still need new fields.
- **Keep the format and let old apps ignore the fields**: old apps would open the note, show the
  pictures uncropped and unturned, and save the note back without the edits — silent data loss,
  which [0024](0024-stamps.md) already ruled out for stamps by bumping the format.
- **Free-form crop shapes or filters**: out of scope for now; a rectangle covers the request.
