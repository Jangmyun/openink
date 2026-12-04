---
id: "0005"
title: 플랫폼과 빌드 도구
status: accepted
date: 2026-12-03
deciders: [Jangmyun]
---

# 0005. iPadOS 26+, Swift 6, XcodeGen, 서드파티 의존성 없음

## 결정

- 대상: iPadOS 26 이상, iPad 전용. Swift 6 언어 모드(엄격 동시성).
- UI는 SwiftUI, 캔버스·제스처처럼 세밀한 부분은 UIKit.
- Xcode 프로젝트는 `project.yml`에서 XcodeGen으로 만든다. `*.xcodeproj`는 커밋하지 않는다.
- 서드파티 패키지는 쓰지 않는다. 필요하면 새 결정 기록으로 제안한다.
- 서명 팀 ID 같은 개인 설정은 저장소에 넣지 않고 빌드 인자(`DEVELOPMENT_TEAM=...`)로 넘긴다.
