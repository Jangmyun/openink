<!-- Contributing guide: CONTRIBUTING.md · Working rules: AGENTS.md · Korean is welcome. / 한국어로 써도 됩니다. -->

## Summary

<!-- What changed and why. Start with anything users will notice. -->

## Related issues

<!-- Closes #123 if this fully resolves it, Refs #123 if partly. -->

Closes #

## Screenshots

<!-- Before/after for any screen change. If a debug argument opens it, include the command
     (e.g. -sampleLibrary -debugOpen "회의 메모" -debugUI text). -->

## Verification

<!-- Tick only what you actually ran. List anything you couldn't check under "Not verified" with the reason. -->

- [ ] Core: `cd Packages/OpenInkCore && swift test` passes (tests added for new logic)
- [ ] The app builds with no warnings
- [ ] Changed screens/behavior checked in the simulator or on a device (device, iPadOS: )
- [ ] Storage format changes: older notes still open; save → quit → reopen works
- [ ] Editing actions: undo and redo round-trip
- [ ] New UI strings: English added to `Localizable.xcstrings`, checked with the English UI
- [ ] `docs/todo.md`, `docs/roadmap.md` (and `README.md`) updated

Not verified:

## Decision records

- [ ] No conflict with the existing [decision records](https://github.com/Jangmyun/openink/blob/main/docs/decisions/README.md)
- [ ] If this needs a new decision, a `proposed` record is included (number: )

## AI assistance

<!-- Optional. If you used an AI tool, say in one line what it did. People remain responsible for verification. -->
