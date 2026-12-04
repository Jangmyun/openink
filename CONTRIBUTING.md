# OpenInk에 기여하기

OpenInk에 관심을 가져 주셔서 고맙습니다. 버그 제보, 기능 제안, 문서 수정, 코드 모두 환영합니다.
AI 도구(Claude Code, Codex, Copilot 등)로 작업해도 됩니다. 이 경우 도구가 [AGENTS.md](AGENTS.md)를 읽게 해 주세요.

> **English:** Issues and pull requests in English are welcome. The docs are mostly in Korean;
> [AGENTS.md](AGENTS.md) and the [decision records](docs/decisions/README.md) are the place to start,
> and any translation tool works fine on them.

## 시작하기 전에

1. [결정 기록](docs/decisions/README.md)을 훑어보세요. 프로젝트 범위([0001](docs/decisions/0001-license-and-scope.md)),
   데이터 구조([0002](docs/decisions/0002-block-tree.md)), 의존성 정책([0005](docs/decisions/0005-platform-and-tooling.md))처럼
   이미 정해진 것들이 있습니다. 이와 충돌하는 PR은 받기 어렵습니다.
2. [이슈](https://github.com/Jangmyun/openink/issues)에서 같은 내용이 있는지 검색하세요.
3. 작은 수정(오타, 명백한 버그)은 바로 PR을 보내도 됩니다. 기능 추가나 구조 변경은 **먼저 이슈로 이야기**해 주세요.
   만든 뒤에 방향이 달라 닫히는 일을 막기 위해서입니다.

## 이슈

- **버그 제보**: 재현 순서, 기대한 동작, 실제 동작, 기기·iPadOS·앱 버전. 화면 녹화나 스크린샷이 있으면 가장 좋습니다.
- **기능 제안**: 하려는 일과 지금의 불편을 먼저 적어 주세요. 구현 방법은 몰라도 됩니다.
- **설계 제안**: 되돌리기 어려운 선택(저장 형식, 새 의존성, 렌더러 등)은 이슈와 함께
  [결정 기록 템플릿](docs/decisions/0000-template.md)으로 `proposed` 초안을 올려 주세요.

라벨: `bug`, `enhancement`, `documentation`, `decision`, `good first issue`, `help wanted`, `needs-triage`.

## 개발 환경

[docs/development.md](docs/development.md)를 따르세요. 요약:

```sh
brew install xcodegen
xcodegen generate
cd Packages/OpenInkCore && swift test
```

코드 구조는 [docs/architecture.md](docs/architecture.md)에 있습니다.

## 작업 흐름

1. 저장소를 포크하고 `main`에서 브랜치를 만듭니다: `<종류>/<이슈번호>-<영문-설명>`
   (예: `feat/42-page-bookmarks`, `fix/57-pinch-undo`).
2. 기능 하나를 구현하고, 아래 체크리스트대로 검증하고, 그 단위로 커밋합니다.
3. `docs/todo.md`·`docs/roadmap.md`를 갱신하고, 사용자에게 보이는 기능이면 `README.md`도 고칩니다.
4. PR을 열고 템플릿을 채웁니다. 관련 이슈를 연결해 주세요(`Closes #번호` 또는 `Refs #번호`).

## PR 체크리스트

변경 범위에 해당하는 것만 하면 됩니다. 확인하지 못한 항목은 "미확인"과 이유를 적어 주세요.
"통과"로 적은 항목은 실제로 실행한 것이어야 합니다.

- **Core(`Packages/OpenInkCore`)**: `swift test` 통과, 새 로직에 테스트 추가
- **앱 코드**: 경고 없이 빌드
- **화면·상호작용**: 시뮬레이터나 기기에서 확인, 전후 스크린샷 첨부. `-debugUI`로 띄울 수 있으면 그 인자도 적기
- **저장 형식**: 예전 노트가 그대로 열리는지(새 필드는 `decodeIfPresent`), 저장 → 종료 → 다시 열기 확인
- **편집 동작**: 실행 취소·다시 실행 왕복 확인
- **UI 문자열**: `Localizable.xcstrings`에 영어 추가, `-AppleLanguages "(en)"`으로 확인
- **결정 기록**: 결정과 충돌하지 않는지, 새 결정이 필요하면 `proposed` 기록 포함

## 리뷰와 병합

- 메인터너가 리뷰합니다. 개인 프로젝트라 답이 늦을 수 있습니다.
- 리뷰가 시작된 PR에는 요청받은 수정만 추가해 주세요.
- 병합은 squash merge가 기본입니다. PR 제목이 커밋 제목이 되니 무엇을 바꿨는지 한 문장으로 써 주세요.

## 행동 강령과 보안

- 모든 참여자는 [행동 강령](CODE_OF_CONDUCT.md)을 지켜 주세요.
- 보안 문제는 공개 이슈가 아니라 [SECURITY.md](SECURITY.md)의 방법으로 알려 주세요.

## 라이선스

기여한 코드는 저장소와 같은 [MIT 라이선스](LICENSE)로 배포됩니다.
