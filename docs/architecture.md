---
kind: canonical
status: active
last_verified: 2026-12-04
---

# 구조 (Architecture)

코드가 어디에 있고 데이터가 어떻게 흐르는지 정리한다. 왜 이렇게 했는지는 [결정 기록](decisions/README.md)에 있다.

## 큰 그림

```
┌───────────────────────── App (iPadOS, SwiftUI + UIKit) ─────────────────────────┐
│  LibraryView ── Library ─────────────┐                                           │
│      │ open                          │ list / save / trash                       │
│  NoteEditorView ── NoteDocument ─────┤                                           │
│      │                  │ blocks ⇄ canvas types (InkBridge, CanvasImage, …)      │
│  InfiniteCanvasView (CanvasContainerView)                                        │
│      paper ▸ PDF ▸ images ▸ text ▸ PKCanvasView(ink) ▸ selection ▸ text editor   │
└──────────────────────────────────────┬──────────────────────────────────────────┘
                                       │ Note, Block, NoteStore (Foundation only)
                         Packages/OpenInkCore  ── swift test
```

- **OpenInkCore**: 데이터 모델과 저장. UI 프레임워크를 쓰지 않는다 ([0006](decisions/0006-core-package.md)).
- **Library**: 라이브러리 전체 상태(노트 목록·폴더·태그·휴지통·검색 색인). `NoteStore`를 감싼다.
- **NoteDocument**: 열린 노트 하나의 편집 상태. 블록 ↔ 화면 타입 변환, 저장 예약, 실행 취소, 필기 인식 예약.
- **InfiniteCanvasView**: `UIViewRepresentable`. 레이어를 쌓은 `CanvasContainerView`와 제스처·스크롤을 다루는 `Coordinator`.

## 디렉터리

### `Packages/OpenInkCore/Sources/OpenInkCore`

| 파일 | 내용 |
| --- | --- |
| `Note.swift` | `Note`(블록 트리 + 메타 필드), `NoteMetadata`(목록용), 태그 파싱 |
| `Block.swift` | `Block`, `BlockContent`(ink·text·frame·image·textBox), `Placement`(canvas·page·flow) |
| `Ink.swift` | `InkContent`, `InkStroke`, 점 데이터 |
| `Pages.swift` | `PageLayout`(A4·Letter, 여백·간격, 좌표 ↔ 페이지), 페이지별 잉크 분리·합치기 |
| `Paper.swift` | `PaperStyle`(색·패턴·간격), 코넬 레이아웃 |
| `NoteStore.swift` | 파일 저장·읽기, 첨부, 폴더, 휴지통, 백업 복원 ([0003](decisions/0003-local-first-storage.md)) |
| `ShapeRecognizer.swift` | 손으로 그린 획 → 직선·다각형·타원 |
| `Folder.swift`, `Geometry.swift` | 폴더 트리, `Point`·`Rect`·`Size` |

### `App/`

| 경로 | 내용 |
| --- | --- |
| `OpenInkApp.swift` | 앱 진입점, 라이브러리 창과 노트 전용 창(`WindowGroup(for: UUID.self)`) |
| `Library.swift`, `LibraryView.swift`, `NoteCard.swift` | 라이브러리 상태와 화면(사이드바·그리드·검색·정렬·휴지통) |
| `NoteDocument.swift` | 열린 노트의 편집 상태·저장·실행 취소·페이지 편집 |
| `NoteEditorView.swift` | 편집 화면: 상단 메뉴(넣기·보기·내보내기·페이지), 오버레이, 시트 |
| `InfiniteCanvasView.swift` | 캔버스 레이어, 제스처(손가락 탭, 도형 보정, 사진 길게 누르기), 키보드 회피 |
| `InkBridge.swift` | `PKDrawing` ⇄ `InkContent` 변환 |
| `Tools/` | 툴바(`ToolBarView`, `EditorToolbarHost`), 도구 상태(`ToolController`, `ToolSettings`), 색 편집, 즐겨찾기 펜, 도형 보정 |
| `Paper/` | 종이 렌더링(Metal `PaperMetalView`·`PaperShader`, CPU `PaperRenderer`), PDF 페이지 타일, PDF 목차, 종이 설정 |
| `Images/` | 사진 레이어·선택(`CanvasImages`), 텍스트 상자(`CanvasTexts`), 영역 발췌 오버레이 |
| `Export/` | PDF·PNG 내보내기, 영역 이미지(`NoteSnapshot`) |
| `Search/` | Vision 필기 인식(검색용) |
| `Settings/` | 앱 설정, 백업 내보내기·복원 |
| `PageOverviewView`, `FindInNoteView`, `Minimap`, `ZoomWindow`, `NewPageNoteView` | 페이지 목록, 노트 안 찾기, 미니맵, 확대 필기창, 새 페이지 노트 |
| `Thumbnail.swift` | 목록 썸네일 렌더링 |
| `Debug/` | 디버그 실행 인자, 샘플 라이브러리, 자체 테스트 (`#if DEBUG`, [0009](decisions/0009-device-verification.md)) |
| `Localizable.xcstrings` | UI 번역 ([0008](decisions/0008-localization.md)) |

## 주요 흐름

### 노트 열기 → 편집 → 저장

1. `LibraryView`가 노트 id를 `NavigationStack`에 넣으면 `NoteEditorView`가 `NoteStore.load`로 `Note`를 읽는다.
2. `NoteDocument`가 블록을 화면 타입으로 바꾼다: 잉크 → `PKDrawing`, 이미지 블록 → `CanvasImage`, 텍스트 상자 → `CanvasText`.
   페이지 노트는 페이지별 잉크를 세로로 이어 붙인 하나의 캔버스 좌표로 바꾼다(`PageLayout.join`).
3. 편집할 때마다 `scheduleSave()`가 1초 뒤 저장을 예약한다. 저장은 백그라운드에서 블록 트리로 되돌려
   (`split`, `storeImages`, `storeTexts`) `NoteStore.save`로 쓰고 썸네일을 갱신한다.
4. 4초 동안 변화가 없으면 필기 인식을 돌려 검색 색인(`recognizedText`)을 갱신한다.

### 캔버스 레이어 (아래 → 위)

`paperView`(Metal 종이) → `pdfView`(PDF 타일) → `imageView`(사진) → `textLayer`(텍스트 상자) →
`canvas`(PencilKit 잉크) → `selectionView`(사진 선택 틀) → `textEditor`(편집 중인 텍스트).
아래 레이어들은 캔버스의 `contentOffset`·`zoomScale`을 따라 움직인다(`syncPaper()`).

### 실행 취소

캔버스의 `UndoManager` 하나를 잉크·사진·텍스트 상자가 공유한다 ([0010](decisions/0010-shared-undo.md)).
`NoteDocument.registerUndo`로 등록하고 툴바 상태는 `ToolController.refreshUndoState()`로 갱신한다.

### PDF 노트

원본 PDF는 첨부로 보관하고, `pdfPages` 맵으로 페이지 추가·삭제·순서를 표현한다 ([0011](decisions/0011-pdf-page-map.md)).
화면은 `PDFPagesView`(CATiledLayer), 내보내기·썸네일은 `PDFPageRenderer`.
