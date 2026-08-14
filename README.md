<p align="center">
  <img src="docs/assets/ration-icon.png" width="156" alt="Ration app icon">
</p>

<h1 align="center">Ration</h1>

<p align="center">
  <strong>English</strong> · <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <strong>A local-first macOS menu bar and Windows system tray for your Codex and Claude allowance.</strong><br>
  See what is left, when it resets, and nothing more than you need.
</p>

<p align="center">
  <a href="https://github.com/J-KUN-Hub/ration/releases/latest"><img src="https://img.shields.io/github/v/release/J-KUN-Hub/ration?display_name=tag" alt="Latest release"></a>
  <a href="https://github.com/J-KUN-Hub/ration/actions/workflows/build.yml"><img src="https://github.com/J-KUN-Hub/ration/actions/workflows/build.yml/badge.svg" alt="macOS build status"></a>
  <a href="https://github.com/J-KUN-Hub/ration/actions/workflows/windows.yml"><img src="https://github.com/J-KUN-Hub/ration/actions/workflows/windows.yml/badge.svg" alt="Windows build status"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-111827?logo=apple&logoColor=white" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Windows-10%2B_preview-0078D4?logo=windows&logoColor=white" alt="Windows 10 or later preview">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-16a34a" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#download">Download</a> ·
  <a href="Windows/README.md">Windows</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-and-install">Build</a> ·
  <a href="#privacy-by-default">Privacy</a> ·
  <a href="#development">Development</a>
</p>

---

Ration shows the subscription usage windows already reported locally by
**Codex** and **Claude**. It is not a token counter, billing dashboard, or usage
forecast. A ration is a fixed allowance for a fixed period; that is exactly what
a 5-hour, weekly, or provider-defined usage window represents.

Ration has no account system, no analytics, and no provider API keys. It reads
local usage records and stays offline unless you explicitly enable Telegram or
Mail alerts on macOS.

> Ration is an independent open-source project and is not affiliated with
> OpenAI or Anthropic.

## Download

