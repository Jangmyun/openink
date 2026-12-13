---
id: "0031"
title: Audio recording synced with ink, and on-device dictation (format 8)
status: proposed
date: 2026-12-13
deciders: [Jangmyun]
supersedes: []
---

# 0031. Recordings are note attachments listed on the note; ink timing comes from stroke dates; a note with recordings is format 8

## Status

proposed

## Context

Roadmap stage 2 lists "audio recording synced with ink, dictation". Notability and GoodNotes let you
record a lecture while writing, then play it back: the ink written at each moment shows in step
with the sound, and tapping a word jumps the playback to when it was written. Dictation turns the
recording into text that can be read and searched.

This adds a new kind of data to a note (audio files and their transcripts), so it needs a storage
decision before code is merged ([0003](0003-local-first-storage.md), [0016](0016-sync.md)).

What already exists:

- **Ink timing is already stored.** Every saved stroke keeps `createdAt` (PencilKit's
  `path.creationDate`) and each point keeps `timeOffset` (seconds since the stroke began);
  [0019](0019-compact-ink-encoding.md) packs the points but writes `createdAt` as a full-precision
  JSON date. `InkBridge` passes both through in both directions, so a stroke's time survives save
  and reload (checked by a Core test and by `-debugUI audioSync` on a device). No new per-stroke
  data is needed.
- Attachments (PDF, pictures) already live as files in the note's folder and are copied on
  duplicate, moved with the note to the trash and synced with the folder through iCloud Drive.

## Decision

**Storage**

- Each recording is a file in the note's folder: `rec-<uuid>.m4a`, AAC in an MPEG-4 container,
  mono, 32 kHz, about 64 kbit/s (≈ 29 MB per hour; speech stays clear).
- The note lists its recordings in a new **note-level** field, not as a block:

  ```json
  "recordings": [
    { "id": "…", "file": "rec-….m4a", "start": 787300000.12, "duration": 1834.6,
      "transcriptFile": "rec-….transcript.json" }
  ]
  ```

  `start` is the wall-clock date recording began (the same JSON date encoding as stroke
  `createdAt`), `duration` is in seconds of audio. Pausing writes one recording per stretch of
  sound (stop ends it; pause → resume keeps one file but the gap is removed from the audio, so
  each *resume* starts a new list entry with its own `start` — see below). The field is written only
  when the list is not empty and read with `decodeIfPresent`, so notes without recordings are
  written exactly as before.
- **Why note-level and not a block:** a block is something placed on a page or the canvas
  ([0002](0002-block-tree.md)); a recording has no position, belongs to the whole note (it can span
  pages and frames), and is never drawn. A block would also need a placement, would be split,
  moved and deleted by page and lasso operations, and would make older versions' unknown-block
  handling keep it around without its file. A list next to `bookmarks` and `pdfPages` is simpler
  and merges by id.
- **While recording**, a part is not yet in the note: the microphone writes 16-bit PCM (32 kHz,
  mono, about 230 MB per hour) into `Application Support/PendingRecordings/<id>/audio.caf`, next
  to a `pending.json` naming the note and the start date. When the part ends it is encoded to AAC
  and moved into the note's folder, and the pending folder is removed. An AAC `.m4a` that was never
  closed can't be read, but PCM in CAF stays readable up to the last byte written, so if the app is
  terminated mid-recording (or the note closes while a part is being encoded), the part is
  recovered — encoded and added — the next time that note opens. Pending files stay on the device
  and are never synced.
- **Parts no editor picks up:** after the library loads, a sweep looks at pending parts whose note
  isn't open. If the note was deleted or trashed, the part becomes a new note, "복구된 녹음 <date>".
  If the note exists but hasn't been opened for a day, the part is attached to it through
  `NoteStore` without an editor and kept (marked attached) for another hour, in case an editor that
  had loaded the note saves over it; a later sweep removes it once the note on disk still lists it,
  and an editor opening the note re-adds it if not. A pending part is never removed before a saved
  note lists its audio — also in the editor: after adding a part it waits for the save and reads the
  note back, and a failed save leaves the note unsaved so the next save (at the latest on close)
  tries again.
- A part's length is read from its file (the recorder may report 0 after an interruption); only a
  part with no audio at all is dropped.
