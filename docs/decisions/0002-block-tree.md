---
id: "0002"
title: 모든 내용은 블록 트리
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0002. 노트의 모든 내용은 하나의 블록 트리에 담는다

## 배경

필기, 글, 사진, 프레임, 앞으로 올 차트·표·수식을 노트 형식(무한·페이지·문서)과 상관없이 다뤄야 한다.

## 결정

- `OpenInkCore`의 `Note`는 `rootID`와 `blocks: [BlockID: Block]` 트리를 가진다.
- 블록은 **내용**(`BlockContent`: `ink`, `text`, `frame`, `image`, `textBox`, …)과
  **배치**(`Placement`: `canvas(origin)`, `page(index, origin)`, `flow`)를 따로 가진다.
  같은 내용이 배치만 바꿔 무한 노트·페이지 노트·문서 사이를 오갈 수 있게 하기 위해서다.
- 새 형식(차트, 표 등)은 새 `BlockContent` case로 추가한다. 노트 종류별로 별도 모델을 만들지 않는다.

## 결과

- 새 블록을 추가할 때는 Core에 case, 인코딩 하위 호환(`decodeIfPresent`), 테스트를 함께 추가한다.
- 화면 쪽 타입(`CanvasImage`, `CanvasText` 등)은 블록에서 만들고 저장할 때 블록으로 되돌린다.
