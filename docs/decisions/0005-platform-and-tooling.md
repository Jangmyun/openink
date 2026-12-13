---
id: "0005"
title: Platform and build tooling
status: accepted, superseded in part by 0032
date: 2026-12-03
deciders: [Jangmyun]
---

# 0005. iPadOS 26+, Swift 6, XcodeGen, no third-party dependencies

## Decision

- Target: iPadOS 26 or later, iPad only. Swift 6 language mode (strict concurrency).
  - Superseded in part by [0032](0032-mac-app.md) (2026-12-14): the same target also builds for
    the Mac through Mac Catalyst (macOS 26 or later, same bundle id). The iPad stays the primary
    platform.
- SwiftUI for the UI; UIKit where finer control is needed (canvas, gestures).
- The Xcode project is generated from `project.yml` with XcodeGen. `*.xcodeproj` is not committed.
- No third-party packages. Propose one with a new decision record if it is truly needed.
  - Exception: SwiftMath for math blocks, by [0021](0021-math-blocks.md) (2026-12-06).
- Personal settings such as the signing team ID stay out of the repository and are passed as build
  arguments (`DEVELOPMENT_TEAM=...`).
