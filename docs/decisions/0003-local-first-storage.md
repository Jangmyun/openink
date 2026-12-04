---
id: "0003"
title: 로컬 우선 저장 형식
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0003. 노트는 기기 안의 폴더 하나로 저장한다 (로컬 우선)

## 결정

- 위치: 앱 Documents의 `Notes/`. 노트 하나는 `<UUID>.oink` 폴더 하나다.
  - `meta.json`: 목록·검색에 필요한 가벼운 정보 (`formatVersion` 포함)
  - `note.json`: 블록 트리 전체
  - `thumbnail.png`: 목록 썸네일
  - 첨부(PDF, 사진)는 같은 폴더의 파일, 블록은 파일 이름만 가리킨다.
- 폴더 구조는 `Notes/folders.json`, 삭제한 노트는 `Notes/Trash/` (30일 보관, `deleted-at`).
- 서버는 없다. 동기화는 iCloud로 하고, 충돌 해결은 CRDT(y-octo) 도입을 검토 중이다 (결정 전).

## 결과

- **하위 호환:** 새 필드는 모두 `decodeIfPresent`로 읽어 예전 노트가 열려야 한다.
  형식을 깨는 변경은 `formatVersion`을 올리고 이전 버전을 변환하는 코드와 테스트가 있어야 한다.
- 저장은 메인 스레드를 막지 않는다(백그라운드 태스크에서 순서대로 쓴다).
