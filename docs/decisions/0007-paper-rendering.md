---
id: "0007"
title: 종이 렌더링
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0007. 종이 배경은 Metal 셰이더로 그리고, 셰이더는 런타임에 컴파일한다

## 결정

- 종이(색·패턴·페이지·책상색·코넬 템플릿)는 화면 전체를 덮는 Metal fragment 셰이더로 그린다.
  줌·스크롤 중에도 매 프레임 선명하다.
- 셰이더 소스는 Swift 문자열(`PaperShader.swift`)로 두고 앱 실행 중에 컴파일한다.
  빌드에 Metal 툴체인을 요구하지 않기 위해서다.
- Metal을 쓸 수 없으면 Core Graphics(`PaperRenderer`)로 그린다. 썸네일·내보내기도 같은 CPU 렌더러를 쓴다.

## 결과

- `PaperUniforms`의 메모리 배치는 Swift와 Metal 양쪽에서 같아야 한다. 필드를 바꾸면 두 곳을 함께 고친다.
- 새 패턴은 셰이더와 `PaperRenderer` 양쪽에 추가해 화면과 내보내기 결과를 맞춘다.
