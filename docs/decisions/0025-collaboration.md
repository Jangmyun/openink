---
id: "0025"
title: Collaboration without a server of our own
status: proposed
date: 2026-12-12
deciders: [Jangmyun]
supersedes: []
---

# 0025. Collaborate through CloudKit sharing and SharePlay, with no server run by the project

## Status

proposed

## Context

Stage 3 of the roadmap: real-time co-editing, board collaboration (voting, shared cursors) and link
sharing. There is no server and there won't be one ([0001](0001-license-and-scope.md)): the
maintainer must not run, pay for or look after any server resource.

Sync between one person's devices goes through iCloud Drive files with block-level merging
([0016](0016-sync.md)). iCloud Drive files in the app's container can't be shared with other people.

What exists without a server of our own:

| Option | What it gives | What it needs from us | Limits |
| --- | --- | --- | --- |
| **CloudKit sharing** (`CKShare`) | A note shared by invitation or link; others open and edit it; changes arrive in seconds (push) | Nothing to run: Apple hosts it, data counts against the owner's iCloud storage | Apple devices with iCloud |
| **SharePlay** (`GroupActivities`) | A live session in a FaceTime call (or Messages): messages between participants within a second | Nothing to run: Apple relays the messages | Only while the call/session lasts; messages are small, large files go another way |
| Multipeer Connectivity | Live session with people in the same room | Nothing | Nearby only |
| WebRTC | Peer-to-peer data channels | A signaling server, and a TURN relay for networks that block direct connections (paid bandwidth); a large third-party library ([0005](0005-platform-and-tooling.md)) | Not serverless in practice |
| Own server (WebSocket, CRDT sync) | Anything | Running and paying for it | Ruled out by 0001 |

## Proposal

Two layers, both on Apple's infrastructure. Neither changes the note format.

### 1. Shared notes: CloudKit sharing

- **Share** from a note's menu with the system sharing sheet (`UICloudSharingController`): invite
  people or copy a link, each with "can edit" or "view only". This is the roadmap's link sharing, for
  people with iCloud.
- **Where a shared note lives**: when shared, the note moves from iCloud Drive into a CloudKit record
  zone in the owner's private database, the zone the share covers. Participants see it in their
  shared database. One copy, one source of truth; unsharing moves it back to iCloud Drive.
- **Records**: one record per note holding `note.json` and `meta.json` as assets, plus one record per
  attachment (photos, PDF). The note's JSON format is unchanged.
- **Conflicts**: a save that loses the race (`serverRecordChanged`) merges the server's version with
  `NoteMerge` (block by block, ink stroke by stroke, as in 0016) and saves again.
- **Changes from others**: a database subscription sends a silent push; the app fetches changed
  zones and updates the library and open notes, as `CloudSync` does for iCloud Drive.
- **Library**: a "Shared" section with notes shared by you and with you, each showing who shares it.
- Offline edits are kept locally and merged on the next save.

### 2. Live sessions: SharePlay

- **Start** from a shared note during a FaceTime call ("Edit together"). Only shared notes, so every
  participant already has the note and its attachments through CloudKit and has permission to edit.
  A participant who hasn't accepted the share yet is asked to first.
- **Messages** (`GroupSessionMessenger`), applied at once on the other iPads:
  - a stroke finished (points packed as in [0019](0019-compact-ink-encoding.md)), strokes erased;
  - a block added, changed, moved or deleted (block JSON);
  - each participant's pencil position (hover or writing) and name, sent often and unreliably,
    shown as a labeled dot: the shared cursors. Not saved.
- **Saving** still goes through CloudKit (layer 1). Live messages only make others see changes
  sooner; if one is lost, the next CloudKit sync brings the note in line.
- Photos and PDFs added during a session arrive through CloudKit, not as messages.

### 3. Voting (board collaboration)

- Sticky notes get votes: each participant can add one vote per note, shown as a count with dots.
  Stored as an optional list of voter ids on `StickyContent`. **Format 8** for notes with votes
  (older apps would refuse them instead of losing the votes silently; format 7 went to picture
  editing, [0028](0028-image-editing.md)).
- Built last, after layers 1 and 2 work.

### Order

1. Shared notes over CloudKit (share, accept, library section, merge, push), with view-only checked.
2. Live sessions over SharePlay: strokes and blocks, then shared cursors.
3. Voting on sticky notes.

Each step is one or more verified commits; two Apple IDs on two devices are needed to test them.

## Questions for the maintainer

1. **Shared notes' storage**: one record per note with the JSON as an asset (proposed: simple,
   reuses `NoteMerge`) or one record per block (finer changes, much more code)?
2. **Where shared notes live**: move into CloudKit while shared (proposed) or stay in iCloud Drive
   with a CloudKit copy (two copies to keep in step)?
3. **Live sessions only for shared notes** (proposed), or also an ad hoc session that sends a whole
   unshared note over SharePlay (no setup, but large notes and attachments are a problem)?
4. **Voting in this record** (format 8, as above) or a record of its own later?

## Consequences if accepted

- New capabilities on the App ID: CloudKit (on the existing container `iCloud.io.github.jangmyun.openink`),
  push notifications (remote, background), Group Activities. The CloudKit schema is deployed to
  production from the CloudKit console once.
- Collaboration works only between Apple devices signed in to iCloud. Android and the web are out.
- The privacy policy and App Store privacy answers must say that shared notes are stored in the
  owner's iCloud and visible to the people they're shared with.
- No new third-party dependency; no CRDT. The y-octo option of 0016 stays parked unless live
  sessions show merge problems that block-level merging can't handle.
- The Mac app (later) uses the same CloudKit and SharePlay code.

## Alternatives considered

- **WebRTC**: needs a signaling server and a TURN relay to be reliable, and a large dependency.
  Signaling could ride on CloudKit, but without TURN some connections simply fail.
- **Sharing iCloud Drive folders**: users can share folders in Files, but not the app's own
  container, and there is no push or permission model the app controls.
- **A CRDT over SharePlay**: concurrent edits are mostly whole strokes and whole blocks, which
  already merge cleanly; a CRDT adds a dependency for a problem not yet seen.
