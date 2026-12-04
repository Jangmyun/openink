---
kind: canonical
status: active
last_verified: 2026-12-04
---

# 문서 지도

저장소 문서의 진입점과 권위 관계. 사람과 AI 모두 [AGENTS.md](../AGENTS.md) → 이 문서 → 작업에 맞는 문서 순서로 읽는다.
문서끼리 충돌하면 아래 표에서 그 주제의 **canonical** 문서를 따른다.

## 문서 목록

| 문서 | 무엇의 정본인가 | kind | status | last_verified |
| --- | --- | --- | --- | --- |
| [AGENTS.md](../AGENTS.md) | 작업 원칙, 검증 게이트, 커밋·브랜치 규칙 | canonical | active | 2026-12-04 |
| [CONTRIBUTING.md](../CONTRIBUTING.md) | 이슈·PR 절차, PR 체크리스트 | canonical | active | 2026-12-04 |
| [decisions/](decisions/README.md) | 메인터너 결정 사항 | canonical | active | 2026-12-04 |
| [architecture.md](architecture.md) | 코드 구조, 데이터 흐름 | canonical | active | 2026-12-04 |
| [development.md](development.md) | 빌드, 테스트, 디버그 인자, 현지화 | canonical | active | 2026-12-04 |
| [roadmap.md](roadmap.md) | 기능 단계와 진행 상태 (✅/🚧/⬜) | canonical | active | 2026-12-04 |
| [todo.md](todo.md) | 완료·다음 할 일, 실기기 확인 목록 | snapshot | active | 2026-12-04 |
| [README.md](../README.md) | 사용자에게 보이는 소개와 기능 목록 | guide | active | 2026-12-04 |
| [CLAUDE.md](../CLAUDE.md), [GEMINI.md](../GEMINI.md), [copilot-instructions](../.github/copilot-instructions.md) | 도구별 진입점 (AGENTS.md를 가리킴) | guide | active | 2026-12-04 |

## 메타 규칙

docs/ 아래 canonical 문서는 맨 위에 front matter를 둔다.

- `kind`: `canonical`(그 주제의 정본) · `guide`(정본을 따르는 설명) · `snapshot`(특정 시점 기록) · `decision`(결정 기록)
- `status`: `active` · `historical`(당시 기록, 현재를 보증하지 않음) · `superseded`(대체됨)
- `last_verified`: 내용을 실제 코드·동작과 마지막으로 대조한 날짜

새 문서를 만들면 이 표에 추가한다. 비슷한 내용을 두 곳에 쓰지 말고 정본에 쓰고 링크한다.

## 어디에 쓰나

| 쓰려는 내용 | 위치 |
| --- | --- |
| 메인터너가 정한 방침, 설계 선택과 이유 | `docs/decisions/NNNN-*.md` |
| 코드 구조가 바뀜 | `docs/architecture.md` |
| 빌드·검증 절차, 새 디버그 인자 | `docs/development.md` |
| 새 기능 완료, 다음 할 일 | `docs/todo.md`, `docs/roadmap.md` |
| 기여 절차 | `CONTRIBUTING.md` |
| AI·사람 공통 작업 규칙 | `AGENTS.md` |
