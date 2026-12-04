---
id: "0009"
title: Device verification and protecting user data
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0009. Screens are reproduced with debug launch arguments; user data is never changed

## Decision

- Debug builds open screens directly from launch arguments (`-sampleLibrary`, `-debugOpen`,
  `-debugUI`, `-debugSelfTest`, …; full list in [docs/development.md](../development.md)), so a
  person or an AI agent can reproduce and capture the same screen without touching the device.
- `-sampleLibrary` uses sample notes in a temporary folder and never opens real notes.
- Debug behavior **never saves** the user's notes or settings; it only changes temporary on-screen
  state (for example `-debugToolbar` moves the tool bar for that launch only).
- Behavior that is hard to check by hand, like saving and undo, gets round-trip checks in
  `-debugSelfTest` that use a temporary store.
- All debug code is inside `#if DEBUG`.

## Consequences

A new screen should come with a `-debugUI` value that opens it, so reviewers can see it right away.
