---
id: "0027"
title: Copyleft license
status: accepted
date: 2026-12-13
deciders: [Jangmyun]
supersedes: ["0001 (license only)"]
---

# 0027. Move from MIT to a copyleft license

## Status

accepted (maintainer, 2026-12-13): AGPL-3.0-or-later, the App Store additional permission, DCO sign-off

## Context

OpenInk is MIT-licensed ([0001](0001-license-and-scope.md)): anyone may take the code, build a paid
or ad-supported app on it and keep their changes closed. The maintainer wants anyone who builds on
OpenInk, in particular to earn money with it, to publish their source under the same terms.

Facts that shape the choice:

- Every commit so far is the maintainer's, so the maintainer alone can relicense.
- Code already published under MIT stays MIT for whoever took it then. The change applies from the
  commit that makes it.
- The only dependency, SwiftMath, is MIT, which works with any of the licenses below.
- The app ships on the App Store. The Free Software Foundation considers Apple's App Store terms
  incompatible with the GPL family (VLC was pulled in 2011 over this). As the copyright holder the
  maintainer can always publish their own app; the question is outside contributions and forks.

## Options

| License | Source must be published when… | Notes |
| --- | --- | --- |
| **AGPL-3.0** | the app (or a changed copy) is distributed, **or** offered to users over a network (a web or server version) | Strongest: also covers a hosted service built from OpenInkCore |
| **GPL-3.0** | a changed copy is distributed (App Store, sideloading, …) | Doesn't cover a hosted service |
| MPL-2.0 | changed **files** of OpenInk are distributed | Weak: a closed app can link OpenInk files and add closed ones |
| Source-available, e.g. PolyForm Noncommercial | commercial use is simply not allowed | Not open source (OSI); doesn't fit "anyone can change and use" |

Copyleft licenses don't forbid selling; they make the source of any changed version public under the
same license, which removes most of the incentive to sell a closed fork.

## Proposal

- **AGPL-3.0-or-later** for the whole repository (app, OpenInkCore, tools, docs' code samples).
- An **App Store additional permission** (AGPL section 7): the code may be distributed through app
  stores whose terms add usage rules (Apple's App Store, TestFlight), as long as the complete
  corresponding source is published under the AGPL. Without it, the maintainer couldn't ship
  contributions from others on the App Store.
- Contributions keep working with a **DCO sign-off** (`Signed-off-by:`), stated in CONTRIBUTING.md:
  contributors license their changes under the repository's license, including the additional
  permission.
- `LICENSE` holds the AGPL text verbatim (so GitHub detects it); `NOTICE.md` holds the copyright notice, the additional permission and the MIT history; README, CONTRIBUTING, the About
  screen and the App Store description say "AGPL-3.0". Each source file is left without headers
  (the repository license applies), as now.
- 0001 stays in force for scope (free, no ads, no AI); only its license line is superseded.

## Questions for the maintainer

1. AGPL-3.0 (proposed) or GPL-3.0?
2. Add the App Store additional permission (proposed), or keep plain AGPL/GPL (then outside
   contributions need a CLA before they can ship on the App Store)?
3. DCO sign-off (proposed) or a CLA that lets the maintainer relicense later?

This record is a plan, not legal advice.
