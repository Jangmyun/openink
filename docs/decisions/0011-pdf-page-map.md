---
id: "0011"
title: PDFs stay untouched; pages are edited through a page map
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0011. An imported PDF file is never modified; page edits go through a page map

## Decision

- A PDF note keeps the original PDF file unchanged as an attachment.
- `Note.pdfPages: [Int?]?` says which PDF page (0-based) is behind each page of the note, or `nil`
  for a blank page. When the map is `nil`, page n shows PDF page n.
- Adding, deleting and reordering pages only changes the map. A deleted PDF page is hidden and stays
  in the file.
- The screen, thumbnails, export, find in note, the table of contents and bookmarks all go through
  the map (`PaperPages.pdfPage(_:)`).

## Consequences

The original is never lost and edits can always be undone. New code that handles PDF pages goes
through the map instead of using page numbers directly.
