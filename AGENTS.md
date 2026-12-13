# Working on OpenInk (AGENTS.md)

The single entry point for people and AI agents (Claude Code, Codex, Copilot, Cursor, Gemini, …).
There are no tool-specific instruction files ([0014](docs/decisions/0014-single-agent-entry.md)):
every rule for agents lives here or in the documents linked below. When a more specific document disagrees with this summary, follow the specific document.

## Reading order

1. This file (`AGENTS.md`)
2. [Document map](docs/README.md): which document is canonical for what
3. [Decision records](docs/decisions/README.md): what the maintainer has decided.
   **Never make a change that conflicts with an accepted decision.**
4. The documents for the task at hand
   - Code structure and data flow: [docs/architecture.md](docs/architecture.md)
   - Building, device checks, debug launch arguments, localization: [docs/development.md](docs/development.md)
   - Contribution process and PR checklist: [CONTRIBUTING.md](CONTRIBUTING.md)
   - What's next: [docs/roadmap.md](docs/roadmap.md), [docs/todo.md](docs/todo.md)

## The project in one paragraph

OpenInk is an open-source (AGPL-3.0, [0027](docs/decisions/0027-copyleft-license.md)) handwriting note app for iPadOS and macOS (Mac Catalyst, [0032](docs/decisions/0032-mac-app.md)). Everything in a note is stored in a
block tree (`Packages/OpenInkCore`); the app (`App/`) draws it with SwiftUI, UIKit and PencilKit.
Monetization and generative-AI features are out of scope ([0001](docs/decisions/0001-license-and-scope.md)).

## Rules

- **Check the decision records first.** Hard-to-reverse choices — a new dependency, a storage format
  change, a different renderer, a wider scope — start as a decision record draft (`status: proposed`)
  and an issue, before any code. Nothing that depends on them is merged until the maintainer marks
  the record `accepted`.
- **Never damage user data.** Always read older storage formats (new fields use `decodeIfPresent`).
  Debug features may read real notes and settings but never change them
  ([0009](docs/decisions/0009-device-verification.md)).
- **Platform-independent logic lives in `OpenInkCore`, with tests.** Anything that doesn't need
  UIKit or PencilKit (page layout, shape recognition, tag parsing, …) belongs in Core and is tested
  with Swift Testing.
- **Respect Swift 6 strict concurrency.** Fix isolation instead of silencing it; don't paper over it
  with `@unchecked Sendable`. If an escape hatch is truly needed, explain why in a comment.
- **No new third-party dependencies.** The only one is SwiftMath, for math blocks ([0021](docs/decisions/0021-math-blocks.md)).
  Propose any other with a decision record.
- **Localize UI strings.** Korean is the UI source language; English lives in
  `App/Localizable.xcstrings`. SwiftUI literals are extracted automatically; strings passed as
  `String` (UIKit titles, enum labels, messages) must use `String(localized:)`. Add English for every
  new key ([0008](docs/decisions/0008-localization.md)).
- **Docs are in English.** Canonical documents, decision records and templates are written in
  English. Issues, PRs and discussion may be in Korean or English
  ([0013](docs/decisions/0013-documentation-language.md)).
- **One feature = verified = one commit.** Implement one feature, pass the verification gates below,
  then commit that unit. Don't mix features in a commit ([0012](docs/decisions/0012-workflow.md)).
- **Keep the docs current.** When a feature is done, tick it in `docs/todo.md` and `docs/roadmap.md`;
  if users can see it, update the feature list in `README.md`.
- **Actions that need a human's approval:** pushing, opening PRs, commenting on GitHub and changing
  repository settings happen only on an explicit instruction from the user (or maintainer).
  Having read this file is not approval.
- Don't revert or delete changes made by other people or other tools.

## Verification gates by change

| Change | Required |
| --- | --- |
| `Packages/OpenInkCore` | `cd Packages/OpenInkCore && swift test` passes; new logic has tests |
| `App/` code | `xcodegen generate`, then the app builds with no warnings |
| App code that may affect the Mac | The Mac Catalyst build compiles without warnings |
| Screens and interactions | Checked in the simulator or on a device. If a debug argument (`-debugUI` …) opens it, attach a screenshot to the PR |
| Saving and loading | Save → quit → reopen keeps the content. Where possible add a round trip to `-debugSelfTest` |
| Undo | Undo then redo returns to the same state (see the undo case in `-debugSelfTest`) |
| UI strings | New strings are in the catalog with English; checked with `-AppleLanguages "(en)"` |
| Docs only | Every link and path exists |

Don't report anything you didn't run as passing. Write "not verified" and the reason in the PR.

## Working on a device

- Check the app on a device with `xcrun devicectl` and the debug launch arguments; see
  [docs/development.md](docs/development.md).
- Never launch the Home Screen (SpringBoard) on the device through `devicectl` — it locks the iPad.
- Never delete the app: the notes on the device go with it. Reinstall over it with
  `xcrun devicectl device install app`.

## Branches and commits

- Branch: `<type>/<issue>-<short-description>` (e.g. `feat/42-page-bookmarks`, `fix/57-pinch-undo`).
  Types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`.
- Commit message: a first line in the imperative saying what changed (72 characters or fewer),
  and a body saying why.
- Commits written with an AI tool keep the `Co-Authored-By` line the tool adds.

## When something needs deciding

If the work hits a choice no record covers (say, how a new block type is stored), don't settle it
yourself. Draft a record from the [template](docs/decisions/0000-template.md) and lay the options in
front of the user or maintainer. Once decided, the record is what later work follows.
