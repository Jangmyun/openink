---
id: "0019"
title: Compact encoding for ink points
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0019. Store each stroke's points as packed Float32 data instead of JSON objects

## Status

accepted (2026-12-05) — option C as recommended. Changes the storage format ([0003](0003-local-first-storage.md)).

## Context

Every `InkPoint` is a JSON object with nested `location` and `size` objects, about 170 bytes per
point. Opening a 20 000-stroke note takes 3.1 s on an iPad Air M2, 87 % of it decoding `note.json`
([0017](0017-canvas-renderer.md) measurements). Files are large too.

Benchmark on a Mac (Apple silicon, release build), 20 000 strokes × 24 points:

| Encoding of points | `note.json` size | Decode |
| --- | --- | --- |
| Today: one JSON object per point | 80 MB | 2 141 ms |
| A flat JSON number array per stroke | 31 MB | 1 003 ms |
| Packed little-endian Float32 per stroke (base64 in the JSON) | 24 MB | 156 ms |

## Options

**A. Keep it.** Simple and readable; opening big notes stays slow (decoding already runs off the
main thread, so the app doesn't freeze — it shows a spinner).

**B. Flat number arrays** (`"p": [x, y, t, w, h, …]`). 2× faster, 2.5× smaller, still readable JSON.

**C. Packed Float32 per stroke**, 9 values per point (x, y, time, width, height, opacity, force,
azimuth, altitude), base64 in the stroke's JSON. 14× faster, 3.3× smaller. The note stays one JSON
file with readable block structure; only the point arrays are opaque. Float32 is far more precise
than ink needs (sub-micrometer at canvas coordinates).

**D. C plus compression** (Apple's `Compression` framework, LZFSE) of `note.json`. Smaller still,
but the file is no longer readable and every save pays the compression cost.

## Recommendation

**C.** It removes the open-time problem without a new dependency or a second file type.

- `InkStroke` keeps its Swift API; only its `Codable` implementation changes.
- Reading accepts both formats forever (old object arrays and new packed data), so older notes
  open unchanged and are rewritten in the new format on their next save.
- `formatVersion` goes up so older app versions can tell they can't read a newer note.
- Core tests: round trip, reading the old format, and a decode-time regression check.

## Consequences if accepted

Old app versions can't open notes saved by the new version (they'd see an unknown format version);
since there are no public releases yet, now is the cheapest time to change.

## Result (2026-12-05)

Implemented in format version 2 (`packedPoints` per stroke). Measured on the iPad Air M2 with
`-debugStress 20000`: decoding 2.66 s → 0.34 s, opening 3.1 s → 0.76 s; Core release benchmark
171 ms and 26 MB for 20 000 × 24 points. Default point values (altitude π/2) were made exact in
Float32 so a second save changes nothing. A note whose `meta.json` has a newer format version is
refused with a message asking to update the app.
