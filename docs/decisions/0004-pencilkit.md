---
id: "0004"
title: 잉크 엔진은 당분간 PencilKit
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0004. 필기 입력과 잉크 렌더링은 당분간 PencilKit을 쓴다

## 배경

Apple Pencil 지연, 압력, 손바닥 무시, 올가미, 자(ruler)를 직접 만들려면 비용이 크다.

## 결정

- 캔버스는 `PKCanvasView` 하나(무한 노트는 큰 캔버스, 페이지 노트는 페이지를 세로로 잇는 캔버스).
- 저장은 PencilKit 형식이 아니라 Core의 `InkContent`(획·점 배열)로 변환해 둔다.
  렌더러를 바꿔도 데이터는 그대로 쓸 수 있게 하기 위해서다.
- 종이·PDF·사진·글 상자는 캔버스 아래·위의 별도 레이어로 그린다.

## 열린 질문

아주 큰 무한 노트의 성능을 위해 Metal 타일 렌더러로 갈지는 아직 정하지 않았다 (`docs/todo.md`).
