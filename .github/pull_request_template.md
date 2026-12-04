<!-- 기여 가이드: CONTRIBUTING.md · 작업 원칙: AGENTS.md · English is welcome. -->

## 무엇을 바꿨나요 / Summary

<!-- 무엇을, 왜. 사용자에게 보이는 변화가 있으면 그것부터. -->

## 관련 이슈 / Related issues

<!-- 완전히 해결하면 Closes #번호, 일부면 Refs #번호 -->

Closes #

## 스크린샷 / Screenshots

<!-- 화면이 바뀌면 전후 스크린샷. 디버그 인자로 띄울 수 있으면 그 명령도 (예: -sampleLibrary -debugOpen "회의 메모" -debugUI text) -->

## 검증 / Verification

<!-- 해당하는 것만 체크. 확인하지 못한 것은 체크하지 말고 아래에 "미확인: 이유"를 적어 주세요. -->

- [ ] Core: `cd Packages/OpenInkCore && swift test` 통과 (새 로직에 테스트 추가)
- [ ] 앱이 경고 없이 빌드됨
- [ ] 시뮬레이터/기기에서 바뀐 화면·동작 확인 (기기·iPadOS: )
- [ ] 저장 형식 변경 시: 예전 노트가 그대로 열림, 저장 → 종료 → 다시 열기 확인
- [ ] 편집 동작 변경 시: 실행 취소·다시 실행 왕복 확인
- [ ] UI 문자열 추가 시: `Localizable.xcstrings`에 영어 추가, 영어로 실행해 확인
- [ ] `docs/todo.md`·`docs/roadmap.md`(·`README.md`) 갱신

미확인 / Not verified:

## 결정 기록 / Decision records

- [ ] 기존 결정 기록([docs/decisions](https://github.com/Jangmyun/openink/blob/main/docs/decisions/README.md))과 충돌하지 않음
- [ ] 새 결정이 필요한 변경이면 `proposed` 기록을 포함함 (번호: )

## AI 사용 / AI assistance

<!-- 선택. AI 도구를 썼다면 무엇을 맡겼는지 한 줄로. 검증은 사람이 책임집니다. -->
