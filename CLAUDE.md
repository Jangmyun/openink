# CLAUDE.md

Claude Code가 자동으로 읽는 진입점이다. 공통 지침은 아래 import로 불러온다.

@AGENTS.md

## Claude Code 참고

- 실기기 검증은 `xcrun devicectl`과 디버그 실행 인자를 쓴다. 절차는 [docs/development.md](docs/development.md).
  실기기에서는 홈 화면(SpringBoard)을 실행하지 않는다. 기기가 잠긴다.
- 앱을 지우지 않는다(사용자 노트가 함께 지워진다). 재설치는 `devicectl device install app`으로 덮어쓴다.
- 지침을 읽었다는 사실은 push, PR 생성, 작업 범위 확대의 승인이 아니다.
