---
id: "0013"
title: Documentation is in English
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0013. Canonical documentation is written in English

## Context

OpenInk is meant to attract contributors beyond Korean speakers, and AI agents work well in English.
The maintainer reads Korean, and early users are Korean speakers.

## Decision

- Canonical documents (`AGENTS.md`, `CONTRIBUTING.md`, everything under `docs/`), decision records,
  issue and PR templates and code comments are written in English.
- Issues, PRs, reviews and discussion may be in Korean or English. Decisions reached in Korean are
  recorded in English.
- Translations of documents are optional and never canonical; if one disagrees with the English
  version, the English version wins.
- This is about documentation only. The UI's source language stays Korean ([0008](0008-localization.md)).

## Alternatives considered

- Korean canonical docs with English summaries: easier for the maintainer, but every contributor
  outside Korea would need a translation tool to follow the rules.
