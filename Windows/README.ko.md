# Windows용 Ration

[English](README.md) · [한국어](README.ko.md)

Windows용 Ration은 macOS 앱과 같은 역할을 하는 네이티브 알림 영역 앱입니다. PC에 이미 저장된 Codex와 Claude 한도 기록을 읽어 공급자 API 키 없이 남은 사용 가능량, 초기화 추정값, 데이터 최신 여부를 표시합니다.

> **프리뷰 경고:** 서명되지 않은 x64·Arm64 압축 파일을 별도
> [Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview)
> 사전 릴리스로 배포합니다. macOS에서 교차 빌드하고 구조적으로 검증했지만
> **실제 또는 가상 Windows 환경에서 앱을 실행하지 못했습니다.** SmartScreen
> 경고가 나타날 수 있으며 Windows 전용 동작에는 추가 수정이 필요할 수 있습니다.

## 요구 사항

- Windows 10 버전 2004(빌드 19041) 이상 또는 Windows 11
- x64 또는 Arm64
- 소스 빌드 시 .NET SDK 8.0.423
- 같은 Windows 계정에 저장된 Codex 또는 Claude 로컬 사용량 데이터

`build.ps1` 결과물은 self-contained이므로 일반 사용자는 .NET을 별도로 설치할 필요가 없습니다.

## 프리뷰 포함 기능

- 알림 영역 배터리 아이콘과 클릭 팝업
- Codex·Claude 사용량 윈도우, 플랜, 표본 시각, 초기화 시각, 오래됨·오류 상태
- macOS와 동일한 정직한 unknown 처리: Claude 예상 초기화 뒤 오래된 `0%`를 `— · 확인 대기`로 바꾸고 실제 사용률 하락이 기록될 때만 새 윈도우로 확인
- 15초 폴링, 파일 fingerprint 캐시, 절전 복귀·시스템 시간 변경 강제 갱신
- 자동 또는 고정 트레이 공급자, 공급자별 표시 설정, 다섯 가지 테마 팔레트
- 사용량이 `0%`가 되거나 초기화될 때 로컬 balloon 알림
- 크기 조절 전체 창과 작업표시줄 제목·진행 바로 보는 사용 가능량
- 우측 상단에 고정되는 상시 표시 미니창(클릭 또는 트레이 메뉴로 전체 창 복귀)
- 현재 사용자 Run 레지스트리를 이용한 Windows 로그인 시 자동 실행
- `%LOCALAPPDATA%\Ration\settings.json` 로컬 JSON 설정

첫 Windows 프리뷰에는 Telegram과 이메일 전송이 포함되지 않습니다. 두 채널은 macOS 빌드에서 계속 사용할 수 있습니다. Windows 로컬 알림은 Ration이 실행 중일 때만 감지·전송되며, PC가 잠들거나 꺼져 있거나 앱이 종료된 상태에서는 새 알림을 만들 수 없습니다.

## 로컬 데이터 경로

### Codex

먼저 `CODEX_HOME`을 확인합니다. 여러 경로는 `;` 또는 `,`로 구분할 수 있습니다. 별도 설정이 없으면 다음 위치를 확인합니다.

```text
%USERPROFILE%\.codex\sessions
%USERPROFILE%\.codex\archived_sessions
```

최근 `.jsonl` 파일만 대상으로 파일 끝에서부터 최신 `rate_limits` 기록을 찾습니다.

### Claude

Claude가 다른 위치에 설치됐다면 `RATION_CLAUDE_HISTORY`에 정확한 `plan-usage-history.json` 경로를 지정할 수 있습니다. 기본 후보는 다음 순서입니다.

```text
%APPDATA%\Claude\plan-usage-history.json
%APPDATA%\Claude-3p\plan-usage-history.json
%LOCALAPPDATA%\Claude\plan-usage-history.json
%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude\plan-usage-history.json
```

이 파일에는 Claude 초기화 시각이 없습니다. Ration은 로컬 이력에서 윈도우 최초 사용 시각을 충분히 좁힐 수 있을 때만 경계를 추정하고 추정값임을 표시하며, 초기화 이후 비율을 임의로 만들지 않습니다.

## 빌드

저장소 루트의 PowerShell에서 실행합니다.

```powershell
dotnet build .\Windows\Ration.Windows.sln -c Release
.\Windows\build.ps1 -Runtime win-x64
```

Windows on Arm용 빌드:

```powershell
.\Windows\build.ps1 -Runtime win-arm64
```

결과물:

```text
Windows\artifacts\win-x64\Ration-win-x64.zip
Windows\artifacts\win-arm64\Ration-win-arm64.zip
```

소스에서 실행하면서 바로 팝업을 열려면 다음 명령을 사용합니다.

```powershell
dotnet run --project .\Windows\Ration.Windows.App -- --show
```

## 프리뷰 설치

1. [Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview)에서
   PC 아키텍처에 맞는 파일을 받습니다. 일반적인 PC는 `win-x64`, Windows on Arm은
   `win-arm64`를 사용합니다. 필요하면 `build.ps1`로 직접 만들 수도 있습니다.
2. 함께 제공되는 `SHA256SUMS.txt`로 압축 파일을 검증합니다.
3. `%LOCALAPPDATA%\Programs\Ration`처럼 위치가 바뀌지 않는 폴더에 압축을 풉니다.
4. `Ration.exe`를 실행하고 알림 영역의 배터리 아이콘을 클릭합니다.
5. 필요하면 팝업에서 **Windows 로그인 시 자동 실행**을 켭니다.

프리뷰 실행 파일은 코드 서명되지 않았습니다. 서명된 릴리스가 나오기 전에는 Windows SmartScreen이 경고할 수 있습니다. 허용하기 전에 이 저장소에서 만든 파일인지 확인하세요.

## 프로젝트 구조

| 경로 | 역할 |
| --- | --- |
| `Ration.Windows.Core` | 플랫폼 중립 모델, 검증, 파싱, 초기화 추정, 알림, 경로 탐색 |
| `Ration.Windows.App` | WPF 팝업, NotifyIcon 트레이, 설정, 갱신 수명주기, 자동 실행, 로컬 알림 |
| `Ration.Windows.sln` | 저장소 `global.json`로 SDK를 고정한 Windows 솔루션 |
| `build.ps1` | self-contained x64/Arm64 게시 및 ZIP 생성 |

## 개인정보 보호

공급자 파일은 읽기 전용으로 엽니다. 업로드하지 않으며 계정, 분석, 텔레메트리, 광고, 클라우드 동기화가 없습니다. Windows 프리뷰는 정상 동작 중 네트워크 요청을 만들지 않습니다.
