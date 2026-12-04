---
kind: canonical
status: active
last_verified: 2026-12-04
---

# 결정 기록 (Decision Records)

메인터너가 확정한 설계·운영 결정을 기록한다. 기여자와 AI 에이전트는 작업 전에 이 목록을 확인하고,
`accepted` 결정과 충돌하는 변경을 하지 않는다.

## 규칙

- 파일 이름은 `NNNN-영문-요약.md`. 번호는 한 번 쓰면 바꾸지 않는다.
- 상태: `proposed`(제안, 논의 중) → `accepted`(메인터너 확정) / `rejected`. 나중에 바뀌면 새 기록을 만들고
  이전 기록을 `superseded`로 바꾼 뒤 새 기록의 `supersedes`에 번호를 적는다. 기존 내용은 지우지 않는다.
- 누구나 `proposed` 기록을 PR로 올릴 수 있다. `accepted`로 바꾸는 것은 메인터너만 한다.
- 새 기록은 [템플릿](0000-template.md)을 복사해서 쓴다.
- 이슈나 PR에서 결정이 내려지면, 그 내용을 대화에만 두지 말고 여기 기록으로 옮긴다.

## 목록

| 번호 | 결정 | 상태 |
| --- | --- | --- |
| [0001](0001-license-and-scope.md) | MIT 라이선스로 공개, 수익화·생성형 AI 기능 제외 | accepted |
| [0002](0002-block-tree.md) | 노트의 모든 내용은 하나의 블록 트리 (내용과 배치 분리) | accepted |
| [0003](0003-local-first-storage.md) | 노트당 폴더 하나로 로컬 저장, 하위 호환 읽기 | accepted |
| [0004](0004-pencilkit.md) | 잉크 입력·렌더링은 당분간 PencilKit, 저장은 Core 형식 | accepted |
| [0005](0005-platform-and-tooling.md) | iPadOS 26+, Swift 6, XcodeGen, 서드파티 의존성 없음 | accepted |
| [0006](0006-core-package.md) | 플랫폼 독립 로직은 OpenInkCore에 두고 테스트 | accepted |
| [0007](0007-paper-rendering.md) | 종이는 런타임 컴파일 Metal 셰이더, CPU 렌더러 대체 | accepted |
| [0008](0008-localization.md) | 한국어 원문 + String Catalog 영어 번역 | accepted |
| [0009](0009-device-verification.md) | 디버그 실행 인자로 화면 재현·검증, 사용자 데이터 불변 | accepted |
| [0010](0010-shared-undo.md) | 잉크·사진·텍스트 상자가 실행 취소 기록 공유 | accepted |
| [0011](0011-pdf-page-map.md) | PDF 원본 불변, 페이지 맵으로 편집 | accepted |
| [0012](0012-workflow.md) | 기능 단위 검증·커밋, 할 일 문서 갱신 | accepted |

## 아직 정하지 않은 것 (결정 필요)

`docs/todo.md`에서 추적한다. 제안은 `proposed` 기록으로 올린다.

- 획 묶음을 여러 잉크 블록으로 나누는 규칙 (시간 간격? 거리?)
- 동기화: y-octo(CRDT) 도입 여부와 iCloud 저장 방식
- 무한 캔버스 렌더러: PencilKit 유지 vs Metal 타일
