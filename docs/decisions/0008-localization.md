---
id: "0008"
title: Korean UI source strings + String Catalog
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0008. The UI's source language is Korean; English comes from a String Catalog

## Decision

- UI strings in the source code are written in Korean (development language `ko`).
- Translations live in one file, `App/Localizable.xcstrings`; English (`en`) for now.
- Strings passed as `String` (UIKit titles, enum `label`s, error messages) use `String(localized:)`.
  SwiftUI literals in `Text("…")`, `Label("…")`, `Button("…")` are extracted automatically.
- User data (note titles, folder names, tags) is never translated.

## Consequences

Every new string must be extracted by `xcodebuild -exportLocalizations` and get English in the
catalog ([docs/development.md](../development.md#localization)).

## Alternatives considered

- English source strings: the maintainer and first users read Korean, so Korean source strings are
  easier to review. (Documentation is a separate matter: see [0013](0013-documentation-language.md).)
