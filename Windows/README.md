# Ration for Windows

[English](README.md) · [한국어](README.ko.md)

Ration for Windows is the native notification-area companion to the macOS app. It reads the Codex and Claude quota records already stored on the PC and shows remaining allowance, reset estimates, and freshness without provider API keys.

> **Preview warning:** unsigned x64 and Arm64 archives are published in the
> separate [Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview)
> prerelease. They were cross-built and structurally validated on macOS, but the
> app has **not been launched on a physical or virtual Windows machine**.
> SmartScreen may warn, and Windows-specific behavior may still need fixes.

## Requirements

- Windows 10 version 2004 (build 19041) or later, or Windows 11
- x64 or Arm64
- .NET SDK 8.0.423 to build from source
- Codex and/or Claude local usage data under the same Windows account

The packaged output from `build.ps1` is self-contained and does not require users to install .NET.

## Included in the preview

- Notification-area battery icon and click-to-open popup
- Codex and Claude usage windows, plans, sample age, reset times, and stale/error states
- The same honest unknown state as macOS: after a Claude estimated reset, stale `0%` becomes `— · 확인 대기` until a real counter drop confirms the next window
- 15-second polling, unchanged-file fingerprint caching, and resume/time-change refresh
- Automatic or pinned tray source, per-provider visibility, and five theme palettes
- Local balloon notifications when a window reaches `0%` or resets
- Resizable full window with its percentage in the taskbar title and progress bar
- Optional always-on-top mini window fixed at the top right; click it or use the tray menu to restore the full window
- Start with Windows using the current user's Run registry key
- Local JSON settings under `%LOCALAPPDATA%\Ration\settings.json`

Telegram and email delivery are not included in this first Windows preview. They remain available in the macOS build. Windows local alerts require Ration to be running; a sleeping, powered-off, or exited PC cannot generate a new alert.

## Local data paths

### Codex

Ration checks `CODEX_HOME` first. Multiple values may be separated with `;` or `,`. Without an override it checks:

```text
%USERPROFILE%\.codex\sessions
%USERPROFILE%\.codex\archived_sessions
```

It considers recent `.jsonl` files only and scans backward from the end for the latest `rate_limits` record.

### Claude

Set `RATION_CLAUDE_HISTORY` to an exact `plan-usage-history.json` path when Claude is installed somewhere unusual. Otherwise Ration checks these forms in order:

```text
%APPDATA%\Claude\plan-usage-history.json
%APPDATA%\Claude-3p\plan-usage-history.json
%LOCALAPPDATA%\Claude\plan-usage-history.json
%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude\plan-usage-history.json
```

Claude does not store a reset timestamp in this file. Ration derives a boundary only when local history brackets the first use of a window closely enough, labels it as an estimate, and never fabricates a post-reset percentage.

## Build

From PowerShell at the repository root:

```powershell
dotnet build .\Windows\Ration.Windows.sln -c Release
.\Windows\build.ps1 -Runtime win-x64
```

For Windows on Arm:

```powershell
.\Windows\build.ps1 -Runtime win-arm64
```

Output:

```text
Windows\artifacts\win-x64\Ration-win-x64.zip
Windows\artifacts\win-arm64\Ration-win-arm64.zip
```

To run from source and immediately show the popup:

```powershell
dotnet run --project .\Windows\Ration.Windows.App -- --show
```

## Install the preview

1. Download the matching archive from the
   [Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview):
   use `win-x64` for most PCs or `win-arm64` for Windows on Arm. You can also
   build the archive from source with `build.ps1`.
2. Verify the archive against the included `SHA256SUMS.txt`.
3. Extract the ZIP to a stable directory such as `%LOCALAPPDATA%\Programs\Ration`.
4. Run `Ration.exe`; click its battery icon in the notification area.
5. Enable **Start with Windows** inside the popup if desired.

The preview executable is not code-signed. Windows SmartScreen may warn until a signed release is produced. Verify that the archive came from this repository before allowing it.

## Project layout

| Path | Responsibility |
| --- | --- |
| `Ration.Windows.Core` | Platform-neutral models, validation, parsing, reset estimation, alerts, and path resolution |
| `Ration.Windows.App` | WPF popup, NotifyIcon tray host, settings, refresh lifecycle, startup, and local notifications |
| `Ration.Windows.sln` | Windows solution pinned by the repository `global.json` |
| `build.ps1` | Self-contained x64/Arm64 publish and ZIP creation |

## Privacy

Provider files are opened read-only. Ration does not upload them and has no account, analytics, telemetry, advertising, or cloud sync. The Windows preview makes no network request during normal operation.
