---
kind: canonical
status: active
last_verified: 2026-12-04
---

# Document map

Where each topic is documented and which document is authoritative. People and AI agents read
[AGENTS.md](../AGENTS.md) → this map → the documents for their task. When documents disagree,
follow the **canonical** document for that topic in the table below.

## Documents

| Document | Canonical for | kind | status | last_verified |
| --- | --- | --- | --- | --- |
| [AGENTS.md](../AGENTS.md) | Working rules, verification gates, branch and commit rules | canonical | active | 2026-12-04 |
| [CONTRIBUTING.md](../CONTRIBUTING.md) | Issue and PR process, PR checklist | canonical | active | 2026-12-04 |
| [decisions/](decisions/README.md) | Maintainer decisions | canonical | active | 2026-12-04 |
| [architecture.md](architecture.md) | Code structure and data flow | canonical | active | 2026-12-04 |
| [development.md](development.md) | Building, testing, debug launch arguments, localization | canonical | active | 2026-12-04 |
| [roadmap.md](roadmap.md) | Feature stages and progress (✅/🚧/⬜) | canonical | active | 2026-12-04 |
| [todo.md](todo.md) | Done and next tasks, checks to do on a device | snapshot | active | 2026-12-04 |
| [README.md](../README.md) | User-facing introduction and feature list | guide | active | 2026-12-04 |
| [CLAUDE.md](../CLAUDE.md), [GEMINI.md](../GEMINI.md), [copilot-instructions](../.github/copilot-instructions.md) | Tool-specific entry points (point to AGENTS.md) | guide | active | 2026-12-04 |

All canonical documentation is in English ([0013](decisions/0013-documentation-language.md)).

## Metadata

Canonical documents under `docs/` start with front matter:

- `kind`: `canonical` (authoritative for its topic) · `guide` (explains, follows a canonical doc) ·
  `snapshot` (a record of a point in time) · `decision` (a decision record)
- `status`: `active` · `historical` (true when written, not a statement about today) · `superseded`
- `last_verified`: the date the content was last checked against the actual code and behavior

Add new documents to the table above. Don't write the same thing in two places — write it in the
canonical document and link to it.

## Where things go

| What you're writing | Where |
| --- | --- |
| A policy the maintainer set, a design choice and its reasons | `docs/decisions/NNNN-*.md` |
| A change in code structure | `docs/architecture.md` |
| Build or verification steps, a new debug argument | `docs/development.md` |
| A finished feature, the next task | `docs/todo.md`, `docs/roadmap.md` |
| The contribution process | `CONTRIBUTING.md` |
| Rules shared by people and AI agents | `AGENTS.md` |
