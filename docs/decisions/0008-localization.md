---
id: "0008"
title: 한국어 원문 + String Catalog
status: accepted
date: 2026-12-04
deciders: [Jangmyun]
---

# 0008. UI는 한국어가 원문이고 영어는 String Catalog로 번역한다

## 결정

- 소스 코드의 UI 문자열은 한국어로 쓴다(개발 언어 `ko`).
- 번역은 `App/Localizable.xcstrings` 하나에 둔다. 지금은 영어(`en`).
- `String`으로 전달되는 문자열(UIKit 제목, enum의 `label`, 오류 메시지 등)은 `String(localized:)`로 감싼다.
  SwiftUI의 `Text("…")`, `Label("…")`, `Button("…")` 리터럴은 자동으로 추출된다.
- 사용자 데이터(노트 제목, 폴더 이름, 태그)는 번역하지 않는다.

## 결과

새 문자열을 추가하면 `xcodebuild -exportLocalizations`로 추출되는지 확인하고 카탈로그에 영어를 추가한다
([docs/development.md](../development.md#현지화)).

## 검토한 대안

- 영어 원문: 메인터너와 초기 사용자가 한국어 사용자라 한국어 원문이 검토하기 쉽다.
