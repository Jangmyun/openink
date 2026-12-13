# Contributing to OpenInk

Thanks for your interest in OpenInk. Bug reports, ideas, documentation fixes and code are all welcome.
Working with an AI tool (Claude Code, Codex, Copilot, …) is fine — point it at [AGENTS.md](AGENTS.md).

> **한국어:** 이슈와 PR은 한국어로 써도 됩니다. 문서는 영어가 정본입니다
> ([0013](docs/decisions/0013-documentation-language.md)).
> Issues and pull requests may be written in Korean or English.

## Before you start

1. Skim the [decision records](docs/decisions/README.md). Some things are already settled — the
   project's scope ([0001](docs/decisions/0001-license-and-scope.md)), the data model
   ([0002](docs/decisions/0002-block-tree.md)), the dependency policy
   ([0005](docs/decisions/0005-platform-and-tooling.md)). PRs that conflict with them are hard to accept.
2. Search the [issues](https://github.com/Jangmyun/openink/issues) for the same topic.
3. Small fixes (typos, obvious bugs) can go straight to a PR. For new features or structural changes,
   **open an issue first**, so the work isn't closed later for going in a different direction.

## Questions and ideas

- Questions about using or building OpenInk: [Discussions › Q&A](https://github.com/Jangmyun/openink/discussions/categories/q-a)
- Ideas that aren't a concrete request yet: [Discussions › Ideas](https://github.com/Jangmyun/openink/discussions/categories/ideas).
  Once it takes shape, it becomes a feature request issue.

## Issues

- **Bug report**: steps to reproduce, what you expected, what happened, and your device, iPadOS
  and app version. A screen recording or screenshot helps most.
- **Feature request**: start with what you're trying to do and what's in the way. You don't need to
  know how to build it.
- **Design proposal**: for hard-to-reverse choices (storage format, a new dependency, the renderer, …)
  open an issue together with a `proposed` draft from the [decision record template](docs/decisions/0000-template.md).

Labels: `bug`, `enhancement`, `documentation`, `decision`, `good first issue`, `help wanted`, `needs-triage`.

## Setting up

Follow [docs/development.md](docs/development.md). In short:

```sh
brew install xcodegen
xcodegen generate
cd Packages/OpenInkCore && swift test
```

The code is mapped out in [docs/architecture.md](docs/architecture.md).

## Workflow

1. Fork the repository and branch from `main`: `<type>/<issue>-<short-description>`
   (e.g. `feat/42-page-bookmarks`, `fix/57-pinch-undo`).
2. Implement one feature, verify it with the checklist below, and commit that unit.
3. Update `docs/todo.md` and `docs/roadmap.md`, and `README.md` if users can see the change.
4. Open a PR and fill in the template. Link the issue (`Closes #123` or `Refs #123`).

## PR checklist

Do only what applies to your change. If you couldn't check something, say "not verified" and why.
Anything marked as passing must actually have been run.

- **Core (`Packages/OpenInkCore`)**: `swift test` passes; new logic has tests
- **App code**: builds with no warnings
- **Screens and interactions**: checked in the simulator or on a device, with before/after
  screenshots. If a `-debugUI` argument opens the screen, include it
- **Storage format**: older notes still open (new fields use `decodeIfPresent`); save → quit → reopen works
- **Editing actions**: undo and redo round-trip
- **UI strings**: English added to `Localizable.xcstrings`; checked with `-AppleLanguages "(en)"`
- **Decision records**: no conflict with existing records; include a `proposed` record if the change needs a new decision

## Review and merge

- The maintainer reviews PRs. This is a personal project, so replies may take a while.
- Once a review has started, push only the changes the review asks for.
- PRs are squash-merged by default. The PR title becomes the commit title, so say what changed in one sentence.

## Conduct and security

- Everyone follows the [code of conduct](CODE_OF_CONDUCT.md).
- Report security problems as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

Contributions are released under the repository's license: the [GNU AGPL-3.0](LICENSE) or later,
with the additional permission in [NOTICE.md](NOTICE.md) that lets the app ship on the App Store.

Sign off every commit (`git commit -s`), which adds a `Signed-off-by: Your Name <email>` line. It
certifies the [Developer Certificate of Origin](https://developercertificate.org): that you wrote
the change, or have the right to submit it, under the repository's license.
