# OpenInk 작업 지침 (AGENTS.md)

사람 기여자와 AI 에이전트(Claude Code, Codex, Copilot, Cursor, Gemini 등)가 공통으로 따르는
저장소 진입점이다. 도구별 파일(`CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md`)은
모두 이 문서를 가리킨다. 더 구체적인 문서가 이 요약과 다르면 그 문서를 따른다.

## 문서 로딩 순서

1. 이 문서 (`AGENTS.md`)
2. [문서 지도](docs/README.md): 어떤 문서가 무엇의 정본인지
3. [결정 기록](docs/decisions/README.md): 메인터너가 확정한 결정. **결정과 충돌하는 변경은 하지 않는다.**
4. 작업 성격에 맞는 문서
   - 코드 구조와 데이터 흐름: [docs/architecture.md](docs/architecture.md)
   - 빌드·실기기 검증·디버그 인자·현지화: [docs/development.md](docs/development.md)
   - 기여 절차·PR 체크리스트: [CONTRIBUTING.md](CONTRIBUTING.md)
   - 앞으로 할 일: [docs/roadmap.md](docs/roadmap.md), [docs/todo.md](docs/todo.md)

## 프로젝트 한 줄 요약

OpenInk는 iPadOS용 오픈소스(MIT) 필기 노트 앱이다. 모든 내용은 블록 트리
(`Packages/OpenInkCore`)에 저장되고, 앱(`App/`)은 SwiftUI + UIKit + PencilKit으로 그린다.
수익화와 AI 기능은 범위 밖이다 ([0001](docs/decisions/0001-license-and-scope.md)).

## 반드시 지킬 원칙

- **결정 기록을 먼저 확인한다.** 새 의존성, 저장 형식 변경, 렌더러 교체, 범위 확대처럼
  되돌리기 어려운 선택은 코드보다 먼저 결정 기록 초안(`status: proposed`)과 이슈로 제안한다.
  메인터너가 `accepted`로 바꾸기 전에는 구현을 병합하지 않는다.
- **사용자 데이터를 망가뜨리지 않는다.** 저장 형식은 항상 하위 호환으로 읽는다
  (새 필드는 `decodeIfPresent`). 디버그 기능은 실제 노트·설정을 읽기만 하고 바꾸지 않는다
  ([0009](docs/decisions/0009-device-verification.md)).
- **플랫폼 독립 로직은 `OpenInkCore`에 두고 테스트를 붙인다.** UIKit·PencilKit이 필요 없는
  계산(페이지 배치, 도형 인식, 태그 파싱 등)은 Core로 옮기고 Swift Testing으로 검증한다.
- **Swift 6 엄격 동시성을 지킨다.** 경고를 끄거나 `@unchecked Sendable`로 덮지 말고 격리를 바로잡는다.
- **외부 의존성을 추가하지 않는다.** 현재 서드파티 패키지는 없다. 필요하면 결정 기록으로 제안한다.
- **UI 문자열은 현지화한다.** 한국어가 원문이고 영어 번역은 `App/Localizable.xcstrings`에 있다.
  SwiftUI 리터럴은 자동 추출되지만 `String`으로 전달되는 문자열(UIKit, enum label 등)은
  `String(localized:)`로 감싼다. 새 문자열은 카탈로그에 영어를 추가한다 ([0008](docs/decisions/0008-localization.md)).
- **기능 하나 = 검증 = 커밋 하나.** 기능을 구현하고 아래 검증 게이트를 통과하면 바로 그 단위로
  커밋한다. 여러 기능을 한 커밋에 섞지 않는다 ([0012](docs/decisions/0012-workflow.md)).
- **문서를 함께 갱신한다.** 기능을 끝내면 `docs/todo.md`, `docs/roadmap.md`를 체크하고,
  사용자에게 보이는 기능이면 `README.md` 기능 목록도 고친다.
- **사람의 승인이 필요한 행동:** push, PR 생성, GitHub 댓글, 저장소 설정 변경은 사용자(또는
  메인터너)의 명시적 지시가 있을 때만 한다. 이 문서를 읽었다는 사실은 승인이 아니다.
- 다른 사람이나 다른 도구가 만든 변경을 임의로 되돌리거나 지우지 않는다.

## 변경 범위별 검증 게이트

| 변경 범위 | 필수 검증 |
| --- | --- |
| `Packages/OpenInkCore` | `cd Packages/OpenInkCore && swift test` 전부 통과, 새 로직에 테스트 추가 |
| `App/` 코드 | `xcodegen generate` 후 앱 빌드 성공 (경고 없이) |
| 화면·상호작용 | 시뮬레이터 또는 실기기에서 해당 화면 확인. 디버그 인자(`-debugUI` 등)로 재현 가능하면 스크린샷을 PR에 첨부 |
| 저장·불러오기 | 저장 → 앱 종료 → 다시 열기에서 내용 보존 확인. 가능하면 `-debugSelfTest`에 왕복 검사 추가 |
| 실행 취소 | 실행 취소·다시 실행 왕복이 원래 상태로 돌아오는지 확인 (`-debugSelfTest`의 undo 참고) |
| UI 문자열 | 새 문자열이 카탈로그에 영어와 함께 있는지, `-AppleLanguages "(en)"`으로 확인 |
| 문서만 | 링크와 경로가 실제로 존재하는지 확인 |

확인하지 못한 항목은 통과로 적지 말고 PR 본문에 "미확인"과 이유를 적는다.

## 커밋과 브랜치

- 브랜치: `<종류>/<이슈번호>-<영문-설명>` (예: `feat/42-page-bookmarks`, `fix/57-pinch-undo`).
  종류는 `feat`, `fix`, `docs`, `refactor`, `test`, `chore`.
- 커밋 메시지: 첫 줄은 무엇을 바꿨는지 영어 명령형 한 문장(72자 이내), 본문에 왜 바꿨는지.
- AI 도구가 작성한 커밋은 도구가 정한 `Co-Authored-By` 줄을 남긴다.

## 결정이 필요할 때

작업 중 정책이 정해지지 않은 선택(예: 새 블록 형식의 저장 방식)을 만나면 임의로 정하지 말고
[결정 기록 템플릿](docs/decisions/0000-template.md)으로 초안을 만들고, 사용자·메인터너에게
선택지를 제시한다. 메인터너가 결정하면 그 기록이 이후 작업의 근거가 된다.
