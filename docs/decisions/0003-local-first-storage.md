---
id: "0003"
title: Local-first storage format
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0003. Each note is stored as one folder on the device (local-first)

## Decision

- Location: `Notes/` in the app's Documents. One note is one `<UUID>.oink` folder:
  - `meta.json`: the light data the library and search need (including `formatVersion`)
  - `note.json`: the whole block tree
  - `thumbnail.png`: the library thumbnail
  - Attachments (PDFs, photos) are files in the same folder; blocks refer to them by file name.
- Folders are kept in `Notes/folders.json`; deleted notes go to `Notes/Trash/` for 30 days
  (with a `deleted-at` file).
- There is no server. Sync will go through iCloud; CRDT-based conflict handling (y-octo) is under
  consideration and not decided.

## Consequences

- **Backward compatibility:** every new field is read with `decodeIfPresent`, so older notes still
  open. A format-breaking change bumps `formatVersion` and ships a migration with tests.
- Saving never blocks the main thread (writes run in order on a background task).
