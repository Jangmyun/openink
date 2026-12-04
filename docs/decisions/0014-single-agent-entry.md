---
id: "0014"
title: AGENTS.md is the only agent instruction file
status: accepted
date: 2026-12-05
deciders: [Jangmyun]
---

# 0014. AGENTS.md is the only instruction file for AI agents

## Context

Each AI tool looks for its own file (`CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md`,
`.cursor/rules`, …). Keeping one per tool spreads the rules across files that drift apart.

## Decision

- `AGENTS.md` at the repository root is the single entry point for people and every AI agent.
- No tool-specific instruction files are added to the repository. Rules that only matter to one tool
  still go in `AGENTS.md` (or a document it links to).
- If a tool doesn't read `AGENTS.md` on its own, contributors point it there in their local setup
  (for example a personal, untracked config or symlink); that setup stays out of the repository.

## Consequences

One place to update; reviews check `AGENTS.md` instead of several files.
