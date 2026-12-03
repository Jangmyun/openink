# OpenInk

An open-source handwriting note app for iPad, where handwriting becomes blocks.

OpenInk aims to cover what GoodNotes and Notability do — pen feel, PDF annotation,
audio sync, handwriting search — and adds an infinite canvas plus block formats
(charts, mind maps, boards) that live either inline in a note or as their own note.

> Status: early setup. Not usable yet.

## Principles

- **Everything is a block.** Ink clusters, text, frames and future formats share one block tree,
  so page notes, infinite notes and text documents convert into each other.
- **Local-first.** Notes live on the device and sync through iCloud. No server.
- **Free and open.** MIT licensed, no paid tier.

## Project layout

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model, platform-independent and unit-tested
docs/                     Roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
```

## Getting started

Requirements: Xcode 27+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open OpenInk.xcodeproj
```

Run the core tests without Xcode:

```sh
cd Packages/OpenInkCore && swift test
```

## License

[MIT](LICENSE)
