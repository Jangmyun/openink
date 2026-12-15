---
id: "0001"
title: MIT license, free, no monetization or AI features
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0001. Publish under MIT; monetization and AI features are out of scope

## Context

OpenInk is a note app the maintainer builds for their own use, run as an open project anyone can
change and use.

## Decision

- MIT license. Public on GitHub, free on the App Store.
- No paid tier, ads, payments, accounts or servers.
- Generative-AI features (summaries, automatic block conversion, chatbots, Siri integration, …)
  are out of scope. On-device Apple Vision handwriting recognition used for search (OCR) does not
  count as an AI feature and is allowed.

## Superseded in part

The license line is superseded by [0027](0027-copyleft-license.md) (2026-12-13): AGPL-3.0-or-later
with an App Store additional permission. The scope (free, no monetization, no generative AI) stands.

## Amended

The "payments" clause is amended by [0034](0034-tips.md) (2026-12-14): optional tips through in-app
purchase, which unlock nothing. Everything else above stands: no paid tier, ads, accounts or
servers, and every feature free.

## Consequences

- Feature requests and PRs that assume monetization or generative AI are declined.
- Changing the scope takes a new record that supersedes this one.
