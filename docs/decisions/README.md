---
kind: canonical
status: active
last_verified: 2026-12-04
---

# Decision records

Design and process decisions the maintainer has settled. Contributors and AI agents check this list
before starting work and never make a change that conflicts with an `accepted` decision.

## Rules

- File names are `NNNN-short-english-summary.md`. Numbers are never reused or changed.
- Status: `proposed` (under discussion) → `accepted` (settled by the maintainer) or `rejected`.
  When a decision changes, write a new record, mark the old one `superseded` and list it in the new
  record's `supersedes`. Old content is never deleted.
- Anyone may open a PR with a `proposed` record. Only the maintainer marks a record `accepted`.
- Start new records from the [template](0000-template.md).
- When an issue or PR reaches a decision, move it here instead of leaving it in the conversation.

## Records

| No. | Decision | Status |
| --- | --- | --- |
| [0001](0001-license-and-scope.md) | MIT license (superseded by 0027); monetization and generative-AI features out of scope (payments amended by 0034) | accepted, license superseded, payments amended |
| [0002](0002-block-tree.md) | Everything in a note is one block tree (content separate from placement) | accepted |
| [0003](0003-local-first-storage.md) | One folder per note, stored locally; older formats always readable | accepted |
| [0004](0004-pencilkit.md) | PencilKit for ink input and rendering for now; ink saved in Core's format | accepted |
| [0005](0005-platform-and-tooling.md) | iPadOS 26+, Swift 6, XcodeGen, no third-party dependencies | accepted |
| [0006](0006-core-package.md) | Platform-independent logic lives in OpenInkCore, with tests | accepted |
| [0007](0007-paper-rendering.md) | Paper drawn by a run-time-compiled Metal shader, CPU fallback | accepted |
| [0008](0008-localization.md) | Korean UI source strings, English via String Catalog | accepted |
| [0009](0009-device-verification.md) | Screens reproduced with debug launch arguments; user data never changed | accepted |
| [0010](0010-shared-undo.md) | Ink, photos and text boxes share one undo history | accepted |
| [0011](0011-pdf-page-map.md) | Imported PDFs stay untouched; pages edited through a page map | accepted |
| [0012](0012-workflow.md) | One verified feature per commit; todo docs updated with it | accepted |
| [0013](0013-documentation-language.md) | Canonical documentation is in English | accepted |
| [0014](0014-single-agent-entry.md) | AGENTS.md is the only instruction file for AI agents | accepted |
| [0015](0015-ink-block-splitting.md) | Group strokes into ink blocks by area tiles | accepted |
| [0016](0016-sync.md) | Sync through iCloud Drive files first, block-level merge; CRDT only if needed (after a Rust dependency review) | accepted |
| [0017](0017-canvas-renderer.md) | Keep PencilKit; revisit only when a problem shows up | accepted |
| [0018](0018-frames.md) | Frames on infinite notes (no nesting); pages ⇄ frames conversion deferred until users ask | accepted |
| [0019](0019-compact-ink-encoding.md) | Store ink points as packed Float32 (14× faster to open) | accepted |
| [0020](0020-import-scope.md) | Import PDF, images and documents like mainstream apps; no proprietary app formats | accepted |
| [0021](0021-math-blocks.md) | Math blocks: LaTeX typeset natively with SwiftMath (first third-party dependency) | accepted |
| [0022](0022-structured-blocks.md) | Function graphs, charts, diagrams, sticky notes as blocks (format 5); database views as table options | accepted |
| [0023](0023-cover-tape.md) | Cover tape: opaque strokes that hide what's under them until tapped (format 5) | accepted |
| [0024](0024-stamps.md) | Stamps as a new block kind (format 6); board sections are frames; voting moves to collaboration | accepted |
| [0027](0027-copyleft-license.md) | AGPL-3.0-or-later with an App Store additional permission; DCO sign-off | accepted |
| [0026](0026-margin-ruled-paper.md) | Ruled pages with a margin line: ruled paper plus an optional flag, readable by older versions | accepted |
| [0028](0028-image-editing.md) | Picture editing: non-destructive crop, opacity, turn, border, corners stored on the image block (format 7) | accepted |
| [0029](0029-folder-colors-and-icons.md) | Folder colors (12 presets + custom) and icons (SF Symbols or emoji) in `folders.json`; no note icons | accepted |
| [0030](0030-finder-library-and-manual-order.md) | Finder-like library (folders and notes together, Recents), one sort for both, manual order as an optional `rank` | accepted |
| [0031](0031-audio-recording.md) | Audio recordings (AAC 32 kbit/s) listed on the note, synced to ink by stroke dates, playing ink highlighted; on-device dictation (format 8) | accepted |
| [0033](0033-text-documents.md) | Text documents: a `document` note of typed blocks, sketch strips and tables in one TextKit 2 view; Writing Tools on (format 9) | accepted |
| [0034](0034-tips.md) | Optional tips: three consumable in-app purchases (StoreKit 2) in Settings; nothing unlocked, no server, Data Not Collected | accepted |
| [0025](0025-collaboration.md) | Collaboration through CloudKit sharing and SharePlay, no server of our own | proposed |

## Open questions (need a decision)

- [0025](0025-collaboration.md): collaboration without a server (four questions).

New questions get a `proposed` record with options and a recommendation; the
maintainer accepts, changes or rejects it.
