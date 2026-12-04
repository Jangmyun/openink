---
id: "0006"
title: OpenInkCore is platform-independent
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0006. Platform-independent logic lives in OpenInkCore, with tests

## Decision

- `Packages/OpenInkCore` uses Foundation only (no UIKit, PencilKit or SwiftUI) and runs
  `swift test` on macOS.
- Logic that can be checked without a screen — the data model, storage, page layout
  (`PageLayout`), shape recognition, tag parsing — goes in Core.
- Tests use Swift Testing (`@Test`, `#expect`).

## Consequences

- Refactors that move calculations from the app into Core are welcome, with tests.
- A future Mac app or a different renderer reuses Core unchanged.
