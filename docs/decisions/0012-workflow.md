---
id: "0012"
title: Units of work and keeping docs current
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0012. Commit each feature once it is verified, and update the todo docs with it

## Decision

- Implement one feature, pass the [verification gates](../../AGENTS.md#verification-gates-by-change),
  then commit it. Don't mix features in one commit. Anything not verified is stated in the commit
  message or PR description.
- When a feature is done, update `docs/todo.md` and `docs/roadmap.md`, and `README.md` if users can see it.
- New policies the maintainer sets become decision records — not just chat messages or issue comments.
- Pushing and opening PRs happen only when the maintainer (or whoever assigned the work) says so.
