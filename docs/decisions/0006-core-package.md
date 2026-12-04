---
id: "0006"
title: OpenInkCore는 플랫폼 독립
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0006. 플랫폼 독립 로직은 OpenInkCore에 두고 테스트한다

## 결정

- `Packages/OpenInkCore`는 Foundation만 쓴다(UIKit·PencilKit·SwiftUI 금지). macOS에서 `swift test`로 돈다.
- 데이터 모델, 저장, 페이지 배치(`PageLayout`), 도형 인식, 태그 파싱처럼 화면 없이 검증할 수 있는 로직은 Core에 둔다.
- 테스트는 Swift Testing(`@Test`, `#expect`).

## 결과

- 앱 쪽에만 있던 계산을 Core로 옮기는 리팩터링은 환영한다. 테스트를 함께 추가한다.
- 나중의 Mac 앱이나 다른 렌더러도 Core를 그대로 쓴다.
