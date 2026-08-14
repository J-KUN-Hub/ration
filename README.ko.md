<p align="center">
  <img src="docs/assets/ration-icon.png" width="156" alt="Ration 앱 아이콘">
</p>

<h1 align="center">Ration</h1>

<p align="center">
  <a href="README.md">English</a> · <strong>한국어</strong>
</p>

<p align="center">
  <strong>Codex와 Claude 사용 가능량을 보여주는 로컬 우선 macOS 메뉴 막대·Windows 시스템 트레이 앱.</strong><br>
  얼마나 남았고 언제 초기화되는지, 필요한 정보만 확인하세요.
</p>

<p align="center">
  <a href="https://github.com/J-KUN-Hub/ration/releases/latest"><img src="https://img.shields.io/github/v/release/J-KUN-Hub/ration?display_name=tag" alt="최신 릴리스"></a>
  <a href="https://github.com/J-KUN-Hub/ration/actions/workflows/build.yml"><img src="https://github.com/J-KUN-Hub/ration/actions/workflows/build.yml/badge.svg" alt="macOS 빌드 상태"></a>
  <a href="https://github.com/J-KUN-Hub/ration/actions/workflows/windows.yml"><img src="https://github.com/J-KUN-Hub/ration/actions/workflows/windows.yml/badge.svg" alt="Windows 빌드 상태"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-111827?logo=apple&logoColor=white" alt="macOS 13 이상">
  <img src="https://img.shields.io/badge/Windows-10%2B_preview-0078D4?logo=windows&logoColor=white" alt="Windows 10 이상 프리뷰">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-16a34a" alt="MIT 라이선스"></a>
</p>

<p align="center">
  <a href="#다운로드">다운로드</a> ·
  <a href="Windows/README.ko.md">Windows</a> ·
  <a href="#주요-기능">주요 기능</a> ·
  <a href="#빌드와-설치">빌드</a> ·
  <a href="#개인정보-보호가-기본">개인정보 보호</a> ·
  <a href="#개발">개발</a>
</p>

---

Ration은 **Codex**와 **Claude**가 로컬에 이미 기록한 구독 사용량 윈도우를
표시합니다. 토큰 카운터나 결제 대시보드, 사용량 예측 도구가 아닙니다.
Ration이라는 이름은 일정 기간에 정해진 몫을 뜻하며, 5시간·주간 또는
공급자가 정의한 사용량 윈도우가 바로 그 의미에 해당합니다.

Ration에는 계정 시스템, 분석 도구, 공급자 API 키가 없습니다. 로컬 사용량
기록을 읽으며, macOS에서 사용자가 Telegram 또는 Mail 알림을 직접 활성화하지
않는 한 오프라인으로 동작합니다.

> Ration은 독립적인 오픈 소스 프로젝트이며 OpenAI 또는 Anthropic과 제휴하거나
> 이들의 공식 지원을 받는 제품이 아닙니다.

## 다운로드

