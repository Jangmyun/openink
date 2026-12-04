---
kind: canonical
status: active
last_verified: 2026-12-04
---

# 개발 가이드 (Development)

빌드, 테스트, 실기기 검증, 현지화 절차. 기여 절차는 [CONTRIBUTING.md](../CONTRIBUTING.md).

## 준비

- macOS, Xcode 27 이상 (iPadOS 26 SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

```sh
xcodegen generate          # project.yml → OpenInk.xcodeproj (커밋하지 않음)
open OpenInk.xcodeproj
```

`project.yml`이나 파일 목록을 바꾸면 `xcodegen generate`를 다시 실행한다.

## 테스트

### Core 단위 테스트 (Xcode 없이)

```sh
cd Packages/OpenInkCore && swift test
```

### 앱 빌드

```sh
xcodebuild -project OpenInk.xcodeproj -scheme OpenInk \
  -destination 'generic/platform=iOS Simulator' build
```

실기기 빌드는 본인 팀 ID를 인자로 준다(저장소에 넣지 않는다):

```sh
xcodebuild -project OpenInk.xcodeproj -scheme OpenInk \
  -destination 'id=<기기 UDID>' -allowProvisioningUpdates DEVELOPMENT_TEAM=<팀 ID> build
xcrun devicectl device install app --device <UDID> build/Build/Products/Debug-iphoneos/OpenInk.app
```

> 앱을 삭제하면 기기의 노트가 함께 지워진다. 재설치는 `install app`으로 덮어쓴다.

## 디버그 실행 인자로 화면 확인

디버그 빌드는 실행 인자로 화면을 바로 띄운다. 터치 없이 같은 화면을 재현해 캡처할 수 있어
PR 스크린샷과 AI 에이전트 검증에 쓴다 ([0009](decisions/0009-device-verification.md)).

```sh
xcrun devicectl device process launch --device <UDID> --terminate-existing \
  io.github.jangmyun.openink -- -sampleLibrary -debugOpen "회의 메모" -debugUI text
xcrun devicectl device capture screenshot --device <UDID> --destination shot.png
```

`--` 뒤에 앱 인자를 쓴다(빠뜨리면 devicectl이 인자를 삼킨다). 시뮬레이터는 `xcrun simctl launch <기기> io.github.jangmyun.openink -sampleLibrary …`.

| 인자 | 효과 |
| --- | --- |
| `-sampleLibrary` | 임시 폴더의 샘플 라이브러리 사용 (실제 노트는 건드리지 않음) |
| `-openFirstNote`, `-debugOpen <제목>` | 실행하자마자 노트 열기 |
| `-debugSelect <폴더 이름\|favorites\|#태그\|trash>` | 라이브러리 사이드바 선택 |
| `-debugSearch <검색어>` | 라이브러리 검색 |
| `-debugScrollY <값>` | 노트를 연 뒤 세로 스크롤 |
| `-debugToolbar <top\|bottom\|leading\|trailing\|floating\|floatingVertical>` | 이번 실행에서만 툴바 위치 변경 (저장 안 함) |
| `-debugUI <이름>` | 화면 일부를 띄움: `colorPicker` `colorAdd` `penTypes` `palette` `placement` `paper` `pages` `pdfEdit` `bookmark` `outline` `jump` `fit` `image` `text` `zoomWindow` `minimap` `find` `ruler` `excerpt` `excerptOverlay` `newWindow` `settings` `newPageNote` |
| `-debugSelfTest` | 임시 저장소에서 왕복 검사 실행, 결과를 `[OpenInk] selftest … PASS/FAIL`로 로그 |
| `-debugOCR` | 라이브러리 필기 인식 결과 로그 |
| `-debugExport` | 모든 노트를 PDF·PNG로 앱 `tmp/DebugExport`에 내보냄 |
| `-AppleLanguages "(en)"` | 영어 UI로 실행 (시스템 인자) |

자체 테스트 로그 보기:

```sh
xcrun devicectl device process launch --device <UDID> --terminate-existing --console \
  io.github.jangmyun.openink -- -debugSelfTest | grep selftest
```

새 화면이나 동작을 만들면 그것을 여는 `-debugUI` 값과, 가능하면 `-debugSelfTest` 검사를 추가한다.
디버그 코드는 `#if DEBUG` 안에 두고 사용자 노트·설정을 저장하지 않는다.

## 현지화

한국어가 원문, 영어 번역은 `App/Localizable.xcstrings` ([0008](decisions/0008-localization.md)).

1. SwiftUI 리터럴(`Text("…")`, `Label("…", systemImage:)`, `Button("…")`)은 그대로 쓴다.
2. `String`으로 전달되는 문자열은 `String(localized: "…")`로 감싼다 (UIKit, enum `label`, 메시지).
3. 추출된 키 확인:

   ```sh
   xcodebuild -exportLocalizations -project OpenInk.xcodeproj -localizationPath /tmp/loc \
     -exportLanguage en SWIFT_EMIT_LOC_STRINGS=YES
   ```

4. 새 키를 `Localizable.xcstrings`의 `strings`에 영어(`en`)와 함께 추가한다. 형식 지정자는 키와 같게
   (`%lld`, `%@`), 순서가 바뀌면 `%1$@`, `%2$lld`처럼 위치를 적는다.
5. `-AppleLanguages "(en)"`으로 실행해 확인한다.

## 문서

- 기능을 끝내면 `docs/todo.md`·`docs/roadmap.md` 체크, 사용자 기능이면 `README.md` 기능 목록.
- 메인터너 결정은 [docs/decisions/](decisions/README.md)에 기록.
- canonical 문서 맨 위 front matter의 `last_verified`는 내용을 실제 코드와 대조한 날짜로 갱신한다.
