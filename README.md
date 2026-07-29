# Ration

macOS menu-bar app showing how much Codex and Claude subscription quota you have
left. Reads two local files, keeps no credentials, and sends nothing unless you
switch on an optional alert channel.

Requires macOS 13 or later.

A ration is a fixed allowance for a fixed period. That is exactly what a 5-hour
or weekly usage window is, and it is deliberately not a token counter: token and
API cost accounting is a different question that this app stays out of.

## Build and install

```sh
swift build -c release
swift test
./Scripts/build-app.sh
cp -R .build/Ration.app /Applications/
open /Applications/Ration.app
```

There is no Dock icon and no application menu: this is an `LSUIElement` app, so it
lives entirely in the menu bar. Quit from the 종료 button in the popover.

Use the app bundle rather than `swift run`. Notifications and start-at-login both
need a bundle identifier and silently do nothing without one.

The icon is generated, not hand-drawn:

```sh
swift Scripts/make-icon.swift    # writes Resources/Ration.icns
```

Each size is drawn at its own resolution rather than downscaled from one master,
so the 16pt icon stays legible instead of turning into grey mush.

## Layout

| Target | Contains |
| --- | --- |
| `RationCore` | Parsing, validation, reset estimation, alert scheduling. Unit tested. |
| `Ration` | SwiftUI menu-bar shell. No logic. |

## Data sources

- **Codex** — `~/.codex/sessions/**/*.jsonl`. The newest rollout holding a
  `rate_limits` object is read backwards from EOF, so a 70 MB session file costs
  a few kilobytes of I/O. Windows are labelled from their own `window_minutes`;
  nothing assumes a 5-hour or weekly window exists, because OpenAI has changed
  them before.
- **Claude** — `~/Library/Application Support/Claude/plan-usage-history.json`,
  which the desktop app appends to every ~5 minutes. Chosen over the statusLine
  hook, which only renders in the terminal TUI.

Both files are polled once a minute, but a poll that finds an unchanged
modification time does no parsing at all.

Values outside 0-100%, and reset times that are long past or absurdly far out,
are rejected rather than displayed. When a provider cannot be read the widget
shows `—`, never `0%`.

## If you only use one of them

Plenty of people use Codex or Claude Code but not both. A provider whose local
data source does not exist on the machine is not shown at all, and with a single
provider on screen the menu bar drops the `Cx` / `Cl` badge.

"Not installed" and "installed but idle" are treated as different facts. The
second one is worth reporting; the first one is not, and used to sit in the
popover as an error line that could never be cleared.

Per-provider visibility is in the provider menu at the bottom of the popover, or
in Settings:

| Setting | Behaviour |
| --- | --- |
| 자동 | Show when local usage data exists. The default. |
| 항상 표시 | Show even with no data yet. Useful right after installing a tool. |
| 숨김 | Never show, and never alert. |

## Reading the display

- Gauges show what is **left**, and drain left to right.
- Every window carries a number and a word (`여유` / `주의` / `부족`), so state is
  never conveyed by colour alone.
- `약` in front of a reset time means the time was derived from local history
  rather than reported by the provider. Only Claude times are estimates; Claude's
  history carries no reset timestamp.
- `오래됨` means the source file has not been updated in more than 15 minutes.
  Codex data only refreshes when you actually use Codex.

## Alerts

Reset alerts are keyed by window length, not by label, so a provider renaming or
resizing a window cannot silently disable them. Each reset notifies once per
channel; a ledger of delivered alerts survives relaunch.

- **Local notifications** — toggle 한도 초기화 알림. Needs notification permission;
  if permission is denied the widget says so instead of pretending.
- **Telegram** — paste a BotFather token, send `/start` to your bot, then 연결.
  The token goes to the Keychain only. 해제 removes it.
- **Email** — sends through the account already configured in macOS Mail. You
  must enter the recipient; there is no default.

Telegram and email fire from an in-process timer, so they only work while the
widget is running. A sleeping Mac delivers nothing. Local notifications stay
scheduled with the system but still cannot wake a sleeping Mac.

## Privacy and security

See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md). Short version: the
widget reads one line out of your session files and ignores everything else in
them.

## License

MIT. See [LICENSE](LICENSE).