- Merging keeps both sides' searchable transcript text (one line per recording); an editor rebuilds
  it from the transcripts when the note opens. Duplicating a note leaves out a recording whose
  audio file is missing (e.g. a deleted recording a merge brought back) instead of failing.
- **Storage:** recording needs 500 MB free to start, and stops cleanly with a message (keeping what
  was recorded) when free space falls below that while recording, checked once a second.
- **Interruptions:** a phone call, Siri, another app taking the audio session, or the microphone
  going away (headphones unplugged: route change `oldDeviceUnavailable`) ends the current part
  cleanly, keeps it, and leaves the recorder paused with "Interrupted" and a resume button. The
  same events pause playback.
- **Pause:** pausing an `AVAudioRecorder` leaves no gap in the file, so playback time would no
  longer match wall-clock time after a pause. Resume therefore ends the current file and starts a
  new recording entry. The recordings list shows them as consecutive parts of one session.
- **Transcript:** a JSON sidecar per recording, `rec-<uuid>.transcript.json`:
  `{ "locale": "ko-KR", "segments": [ { "start": 1.2, "end": 3.4, "text": "…" } ] }` with times in
  seconds into the recording. The plain text of all transcripts is also stored on the note as
  `transcriptText` (and in `meta.json`), like `pdfText`, so library search finds it without opening
  sidecars. The sidecar holds what the editor needs for tap-to-seek; it can be regenerated from the
  audio, so losing it loses nothing permanent.
- **Format 8:** a note with at least one recording is format version 8;
  `NoteMetadata.currentFormatVersion` becomes 8. Apps that read up to format 7 say the note needs a
  newer version instead of opening it and saving it back without the recordings list (which would
  leave orphaned audio files and lose the link). Other notes keep the version they had (2–7).
  The proposed collaboration record [0025](0025-collaboration.md) planned format 8 for votes; that
  becomes **format 9**.

**Ink ↔ time**

- A stroke belongs to a recording when its `createdAt` falls within
  `[start, start + duration]`. At playback time `t`, a stroke of that recording is *written*
  (drawn before `start + t − 3 s`), *recent* (in the last 3 s) or *upcoming* (after `start + t`).
  Strokes outside every recording, and strokes without a date (from very old notes or made by
  OpenInk itself), are always shown normally.
- **Display:** while a recording is playing or paused in the player, upcoming strokes are faded by
  an overlay that paints the paper color over them, and recent strokes are tinted with the accent
  color. The overlay is a separate view above the ink; the canvas's drawing, the document and the
  saved note are never changed. It follows the playhead four times a second and renders off the
  main thread into a layer that scrolling only moves (on a 3000-stroke note, a render takes
  ~170–280 ms in the background and scrolling during playback stays at 60 fps).
- **Seek from ink:** a "jump from ink" toggle in the player makes a tap on the canvas pick the
  stroke under the finger and seek its recording to one second before that stroke began. A tap on a
  transcript segment seeks to the segment's start.