The current stable GitHub Release is **macOS-only**. Get it from
[GitHub Releases](https://github.com/J-KUN-Hub/ration/releases/latest) and download
`Ration-1.3.1-macOS-arm64.zip`.

1. Unzip the archive and move `Ration.app` to `/Applications`.
2. On first launch, Control-click `Ration.app` in Finder and choose **Open**.
3. If macOS still blocks it, open **System Settings → Privacy & Security** and
   choose **Open Anyway** only after confirming that you downloaded it from
   this repository.
4. Look for the Ration gauge in the menu bar; the app intentionally has no Dock
   icon.

> **Signing notice:** the downloadable v1.3.1 build is for Apple silicon
> (`arm64`), uses an ad-hoc signature, and is not Apple-notarized because this
> project does not currently have a Developer ID Application certificate.
> Gatekeeper will therefore warn on first launch. If you prefer not to override
> Gatekeeper, build Ration from source below. Intel Mac users must also build
> from source.

### Windows 0.2.0 preview

Download `Ration-win-x64.zip` or `Ration-win-arm64.zip` from the separate
[Windows 0.2.0 Preview](https://github.com/J-KUN-Hub/ration/releases/tag/windows-v0.2.0-preview)
prerelease. The native .NET 8/WPF tray app includes the core usage display,
honest Claude reset-confirmation state, automatic refresh, settings, startup,
themes, local `0%` exhaustion/reset alerts, a resizable full window, taskbar
percentage/progress, and an optional top-right mini window.

> **Windows runtime not verified:** these self-contained archives were
> cross-built and structurally validated on macOS, but the app has not been
> launched on a physical or virtual Windows machine. The executables are also
> unsigned, so SmartScreen may warn. Treat this as an early preview and report
> Windows-specific problems.

See the [Windows guide](Windows/README.md) for requirements, data paths, and
installation details.

## Features

| | |
| --- | --- |
| **Your allowance at a glance** | Remaining percentages and reset times live in the menu bar, without a Dock icon or permanent window. |
| **Honest provider data** | Ration renders every window the provider reports instead of inventing fixed limits or showing missing data as `0%`. |
| **One provider or both** | Providers with no local source are hidden automatically. You can also force one to show or hide it completely. |
| **Five visual themes** | ORIGINAL, RELIQUARY, HALO, TERMINAL, and TIDE present the same facts with different visual treatments. |
| **Optional quota alerts** | Receive a local notification, Telegram, or macOS Mail alert when a window reaches `0%` or resets. |
| **Local-first and lightweight** | The app refreshes every 15 seconds; unchanged files are not parsed again. There are no third-party Swift dependencies. |

## What you see

- Gauges show what is **left** and drain from left to right.
- Every window includes a percentage and a word (`여유`, `주의`, or `부족`), so
  state is never communicated by colour alone.
- `약` marks a reset time estimated from local history rather than reported by
  the provider.
- `오래됨` means the source has not changed for more than 15 minutes. Codex data
  normally changes only while Codex is being used.
- Missing or invalid values appear as `—`, never as a misleading zero.

The menu bar stays compact when only one provider is active. When both are
visible, `Cx` and `Cl` identify each provider without expanding the status item
into a dashboard.

## Provider visibility

| Setting | Behaviour |
| --- | --- |
| `자동` | Show the provider when its local usage source exists. This is the default. |
| `항상 표시` | Keep it visible even before usage data appears. |
| `숨김` | Never display the provider and never send its alerts. |

Visibility can be changed from the provider menu in the popover or from
Settings.

## Themes

Every theme displays the same provider windows, plan information, remaining
percentage, reset state, and freshness. Themes change presentation, not facts.

| Theme | Character |
| --- | --- |
| **ORIGINAL** | Clean, compact, and close to the native macOS visual language. |
| **RELIQUARY** | Ornamental framing with a warm, high-contrast treatment. |
| **HALO** | Atmospheric rings and soft light around the quota state. |
| **TERMINAL** | Dense monospace styling inspired by command-line tools. |
| **TIDE** | A cooler, fluid presentation with calmer spacing and colour. |

### Theme gallery

<table>
  <tr>
    <td align="center" width="50%">
      <strong>ORIGINAL</strong><br><br>
      <img src="docs/theme-original.png" alt="Ration ORIGINAL theme with Codex weekly and Claude five-hour and weekly gauges" width="320">
    </td>
    <td align="center" width="50%">
      <strong>RELIQUARY</strong><br><br>
      <img src="docs/theme-reliquary.png" alt="Ration RELIQUARY theme with brass-framed circular gauges" width="320">
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <strong>HALO</strong><br><br>
      <img src="docs/theme-halo.png" alt="Ration HALO theme with luminous circular quota rings" width="320">
    </td>
    <td align="center" width="50%">
      <strong>TERMINAL</strong><br><br>
      <img src="docs/theme-terminal.png" alt="Ration TERMINAL theme with monospace command-line gauges" width="320">
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <strong>TIDE</strong><br><br>
      <img src="docs/theme-tide.png" alt="Ration TIDE theme with vertical reservoir gauges" width="320">
    </td>
  </tr>
</table>

## Build and install

### Requirements

- macOS 13 Ventura or later
- Swift 6 toolchain (`swift --version`)
- Xcode Command Line Tools
- Codex and/or Claude local usage data on the same macOS account

### From source

```sh
git clone https://github.com/J-KUN-Hub/ration.git
cd ration

./Scripts/build-app.sh
ditto .build/Ration.app /Applications/Ration.app
open /Applications/Ration.app
```

The build script compiles a release binary, generates the icon when necessary,
creates `.build/Ration.app`, applies a code signature, and verifies the bundle.
It uses an ad-hoc signature by default. Public binary distribution still requires
a Developer ID signature and Apple notarization.

Ration is an `LSUIElement` app. It intentionally has no Dock icon or application
menu; after launch, look for its gauge in the macOS menu bar. Quit with `종료` in
the popover.

Run the app bundle rather than `swift run`. Notifications and start-at-login
need a stable bundle identifier and do not work correctly from an unbundled
executable.

### Start at login

Open Settings inside Ration and enable start at login. The switch reflects the
actual macOS login-item state through `SMAppService`; it is not a cached
preference.

## Local data sources

Ration reads only the quota records needed to draw the interface.

| Provider | Local source | Behaviour |
| --- | --- | --- |
| **Codex** | `~/.codex/sessions/**/*.jsonl` | Finds the newest rollout containing `rate_limits` and scans backwards from EOF. Window labels come from each record's own `window_minutes`. |
| **Claude** | `~/Library/Application Support/Claude/plan-usage-history.json` | Reads the local plan history. Because the file has no reset timestamp, reset times are clearly marked as estimates when they can be derived safely. |

Values outside `0...100%` and reset timestamps that are implausibly old or far
in the future are rejected. A missing source, an idle provider, and malformed
data are treated as different states.

## Alerts

Alerts are keyed by provider, window length, alert kind, and reset cycle rather
than display text, so a renamed window does not silently lose its notification.
Each `0%` exhaustion and reset alert is delivered at most once per enabled
channel.

| Channel | Notes |
| --- | --- |
| **Local notification** | Scheduled with macOS. Ration reports denied notification permission instead of pretending alerts are active. |
| **Telegram** | Paste a BotFather token, send `/start` to the bot, then choose `연결`. The token is stored only in Keychain; `해제` removes it. |
| **Mail** | Sends through the account already configured in macOS Mail. There is no pre-filled recipient. |

Telegram and Mail delivery require Ration to be running. A sleeping or powered-
off Mac cannot be woken by the app. Local reset notifications remain scheduled
with macOS, but an immediate `0%` alert is scheduled only after Ration observes
the exhausted window. If Ration is quit, asleep, or the Mac is off before that
observation, no alert can be generated.

## Privacy by default

Ration does not include analytics, telemetry, advertising, cloud sync, or an
account system.

- Provider files are opened read-only.
- Prompts and conversation content are not collected or transmitted.
- Preferences are stored in `UserDefaults`.
- An optional Telegram token is stored in macOS Keychain.
- Network communication happens only for an alert channel you enable.
- Mail is sent through your existing local macOS Mail configuration.

Read the complete [Privacy Policy](PRIVACY.md) and
[Security Policy](SECURITY.md).

## Deliberate non-features

Ration intentionally does **not**:

- estimate burn rate or predict when you will run out;
- count tokens or calculate API cost;
- invent a percentage for tools that do not expose a total quota;
- upload local provider records to a service;
- promise remote alert delivery while the Mac is asleep.

The goal is a small, trustworthy view of facts already available on your Mac.

## Development

```sh
swift build
swift test
swift build -c release
./Scripts/build-app.sh
```

Generate the app icon independently with:

```sh
swift Scripts/make-icon.swift
```

Each icon size is drawn directly rather than downscaled from a single master, so
the dual gauges and `R` remain legible at 16px.

### Project layout

| Target or path | Responsibility |
| --- | --- |
| `Sources/RationCore` | Parsing, validation, formatting, reset estimation, alert scheduling, and other testable logic. |
| `Sources/Ration` | SwiftUI/AppKit menu-bar shell and system integrations. |
| `Tests/RationCoreTests` | Unit and pixel-level gauge coverage. |
| `Scripts/build-app.sh` | Release build, bundle assembly, icon inclusion, signing, and verification. |
| `Scripts/make-icon.swift` | Procedural multi-resolution app-icon renderer. |
| [`Windows/`](Windows/README.md) | Native .NET 8/WPF system-tray preview, including its Core and App projects. |
| `Windows/build.ps1` | Self-contained Windows x64/Arm64 publishing, ZIP creation, and SHA-256 output. |

Contributions and reproducible bug reports are welcome. For security issues,
follow [SECURITY.md](SECURITY.md) instead of opening a public issue.

## License

Ration is available under the [MIT License](LICENSE).
