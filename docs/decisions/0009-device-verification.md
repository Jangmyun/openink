---
id: "0009"
title: 실기기 검증과 사용자 데이터 보호
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0009. 화면은 디버그 실행 인자로 재현해 검증하고, 사용자 데이터는 건드리지 않는다

## 결정

- 디버그 빌드는 실행 인자로 화면을 바로 띄운다(`-sampleLibrary`, `-debugOpen`, `-debugUI`, `-debugSelfTest` 등,
  목록은 [docs/development.md](../development.md)). 사람이나 AI가 터치 없이 같은 화면을 재현하고 캡처할 수 있다.
- `-sampleLibrary`는 임시 폴더의 샘플 노트를 쓴다. 실제 노트는 열지 않는다.
- 디버그 동작은 사용자의 노트·설정을 **저장하지 않는다**. 화면용 임시 상태만 바꾼다
  (예: `-debugToolbar`는 그 실행에서만 툴바 위치를 바꾸고 저장하지 않는다).
- 저장·실행 취소처럼 손으로 확인하기 어려운 동작은 `-debugSelfTest`에 임시 저장소를 쓰는 왕복 검사로 추가한다.
- 모든 디버그 코드는 `#if DEBUG` 안에 둔다.

## 결과

새 화면을 만들면 그 화면을 여는 `-debugUI` 값을 추가하는 것을 권장한다. PR 리뷰에서 같은 화면을 바로 볼 수 있다.
