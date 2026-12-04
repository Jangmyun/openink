---
id: "0007"
title: Paper rendering
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0007. Paper is drawn by a Metal shader compiled at run time

## Decision

- The paper (color, pattern, pages, desk color, Cornell template) is a full-screen Metal fragment
  shader, sharp on every frame while zooming and scrolling.
- The shader source is a Swift string (`PaperShader.swift`) compiled while the app runs, so building
  needs no Metal toolchain.
- Without Metal, Core Graphics (`PaperRenderer`) draws it. Thumbnails and exports use the same CPU renderer.

## Consequences

- The memory layout of `PaperUniforms` must match in Swift and Metal; change both together.
- A new pattern goes into both the shader and `PaperRenderer` so the screen and exports agree.
