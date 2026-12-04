---
id: "0020"
title: Import what mainstream note apps import
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0020. Import the file types mainstream note apps import; no reverse-engineered app formats

## Context

People moving from GoodNotes, Notability, Noteshelf and similar apps want to bring their material
along. Those apps' own formats are proprietary: GoodNotes has no working public parser, Notability is
moving to a new format, Samsung Notes has no specification. All of them export PDF.

## Decision

- OpenInk imports what the mainstream note apps themselves import:
  - **PDF** (already supported)
  - **Images** (JPEG, PNG, HEIC, …): selected together they become one note, one page per image
  - **Documents**: Word, PowerPoint, Excel, RTF, plain text and HTML, converted to PDF pages
- Other apps' proprietary note formats (`.goodnotes`, Notability `.note`, `.sdocx`, …) are **not**
  imported. Users bring those notes over as PDF exports.
- Imported content becomes the page background, as in those apps; ink in an imported PDF is not
  turned back into editable strokes.

## Consequences

- One import entry point in the library accepts all supported types.
- Revisit only if a widely used app publishes an open format.