- Moving or restyling ink keeps its date (PencilKit keeps `creationDate` through lasso moves and
  the eraser's splits). Pasted ink keeps the date it was copied with, so pasted ink from another
  time is "outside" the recording, which is the right answer.

**Recording and dictation**

- The record button sits in the editor's navigation bar; while recording it shows elapsed time and
  pause / stop. Recording keeps running when the screen locks or the app goes to the background:
  the audio session is `.playAndRecord` (`.default` mode, `.defaultToSpeaker`,
  `.allowBluetoothHFP`) and the app declares `UIBackgroundModes: audio`. iPadOS shows the orange
  microphone indicator the whole time.
- Dictation runs on the device after a recording stops, with the Speech framework
  (`SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`), in the app's language
  (Korean or English) unless the system language differs. If on-device recognition isn't available
  for that language, no transcript is made and nothing is sent to Apple's servers; the player says
  "Dictation isn't available on this device". iOS 26's `SpeechAnalyzer`/`SpeechTranscriber` is
  the likely successor (longer audio, better punctuation) but downloads its model on first use;
  see the questions below.

**Sync, deleting, sharing, duplicating**

- Recordings sync with the note's folder through iCloud Drive like pictures. An hour of audio is
  about 29 MB, so a lecture-heavy library grows quickly; iCloud may evict the file on other devices
  and download it on first play (the player shows a progress spinner while the file is coordinated).
- Merge ([0016](0016-sync.md)): recordings are merged by `id`. A recording present on either side
  is kept, unless it was in the base version and one side deleted it.
- **Deleting a recording** (with confirmation, not undoable) removes the list entry and, when the
  note is closed, its audio and transcript files. Deleting the note moves everything to Recently
  Deleted with the note.
- **Sharing:** the player's share button shares the `.m4a` (and nothing else). PDF/PNG export of
  the note does not include audio.
- **Duplicating** a note copies its audio and transcript files under the same names; the copy's
  recordings keep their ids and start dates, so the copied ink stays in sync with them.

## Consequences

- **Privacy and App Store** need updating before a release with this feature:
  - `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in the app's Info
    (added in `project.yml`, English in `App/InfoPlist.xcstrings`).
  - `PRIVACY.md`: the app records audio only when you press record; recordings and transcripts stay
    in the note's folder (and the user's iCloud Drive if enabled); recognition happens on the
    device; nothing is sent to the developer.
  - App Store privacy answers ([app-store.md](../app-store.md)): "Audio Data" is collected? — No:
    it never leaves the device except through the user's own iCloud, which Apple doesn't count as
    collection by the developer. The answer stays "Data Not Collected", but the review notes should
    mention the microphone use and the background audio mode (App Review checks that background
    audio is used for recording only).
  - `UIBackgroundModes: audio` must be justified in review notes (recording a lecture with the
    screen locked).
- Older versions (0.3.x and earlier) can't open notes with recordings; they show the existing
  "saved by a newer version" message.
- Library notes listing and search get `transcriptText` from `meta.json`; notes are searchable by
  what was said.
- Storage size grows by ~29 MB per recorded hour; the note's size in Settings/Storage (when added)
  should count audio.
- PDF/PNG export, thumbnails and handwriting recognition are unaffected.
- Not done here: recording while a note is not open (e.g. from the library), editing/trimming
  audio, renaming recordings, a waveform, transcripts in exported PDFs.

## Alternatives considered

- **A recording block** (`.audio` block kind): fits "everything is a block", but a recording has no
  place on a page, and page/lasso/merge rules for placed blocks don't fit it. Old versions would
  keep it as an unknown block and might drop or misplace it.
- **One audio file per note, appended to** across sessions: fewer files, but appending AAC means
  re-encoding or a muxer, and time mapping across appended sessions needs a gap table anyway.
- **Store per-stroke recording offsets** (`audioTime` on each stroke): redundant, since
  `createdAt` already gives the moment; and it breaks when a recording is deleted.
- **Keep format 7** and let older apps ignore `recordings`: they would save the note back without
  the list, silently unlinking the audio — the same data-loss risk [0024](0024-stamps.md) and
  [0028](0028-image-editing.md) avoided with a format bump.
- **Transcript inside `note.json`**: makes every note save rewrite potentially large segment
  lists; a sidecar is written once per recording.
- **Cloud dictation** (server-based `SFSpeechRecognizer`): better accuracy for some languages but
  sends audio to Apple's servers; out of scope (local-first, [0003](0003-local-first-storage.md)).

## Questions for the maintainer

1. **Note-level list vs a block** — is a note-level `recordings` list acceptable (recommended), or
   should a recording appear on the page as a small speaker block (like Notability's inline audio
   markers)?
2. **Pause semantics** — a resume starts a new recording entry (recommended: keeps time mapping
   exact), or one entry with a stored gap list?
3. **Dictation engine** — `SFSpeechRecognizer` on-device only (implemented; works offline if the
   language model is on the device), or move to iOS 26's `SpeechTranscriber`, which downloads its
   model from Apple on first use (no audio leaves the device, but it's a network download)?
4. **Display during playback** — fade the ink written after the playhead (implemented) and tint the
   last 3 s, or hide upcoming ink completely (Notability's style)?
5. **Quality** — 64 kbit/s mono AAC (≈ 29 MB/h), or 32 kbit/s (≈ 14 MB/h, still fine for speech)
   to keep iCloud usage down?
6. **Background recording** — keep recording with the screen locked via `UIBackgroundModes: audio`
   (implemented), or stop when the app leaves the foreground to keep App Review simpler?
7. **Format number** — take format 8 here and move collaboration votes ([0025](0025-collaboration.md))
   to 9?