현재 안정 GitHub Release는 **macOS 전용**입니다.
[GitHub Releases](https://github.com/J-KUN-Hub/ration/releases/latest)에서
`Ration-1.3.1-macOS-arm64.zip`을 다운로드하세요.

1. 압축을 풀고 `Ration.app`을 `/Applications`로 옮깁니다.
2. 최초 실행 시 Finder에서 `Ration.app`을 Control-클릭한 뒤 **열기**를 선택합니다.
3. macOS가 계속 차단한다면 이 저장소에서 받은 파일이 맞는지 확인한 후
   **시스템 설정 → 개인정보 보호 및 보안 → 확인 없이 열기**를 선택합니다.
4. Ration은 의도적으로 Dock 아이콘이 없으므로 메뉴 막대에서 게이지를 찾으세요.

> **서명 안내:** 다운로드 가능한 v1.3.1 앱은 Apple Silicon(`arm64`)용이며
> 임시(ad-hoc) 서명을 사용합니다. 현재 프로젝트에 Developer ID Application
> 인증서가 없어 Apple 공증을 받지 못했으므로 최초 실행 시 Gatekeeper 경고가
> 표시됩니다. Gatekeeper 예외를 허용하고 싶지 않다면 아래 절차로 직접 빌드하세요.
> Intel Mac 사용자도 소스에서 직접 빌드해야 합니다.

### Windows 0.2.0 프리뷰

별도
[Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview)
사전 릴리스에서 `Ration-win-x64.zip` 또는 `Ration-win-arm64.zip`을 다운로드할 수
있습니다. 네이티브 .NET 8/WPF 시스템 트레이 앱으로 핵심 사용량 표시, 정직한
Claude 초기화 확인 대기, 15초 자동 갱신, 설정, 자동 실행, 테마, `0%` 소진·초기화
로컬 알림, 크기 조절 전체 창, 작업표시줄 사용량, 선택형 우측 상단 미니창을 포함합니다.

> **Windows 실기 실행 미검증:** self-contained 압축 파일은 macOS에서 교차 빌드하고
> 구조적으로 검증했지만 실제 또는 가상 Windows 환경에서 앱을 실행하지 못했습니다.
> 실행 파일도 서명되지 않아 SmartScreen 경고가 나타날 수 있습니다. 초기 프리뷰로
> 사용하고 Windows 전용 문제를 발견하면 알려주세요.

요구 사항, 데이터 경로, 설치 방법은
[Windows 안내](Windows/README.ko.md)를 참고하세요.

## 주요 기능

| | |
| --- | --- |
| **한눈에 보는 사용 가능량** | Dock 아이콘이나 상시 창 없이 메뉴 막대에서 남은 비율과 초기화 시각을 확인합니다. |
| **정직한 공급자 데이터** | 고정 한도를 임의로 만들거나 없는 값을 `0%`로 표시하지 않고, 공급자가 보고한 모든 윈도우를 그대로 표현합니다. |
| **한 공급자 또는 둘 다** | 로컬 데이터 소스가 없는 공급자는 자동으로 숨깁니다. 필요하면 항상 표시하거나 완전히 숨길 수 있습니다. |
| **다섯 가지 시각 테마** | ORIGINAL, RELIQUARY, HALO, TERMINAL, TIDE가 같은 정보를 서로 다른 모습으로 보여줍니다. |
| **선택형 한도 알림** | 사용량이 `0%`가 되거나 초기화될 때 로컬 알림, Telegram, macOS Mail을 받을 수 있습니다. |
| **로컬 우선·경량 동작** | 15초마다 갱신하고 변경되지 않은 파일은 다시 파싱하지 않습니다. 외부 Swift 패키지 의존성이 없습니다. |

## 화면 읽는 법

- 게이지는 **남은 양**을 나타내며 왼쪽에서 오른쪽으로 줄어듭니다.
- 모든 윈도우에 비율과 상태 단어(`여유`, `주의`, `부족`)를 함께 표시하므로
  색상만으로 상태를 구분하지 않습니다.
- `약`은 공급자가 알려준 시각이 아니라 로컬 이력으로 추정한 초기화 시각입니다.
- `오래됨`은 소스가 15분 넘게 바뀌지 않았다는 뜻입니다. Codex 데이터는
  일반적으로 Codex를 실제로 사용하는 동안에만 변경됩니다.
- 없거나 유효하지 않은 값은 오해를 부르는 0 대신 `—`로 표시합니다.

한 공급자만 활성화되면 메뉴 막대를 작게 유지합니다. 둘 다 보일 때는 상태 항목을
대시보드처럼 길게 늘이지 않고 `Cx`와 `Cl`로 공급자를 구분합니다.

## 공급자 표시 설정

| 설정 | 동작 |
| --- | --- |
| `자동` | 로컬 사용량 소스가 존재할 때 공급자를 표시합니다. 기본 설정입니다. |
| `항상 표시` | 사용량 데이터가 나타나기 전에도 공급자를 계속 표시합니다. |
| `숨김` | 해당 공급자를 표시하지 않고 알림도 보내지 않습니다. |

팝오버의 공급자 메뉴 또는 설정에서 표시 방식을 변경할 수 있습니다.

## 테마

모든 테마는 같은 공급자 윈도우, 플랜 정보, 남은 비율, 초기화 상태, 데이터 최신
여부를 표시합니다. 테마는 표현만 바꾸며 사실은 바꾸지 않습니다.

| 테마 | 특징 |
| --- | --- |
| **ORIGINAL** | 깔끔하고 간결하며 macOS 기본 시각 언어에 가까운 구성입니다. |
| **RELIQUARY** | 따뜻하고 대비가 강한 장식형 프레임을 사용합니다. |
| **HALO** | 사용량 상태 주위에 분위기 있는 링과 부드러운 빛을 표현합니다. |
| **TERMINAL** | 명령줄 도구에서 영감을 받은 밀도 높은 고정폭 스타일입니다. |
| **TIDE** | 차분한 간격과 색을 사용한 시원하고 유동적인 구성입니다. |

### 테마 갤러리

<table>
  <tr>
    <td align="center" width="50%">
      <strong>ORIGINAL</strong><br><br>
      <img src="docs/theme-original.png" alt="Codex 주간 한도와 Claude 5시간·주간 한도를 표시하는 Ration ORIGINAL 테마" width="320">
    </td>
    <td align="center" width="50%">
      <strong>RELIQUARY</strong><br><br>
      <img src="docs/theme-reliquary.png" alt="황동 프레임 원형 게이지를 사용하는 Ration RELIQUARY 테마" width="320">
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <strong>HALO</strong><br><br>
      <img src="docs/theme-halo.png" alt="빛나는 원형 한도 링을 사용하는 Ration HALO 테마" width="320">
    </td>
    <td align="center" width="50%">
      <strong>TERMINAL</strong><br><br>
      <img src="docs/theme-terminal.png" alt="고정폭 명령줄 게이지를 사용하는 Ration TERMINAL 테마" width="320">
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <strong>TIDE</strong><br><br>
      <img src="docs/theme-tide.png" alt="세로형 저장량 게이지를 사용하는 Ration TIDE 테마" width="320">
    </td>
  </tr>
</table>

## 빌드와 설치

### 요구 사항

- macOS 13 Ventura 이상
- Swift 6 도구 모음(`swift --version`)
- Xcode Command Line Tools
- 같은 macOS 계정에 저장된 Codex 또는 Claude 로컬 사용량 데이터

### 소스에서 빌드

```sh
git clone https://github.com/J-KUN-Hub/ration.git
cd ration

./Scripts/build-app.sh
ditto .build/Ration.app /Applications/Ration.app
open /Applications/Ration.app
```

빌드 스크립트는 릴리스 바이너리를 컴파일하고, 필요한 경우 아이콘을 생성하며,
`.build/Ration.app` 번들을 만든 뒤 코드 서명을 적용하고 검증합니다. 기본적으로
임시 서명을 사용합니다. 공용 바이너리를 정상적으로 배포하려면 Developer ID
서명과 Apple 공증이 별도로 필요합니다.

Ration은 `LSUIElement` 앱입니다. 의도적으로 Dock 아이콘과 일반 앱 메뉴가 없습니다.
실행 후 macOS 메뉴 막대에서 게이지를 확인하세요. 종료하려면 팝오버에서 `종료`를
선택합니다.

`swift run` 대신 앱 번들을 실행해야 합니다. 알림과 로그인 시 자동 실행 기능에는
안정적인 번들 식별자가 필요하므로 번들 밖의 실행 파일에서는 제대로 동작하지 않습니다.

### 로그인 시 자동 실행

Ration 설정을 열고 로그인 시 자동 실행을 활성화하세요. 스위치는 캐시된 설정값이
아니라 `SMAppService`를 통해 실제 macOS 로그인 항목 상태를 반영합니다.

## 로컬 데이터 소스

Ration은 화면을 그리는 데 필요한 한도 기록만 읽습니다.

| 공급자 | 로컬 소스 | 동작 |
| --- | --- | --- |
| **Codex** | `~/.codex/sessions/**/*.jsonl` | `rate_limits`가 포함된 최신 rollout을 찾고 파일 끝에서부터 역방향으로 탐색합니다. 윈도우 라벨은 각 기록의 `window_minutes`에서 가져옵니다. |
| **Claude** | `~/Library/Application Support/Claude/plan-usage-history.json` | 로컬 플랜 이력을 읽습니다. 파일에 초기화 타임스탬프가 없으므로 안전하게 계산할 수 있는 경우에만 추정값임을 명확히 표시합니다. |

`0...100%` 범위를 벗어난 값과 지나치게 오래됐거나 먼 미래인 초기화 타임스탬프는
거부합니다. 소스가 없음, 공급자가 유휴 상태임, 데이터가 손상됨을 서로 다른 상태로
처리합니다.

## 알림

알림은 화면에 표시되는 문구가 아니라 공급자, 윈도우 길이, 알림 종류와 초기화 주기를
기준으로 식별합니다. 따라서 윈도우 이름이 바뀌어도 알림이 조용히 사라지지 않으며,
각 `0%` 소진·초기화 알림은 활성화된 채널마다 최대 한 번만 전송됩니다.

| 채널 | 설명 |
| --- | --- |
| **로컬 알림** | macOS에 예약합니다. 알림 권한이 거부되면 활성화된 것처럼 보이지 않고 거부 상태를 알려줍니다. |
| **Telegram** | BotFather 토큰을 붙여넣고 봇에 `/start`를 보낸 다음 `연결`을 선택합니다. 토큰은 Keychain에만 저장되며 `해제`하면 삭제됩니다. |
| **Mail** | macOS Mail에 이미 설정된 계정으로 전송합니다. 받는 사람 기본값을 미리 넣지 않습니다. |

Telegram과 Mail 전송에는 Ration이 실행 중이어야 합니다. 앱이 잠든 Mac을 깨울 수는
없습니다. 초기화 로컬 알림은 시스템에 예약할 수 있지만, 즉시 `0%` 알림은 Ration이
소진 상태를 관찰한 뒤에만 예약됩니다. 앱이 종료되었거나 Mac이 잠든·꺼진 상태에서는
새 알림을 만들 수 없습니다.

## 개인정보 보호가 기본

Ration에는 분석, 텔레메트리, 광고, 클라우드 동기화 또는 계정 시스템이 없습니다.

- 공급자 파일은 읽기 전용으로 엽니다.
- 프롬프트와 대화 내용은 수집하거나 전송하지 않습니다.
- 환경설정은 `UserDefaults`에 저장합니다.
- 선택적으로 입력한 Telegram 토큰은 macOS Keychain에 저장합니다.
- 사용자가 활성화한 알림 채널에서만 네트워크 통신이 발생합니다.
- Mail은 기존 로컬 macOS Mail 설정을 통해 전송합니다.

전체 내용은 [개인정보 처리방침](PRIVACY.md)과 [보안 정책](SECURITY.md)을 확인하세요.

## 의도적으로 제공하지 않는 기능

Ration은 의도적으로 다음 기능을 **제공하지 않습니다**.

- 소진 속도를 계산하거나 언제 한도를 다 쓸지 예측
- 토큰 수 또는 API 비용 계산
- 총한도를 공개하지 않는 도구의 비율을 임의로 생성
- 로컬 공급자 기록을 외부 서비스로 업로드
- Mac이 잠든 동안 원격 알림 전달을 보장

목표는 Mac에 이미 존재하는 사실을 작고 신뢰할 수 있는 화면으로 보여주는 것입니다.

## 개발

```sh
swift build
swift test
swift build -c release
./Scripts/build-app.sh
```

앱 아이콘만 다시 생성하려면 다음 명령을 사용합니다.

```sh
swift Scripts/make-icon.swift
```

하나의 1024px 원본을 축소하지 않고 각 아이콘 크기를 직접 그리므로, 16px에서도 이중
게이지와 `R`을 알아볼 수 있습니다.

### 프로젝트 구조

| 타깃 또는 경로 | 역할 |
| --- | --- |
| `Sources/RationCore` | 파싱, 검증, 포맷팅, 초기화 추정, 알림 예약 및 기타 테스트 가능한 로직입니다. |
| `Sources/Ration` | SwiftUI/AppKit 메뉴 막대 셸과 시스템 통합 기능입니다. |
| `Tests/RationCoreTests` | 단위 테스트와 픽셀 단위 게이지 테스트입니다. |
| `Scripts/build-app.sh` | 릴리스 빌드, 번들 조립, 아이콘 포함, 서명 및 검증을 담당합니다. |
| `Scripts/make-icon.swift` | 여러 해상도의 앱 아이콘을 절차적으로 렌더링합니다. |
| [`Windows/`](Windows/README.ko.md) | Core·App 프로젝트를 포함한 네이티브 .NET 8/WPF 시스템 트레이 프리뷰입니다. |
| `Windows/build.ps1` | self-contained Windows x64/Arm64 게시, ZIP 생성, SHA-256 출력을 담당합니다. |

기여와 재현 가능한 버그 보고를 환영합니다. 보안 문제는 공개 이슈 대신
[SECURITY.md](SECURITY.md)의 절차를 따라주세요.

## 라이선스

Ration은 [MIT License](LICENSE)로 제공됩니다.
