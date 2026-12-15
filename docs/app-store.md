---
kind: canonical
status: active
last_verified: 2026-12-05
---

# App Store listing

What OpenInk sends to App Store Connect. Edit here first, then copy into App Store Connect, so the
listing is reviewed like code.

## App

| Field | Value |
| --- | --- |
| Name | OpenInk (Korean); **OpenInk Notes** in English (U.S.), where "OpenInk" is taken |
| App Store Connect app ID | 6843277494 |
| Bundle ID | `io.github.jangmyun.openink` |
| SKU | `openink-ipad` |
| Primary language | Korean |
| Localizations | Korean, English (U.S.); since 0.4.1 also Japanese, Chinese (Traditional), German, French, Spanish (Spain), Portuguese (Brazil), Italian — texts in [app-store/](app-store/) |
| Category | Productivity (secondary: Education) |
| Price | Free; optional tips as in-app purchases that unlock nothing ([0034](decisions/0034-tips.md), [below](#in-app-purchases)) |
| Availability | Every country except mainland China (needs AIGC filing and a security assessment) |
| Release | Automatically after approval |
| Copyright | 2026 OpenInk contributors |
| Age rating | 4+ (no objectionable content, no web access, no user-generated content shared with others) |
| Support URL | https://github.com/Jangmyun/openink/issues |
| Marketing URL | https://github.com/Jangmyun/openink |
| Privacy policy URL | https://github.com/Jangmyun/openink/blob/main/PRIVACY.md (set for each localization: Korean and English) |
| App privacy | Data not collected (tips are processed by Apple; the app sends nothing, [0034](decisions/0034-tips.md)) |
| Export compliance | No non-exempt encryption (`ITSAppUsesNonExemptEncryption = NO`) |

## Listings from 0.4.1

One file per App Store localization in [app-store/](app-store/) (name, subtitle, promotional text,
keywords, description, What's New 0.4.1), with the description updated for 0.4.0's features. They go in
with 0.4.1, the first build with the translated app; until then the sections below are what's live.
Screenshots: the new localizations reuse the English set.

## Korean (primary)

**Subtitle** (≤ 30): 오픈소스 손글씨 노트

**Promotional text** (≤ 170): 광고도 구독도 계정도 없는 iPad 필기 노트. 무한 캔버스와 페이지 노트, PDF 필기, 도형 보정, 손글씨 검색, iCloud 동기화까지 무료로.

**Keywords** (≤ 100): 필기,노트,손글씨,애플펜슬,펜슬,PDF,필기앱,무한캔버스,오픈소스,메모,강의,공부,다이어리

**Description**

OpenInk는 iPad와 Apple Pencil을 위한 무료 오픈소스 필기 노트 앱입니다. 광고, 구독, 계정이 없고, 노트는 내 iPad와 내 iCloud Drive에만 저장됩니다.

• 무한 노트와 페이지 노트 — 끝없이 넓은 캔버스, 또는 A4·Letter 페이지(줄·모눈·점·코넬 양식)
• 펜 — 볼펜·만년필·연필·모노라인, 형광펜, 획·부분 지우개, 올가미, 자, 확대 필기창
• 그리고 멈추면 도형으로 — 직선·꺾인 선·호·다각형·원·타원으로 바뀌고, 핸들로 크기를 조절
• 사진, 텍스트 상자, 영역 발췌
• 가져오기 — PDF, 이미지, Word·PowerPoint·Excel 문서를 페이지 노트로
• PDF 위에 필기, 페이지 추가·숨기기·순서 바꾸기, 북마크, 목차
• 프레임 — 무한 노트의 영역에 이름을 붙이고, 내용과 함께 옮기고, 따로 내보내기
• 손글씨 검색(한국어·영어)과 PDF 텍스트 검색
• 폴더, 즐겨찾기, 태그
• PDF(선명한 벡터 잉크)·PNG로 내보내기
• iCloud Drive 동기화, 백업과 복원
• 툴바 위치와 항목을 원하는 대로

소스 코드는 AGPL-3.0 라이선스로 공개되어 있습니다. 버그 제보와 기여를 환영합니다: github.com/Jangmyun/openink

## English (U.S.)

**Name**: OpenInk Notes

**Subtitle**: Open-source handwritten notes

**Promotional text**: Handwritten notes for iPad with no ads, subscription or account. Infinite canvas, page notes, PDF markup, shape snapping, handwriting search and iCloud sync — free.

**Keywords**: notes,handwriting,pencil,apple pencil,pdf,annotate,notebook,infinite canvas,open source,study

**Description**

OpenInk is a free, open-source note app for iPad and Apple Pencil. No ads, no subscription, no account — your notes stay on your iPad and in your own iCloud Drive.

• Infinite notes and page notes — an endless canvas, or A4 and Letter pages (lined, grid, dotted, Cornell)
• Pens — ballpoint, fountain pen, pencil, monoline, highlighter, stroke and pixel erasers, lasso, ruler, zoom window
• Draw and hold for clean shapes — lines, bent lines, arcs, polygons, circles and ellipses, resizable with handles
• Photos, text boxes, area excerpts
• Import PDFs, images, and Word, PowerPoint and Excel documents as page notes
• Write on PDFs; add, hide and reorder pages; bookmarks and table of contents
• Frames — name areas of an infinite note, move them with their contents, export them on their own
• Handwriting search (Korean and English) and PDF text search
• Folders, favorites and tags
• Export as PDF (sharp vector ink) or PNG
• iCloud Drive sync, backup and restore
• Put the tool bar where you like and choose what's on it

The source code is licensed under the AGPL-3.0. Bug reports and contributions welcome: github.com/Jangmyun/openink

## Review notes

No account or sign-in. OpenInk has no server: notes are stored on the device, or in the user's own
iCloud Drive when available. Apple Pencil is recommended; to try it with a finger, turn on
Settings (gear in the library sidebar) › "Draw with finger". Shape snapping: draw a shape and hold
the pencil still for half a second. In-app purchases are optional tips (Settings › Support OpenInk)
that unlock nothing; every feature is free.

## What's New, 0.3.0

Korean:

```
• 스탬프: 좋아요·하트·별·체크·물음표·느낌표·불꽃·전구 스탬프를 탭해서 붙이고, 다시 탭하면 떼어집니다.
• 올가미의 '스타일': 선택한 필기의 필기도구(볼펜·만년필·연필·모노라인), 색, 두께를 바꿀 수 있습니다.
• 새 속지 '여백 줄': 왼쪽에 빨간 여백선이 있는 줄 노트.
• 지우개를 가림 테이프나 스탬프 위에 올리면 지워질 대상이 흐리게 표시됩니다(Apple Pencil 호버 포함).
• 툴바를 아래에 두면 반쯤 가려지던 문제를 고쳤습니다.
• 얇은 두께 버튼을 작은 점을 정확히 눌러야만 선택되던 문제를 고쳤습니다.
```

English:

```
• Stamps: tap a thumbs-up, heart, star, check, question mark, exclamation mark, flame or light bulb onto a note; tap again to take it off.
• Lasso Style: change the pen (ballpoint, fountain pen, pencil, monoline), color and width of selected writing.
• New paper: ruled pages with a red margin line.
• The eraser now shows which cover tapes and stamps it will remove, including while the Apple Pencil hovers.
• Fixed the tool bar being half hidden when docked at the bottom.
• Thin width buttons no longer need a tap right on their small dot.
```

Notes with stamps need 0.3.0 to open (format 6).

App Store Connect refuses emoji in What's New ("invalid characters"): name them in words. A new
version starts with the previous version's notes in every language; replace them in each.

## What's New, 0.4.0

Notes with a recording need 0.4.0 to open (format 8), text documents too (format 9); older versions
say so instead of opening them.

Korean:

```
• 녹음: 필기하면서 강의나 회의를 녹음하고, 재생하면 그때 쓴 필기가 강조됩니다. 필기를 누르면 그 순간으로 이동합니다. 기기 안에서 받아쓰기도 됩니다.
• 텍스트 문서: 문단, 제목, 목록, 표와 손글씨 스케치를 한 문서에 씁니다. PDF와 Markdown으로 내보낼 수 있습니다.
• 손글씨를 텍스트로 복사: 올가미로 고른 필기를 글자로 바꿔 복사합니다. 한국어, 영어, 일본어, 중국어, 유럽 언어 등을 읽습니다.
• 라이브러리: 폴더와 노트를 한곳에 보여 주고, 원하는 순서로 끌어서 정렬할 수 있습니다. 여러 개를 골라 한 번에 옮기고, 폴더 안에 폴더를 만들고, 폴더 색과 아이콘을 바꿀 수 있습니다.
• 사진 편집: 자르기, 투명도, 테두리, 둥근 모서리, 자유 회전.
• 빈 곳을 길게 눌러 사진, 텍스트, 필기를 붙여넣습니다. 다른 기기에서 복사한 것도 됩니다.
• 획이 많은 부분을 올가미로 옮길 때 바로 따라옵니다.
• iCloud 동기화와 저장 안정성을 높였습니다.
```

English:

```
• Audio: record a lecture or meeting while you write. Playback highlights the ink written at that moment; tap ink to jump there. On-device dictation, too.
• Text documents: paragraphs, headings, lists, tables and handwritten sketches in one document, exported as PDF or Markdown.
• Copy handwriting as text: lasso ink and copy it as text, in Korean, English, Japanese, Chinese, European languages and more.
• Library: folders and notes together, in any order you drag them to. Move many at once, put folders in folders, and give folders colors and icons.
• Photo editing: crop, opacity, border, rounded corners and free rotation.
• Touch and hold an empty spot to paste pictures, text and ink, also from your other devices.
• Moving dense ink with the lasso follows your finger right away.
• More reliable saving and iCloud sync.
```

## What's New, 0.3.1

Korean:

```
• 획 지우개도 두께를 고를 수 있습니다.
• 지우개를 한 번 더 누르면 지우개 옵션이 열립니다. '지운 후 이전 도구로'를 켜면 한 번 지우고 펜을 뗐을 때 쓰던 도구로 돌아갑니다.
• 작은 iPad에서 툴바가 화면 밖으로 넘치던 문제를 고쳤습니다. 이제 툴바를 밀어서 스크롤할 수 있습니다.
• 플로팅 툴바도 화면보다 길어지지 않고 스크롤됩니다.
• 오픈소스 라이선스를 AGPL-3.0으로 바꿨습니다.
```

English:

```
• The stroke eraser has width settings too.
• Tap the eraser again for Eraser Options: with "Back to Previous Tool" on, one eraser stroke takes you back to the tool you were using.
• On smaller iPads the tool bar no longer runs off screen: swipe it to scroll.
• The floating tool bar stays within the screen and scrolls too.
• The open-source license is now the AGPL-3.0.
```

## In-app purchases

Optional tips ([0034](decisions/0034-tips.md)): three **consumables** that unlock nothing. Create
them in App Store Connect › In-App Purchases with exactly these product IDs (the app asks for them by
ID, `App/Settings/TipJar.swift`) and add them to the version's "In-App Purchases and Subscriptions"
before submitting it; the first ones must be reviewed with a new app version.

| Reference name | Product ID | Type | Price (base: U.S.) |
| --- | --- | --- | --- |
| Tip Small | `io.github.jangmyun.openink.tip.small` | Consumable | US$0.99 |
| Tip Medium | `io.github.jangmyun.openink.tip.medium` | Consumable | US$2.99 |
| Tip Large | `io.github.jangmyun.openink.tip.large` | Consumable | US$9.99 |

Prices live only in App Store Connect; let it set the other storefronts from the U.S. price. The app
shows StoreKit's localized `displayPrice`. Availability: the same countries as the app. The local
test copy of these products is `App/OpenInk.storekit` ([development.md](development.md#testing-tips));
keep it in step.

**Display name** (≤ 35) and **description** (≤ 55) per localization, checked with Python:

| Localization | Small | Medium | Large | Description (all three) |
| --- | --- | --- | --- | --- |
| Korean | 작은 팁 | 보통 팁 | 큰 팁 | OpenInk 개발을 응원합니다. 잠금 해제되는 기능은 없습니다. |
| English (U.S.) | Small Tip | Medium Tip | Large Tip | Supports OpenInk's development. Unlocks nothing. |
| Japanese | 小さなチップ | 中くらいのチップ | 大きなチップ | OpenInkの開発を応援します。追加される機能はありません。 |
| Chinese (Traditional) | 小額小費 | 中額小費 | 大額小費 | 支持 OpenInk 的開發，不會解鎖任何功能。 |
| German | Kleines Trinkgeld | Mittleres Trinkgeld | Großes Trinkgeld | Unterstützt OpenInk. Schaltet keine Funktionen frei. |
| French | Petit pourboire | Pourboire moyen | Gros pourboire | Soutient le développement d'OpenInk. Ne débloque rien. |
| Spanish (Spain) | Propina pequeña | Propina mediana | Propina grande | Apoya el desarrollo de OpenInk. No desbloquea nada. |
| Portuguese (Brazil) | Gorjeta pequena | Gorjeta média | Gorjeta grande | Apoia o OpenInk. Não desbloqueia nenhum recurso. |
| Italian | Mancia piccola | Mancia media | Mancia grande | Sostiene lo sviluppo di OpenInk. Non sblocca nulla. |

**Review screenshot** (one per product, can be the same): Settings › Support OpenInk with the three
tips and their prices, from a sandbox run once the products load (`-debugUI tips` opens it). Until
then that run shows the section with its "can't load" note, which doesn't show the products.

**Review notes** (each product): "Optional tip to support the free, open-source app. It unlocks
nothing: every feature is free. Settings (gear in the library sidebar) › Support OpenInk."

## Screenshots

13-inch iPad, 2732 × 2048, Korean and English. Six slides, each a pastel background, a headline
and the screen in an iPad frame (in the style of other note apps' listings):

1. Library — "광고도, 구독도 없는 필기 노트" / "Handwritten notes. No ads, no subscription."
2. Annotated lecture PDF — "PDF 위에 바로 쓰고, 칠하고, 표시하세요" / "Highlight and annotate any PDF."
3. Flowchart from shape snapping — "그리고 멈추면, 깔끔한 도형으로" / "Draw and hold for clean shapes."
4. Board with frames, a table and code — "끝없는 캔버스를 프레임으로 정리" / "An endless canvas, organized in frames."
5. Cornell lab note with a table and graph — "표와 그래프까지, 노트 하나에" / "Tables, graphs and notes in one place."
6. Tool bar editor — "툴바는 내 손에 맞게" / "Make the tool bar yours."

Regenerate with a Debug build on an iPad: `tools/appstore/capture.sh <UDID> <folder>`. The screens come
from the `-showcaseLibrary` debug library (`App/Debug/DebugShowcase.swift`, temporary folder only).
Headlines must stay true for the screen they're on.

## Repository images

- `docs/images/icon.png`: the app icon at 256 px, shown at the top of the README.
- `docs/images/social-preview.png`: 1280 × 640, the image shown when the repository link is shared
  (GitHub › Settings › General › Social preview). The icon's blue, the icon, the name, the tagline in
  English and Korean, and the shape-snapping App Store screenshot in an iPad frame.

## History

| Date | Version (build) | What happened |
| --- | --- | --- |
| 2026-12-05 | 0.1.0 (1) | App record created, build uploaded; TestFlight internal group "Maintainers"; submitted for review (release automatically after approval) |
| 2026-12-06 | 0.1.0 (2) | Resubmitted with a screen recording and answers in the review notes; rejected (2.1.0, "crashed on launch", no crash log) |
| 2026-12-07 | 0.2.0 (3) | Library now opens off the main thread at launch (a first launch with iCloud could block); review notes mention SwiftMath; approved and released |
| 2026-12-08 | 0.2.1 (4) | Exports match the screen, cover tape handles; submitted for review |
| 2026-12-12 | 0.3.0 (5) | Stamps, lasso Style, margin-ruled pages, eraser preview over tapes, bottom tool bar fix; build uploaded |
| 2026-12-12 | 0.3.0 (6) | Plus: tool bar buttons take taps anywhere on their square (thin width slots needed a tap on the dot); submitted for review with build 6 (Korean and English notes) |
| 2026-12-13 | 0.3.0 (6) | Approved and released before it could be withdrawn; build 7 as 0.3.0 was refused ("train 0.3.0 is closed") |
| 2026-12-13 | 0.3.1 (7) | The tool bar scrolls on smaller iPads (a tester couldn't reach the third width slot); license now AGPL-3.0; stroke eraser widths and "Back to Previous Tool"; store description now says AGPL-3.0 (Korean and English); submitted for review |
| 2026-12-14 | 0.4.0 (8) | Audio recordings, text documents, copy handwriting as text, Finder-like library with manual order, nested folders and folder styles, photo editing, touch-and-hold paste; sync and saving fixes from random testing; built from `test/all`; submitted for review (review notes: AGPL-3.0, microphone and on-device dictation) |
| 2026-12-15 | 0.4.1 (10) | 0.4.0 approved and released. 0.4.1: seven new languages (app and store listing, English screenshots for the new ones), dictation in the preferred language, eraser widths with a ring, optional tips (three consumable IAPs, submitted with this version); built from `fix/eraser-cursor`; submitted for review |
