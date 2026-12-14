<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="OpenInk 앱 아이콘">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hant.md">繁體中文</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a> · <a href="README.pt-BR.md">Português (Brasil)</a> · <a href="README.it.md">Italiano</a>
</p>

# OpenInk

손글씨가 블록이 되는 iPad용 오픈소스 필기 노트 앱.

**[App Store에서 다운로드](https://apps.apple.com/app/id6843277494)** (무료, iPadOS 26 이상)

OpenInk는 GoodNotes와 Notability가 하는 일 — 펜 필기감, PDF 주석, 오디오 동기화, 손글씨 검색 — 을
목표로 하면서, 무한 캔버스와 블록 형식(차트, 마인드맵, 보드)을 더합니다. 블록 형식은 노트 안에
넣을 수도 있고 그 자체로 하나의 노트가 될 수도 있습니다.

> 상태: 초기 단계. App Store에 출시되어 있으며, 노트는 iCloud Drive를 통해 기기 간에 동기화됩니다.

## 기능

- GPU로 그리는 시트(점, 격자, 줄, 원하는 색) 위의 **무한 노트** — 확대·축소해도 부드럽게 유지되며,
  **프레임**: 이름을 붙인 영역으로, 내용과 함께 옮기고, 바로 이동하고, 따로 공유할 수 있습니다.
- **페이지 노트**: A4 또는 Letter, 세로 또는 가로, 줄·모눈·점·코넬 템플릿,
  자동 다음 페이지, 페이지 목록으로 이동, 끌어서 순서 바꾸기, 페이지 추가·삭제, 페이지 북마크.
- PDF, 이미지, 문서(Word, PowerPoint, Excel, HTML, RTF, 텍스트)를 페이지 노트로 **가져오기**.
- **PDF**: 가져온 PDF에 필기(타일 렌더링으로 어떤 배율에서도 선명). PDF의 텍스트를 검색할 수 있고,
  목차는 페이지 메뉴에 있으며, 페이지 사이에 빈 페이지를 넣을 수 있습니다.
- 작게 쓰기 위한 **확대 필기창**, 무한 노트용 **미니맵**, **노트 안에서 찾기**.
- **펜**: 볼펜, 만년필, 연필, 파인라이너, 형광펜. 색과 두께 슬롯을 편집할 수 있고,
  최근 사용한 색, 즐겨찾기 펜, 두 가지 지우개 모드.
- 셀프 테스트용 **가림 테이프**: 답 위에 불투명한 띠를 그리고, 탭하면 보이거나 다시 가려집니다.
  모든 테이프를 한 번에 가리거나 보일 수 있고, 펜처럼 그리고 멈추면 곧은 띠나 도형이 됩니다. 내보낼 때 가린 테이프가 그대로 인쇄되어 퀴즈로 쓸 수 있습니다.
- **스탬프**: 👍 ❤️ ⭐️ ✅ ❓ ❗️ 🔥 💡를 노트에 탭해서 표시하고, 다시 탭하면 떼어집니다.
- **올가미**: 필기, 사진, 텍스트 상자, 표를 둘러싸서 선택한 뒤, 상자를 끌어 옮기고, 모서리로
  크기를 바꾸고, 위쪽 손잡이로 필기를 회전합니다.
  탭하면 잘라내기, 복사, 복제, 삭제, 또는 **텍스트로 변환**: 손글씨를 기기 안에서 읽고(Vision,
  기기 언어 또는 설정에서 고른 언어), 쓴 줄 그대로 유지하며, 복사하거나 공유하기 전에 고칠 수 있도록 보여 줍니다.
- **그리고 멈추면** 삐뚤어진 선, 원, 사각형, 삼각형이 깔끔한 도형으로 바뀝니다.
- **Apple Pencil** 이중 탭과 스퀴즈(빠른 팔레트), 두 손가락 탭 실행 취소, 세 손가락 다시 실행.
- **움직이는 툴바**: 화면 가장자리 어디에나 붙이거나 띄워 둘 수 있고, 길게 눌러 항목을 고르고 순서를 바꿉니다.
  펜을 다시 탭하면 볼펜, 만년필, 연필, 모노라인 사이를 전환합니다.
- 노트 위의 **사진과 텍스트 상자** — 실행 취소, 글자 크기, 키보드 위로 유지되는 상자.
  빈 곳을 길게 누르거나 ⌘V를 누르면 그 자리에 사진, 텍스트, 복사한 필기를 붙여넣을 수 있으며,
  유니버설 클립보드로 다른 Apple 기기에서 복사한 것도 됩니다.
- **사진 편집**: 자르기(비파괴, 초기화 가능), 불투명도, 테두리, 둥근 모서리, 사진 위의 손잡이로 하는
  자유 회전(직각에 맞춰짐) — 화면, 내보내기, 썸네일 모두 똑같이 보입니다.
- **라이브러리**: Finder처럼 둘러봅니다 — 모든 노트와 각 폴더에서 폴더와 노트를 함께 보여 줍니다.
  중첩 폴더(경로 표시, 접을 수 있는 사이드바, 메뉴나 끌기로 폴더
  이동, 폴더마다 색과 SF Symbol 또는 이모지 아이콘), 여러 노트를 한 번에 이동·즐겨찾기·삭제하는 선택 모드
  (또는 폴더 위로 끌어 놓기), 최근, 즐겨찾기, 폴더와 노트를 날짜나 이름으로 정렬(폴더 먼저 또는 섞어서)
  하거나 끌어서 직접 정렬, 그리고 제목, 손글씨(Vision, 텍스트로 변환과 같은 언어.
  언어가 바뀌면 색인을 천천히 다시 읽음), PDF 텍스트 검색.
- **녹음**: 필기와 맞물려 녹음합니다. 강의나 회의를 녹음하면서 필기하고, 재생하면 그 순간 쓴 필기가 강조되며, 필기를 누르면 그 시점으로 이동합니다. 저용량 AAC로 노트 안에 저장되고, 화면이 잠겨도 녹음을 계속할 수 있으며, 기기 안 받아쓰기로 검색 가능한 텍스트가 됩니다.
- **텍스트 문서**: 제목, 목록, 인용, 표와 손글씨 스케치 띠를 한 흐름의 페이지에 담는 타이핑 노트입니다. 지원 기기에서는 Apple Writing Tools를 쓸 수 있고, PDF, Markdown, 일반 텍스트로 내보냅니다.
- **수식**: LaTeX로 입력한 수식을 캔버스와 PDF에 선명하게 조판하고, 실시간 미리 보기 편집기를 제공합니다. 함수 그래프, 차트, 마인드맵, 순서도, 스티커 메모, 그리고 작은 데이터베이스처럼 쓰는 표(유형이 있는 열, 정렬, 필터).
- 브라우저처럼 동작하는 **탭과 나란히 보기**: 열린 노트는 탭으로 남고, 두 노트가 한 탭을
  나란히 나눠 쓸 수 있으며(탭 막대에 묶인 한 쌍으로 표시), 손잡이로 너비를 조절합니다.
- **라이브러리 부가 기능**: 태그, 최근 삭제됨(30일), 백업과 복원, 노트를 별도 창에서 열기.
- 종이, PDF 페이지, 사진, 텍스트, 필기를 화면 그대로 담아 **PDF나 PNG로 공유** — 볼펜과 모노라인 필기는 PDF에서 벡터로 유지됩니다.
- **한국어, 영어, 일본어, 중국어(번체), 독일어, 프랑스어, 스페인어, 포르투갈어(브라질), 이탈리아어** UI.

## 원칙

- **모든 것은 블록이다.** 필기 묶음, 텍스트, 프레임, 앞으로 추가될 형식이 하나의 블록 트리를 공유하므로
  페이지 노트, 무한 노트, 텍스트 문서를 서로 변환할 수 있습니다.
- **로컬 우선.** 노트는 기기에 저장되고 iCloud로 동기화됩니다. 서버는 없습니다.
- **무료이자 오픈.** AGPL-3.0 라이선스이며 유료 등급이 없습니다. OpenInk를 바탕으로 만드는 사람도 소스를 공개해야 합니다.

## 프로젝트 구조

```
App/                      SwiftUI app (iPadOS 26+)
Packages/OpenInkCore/     Block model and storage, platform-independent and unit-tested
docs/                     Architecture, development guide, decision records, roadmap and todo
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
AGENTS.md                 Working rules for contributors and AI agents
```

## 시작하기

요구 사항: Xcode 27 이상, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open OpenInk.xcodeproj
```

Xcode 없이 코어 테스트 실행:

```sh
cd Packages/OpenInkCore && swift test
```

빌드, 디버그 실행 인자를 사용한 기기 확인, 셀프 테스트, 현지화는
[docs/development.md](docs/development.md)에서 다룹니다.

## 기여하기

버그 제보, 아이디어, 풀 리퀘스트를 환영합니다 — 한국어나 영어로 보내 주세요.

- [CONTRIBUTING.md](CONTRIBUTING.md): 이슈를 올리고 풀 리퀘스트를 보내는 방법
- [AGENTS.md](AGENTS.md): 사람과 AI 에이전트(Claude Code, Codex, Copilot, …)가 함께 따르는 작업 규칙
- [결정 기록](docs/decisions/README.md): 메인테이너가 무엇을, 왜 결정했는지
- [아키텍처](docs/architecture.md)와 [문서 지도](docs/README.md)

## 라이선스

[GNU AGPL-3.0](LICENSE)(또는 이후 버전). 전체 소스를 공개하는 한 Apple App Store 같은 앱 스토어를 통해 배포할 수 있도록 하는 추가 허가가 붙어 있습니다. [NOTICE.md](NOTICE.md)를 참고하세요([0027](docs/decisions/0027-copyleft-license.md)). 2026-12-13 이전에 공개된 코드는 MIT였습니다.

서드파티: 수식 블록을 위한 [SwiftMath](https://github.com/mgriebling/SwiftMath)(MIT)와 그 수식 글꼴(GUST Font License, SIL OFL 1.1)([0021](docs/decisions/0021-math-blocks.md)). 앱의 설정 › 오픈소스 라이선스에서 목록을 볼 수 있습니다.
