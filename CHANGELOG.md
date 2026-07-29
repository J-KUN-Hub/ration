# Changelog

## 1.3.0

Popover redesign, and support for using only one of the two providers.

### Added

- Per-provider visibility (`자동` / `항상 표시` / `숨김`). A provider whose local
  data source is absent is hidden automatically, so someone who only uses Claude
  no longer carries a permanent "no Codex sessions" error they cannot clear.
- Sources now distinguish "the tool has never run here" from "the tool is here
  but idle". Only the second is reported as a problem.
- A hidden provider is excluded from alerts and from the menu bar source picker,
  and with one provider visible the menu bar drops the provider badge.
- A one-line notice naming anything being hidden, with a link to bring it back.
  Auto-hiding without saying so is how a user concludes the app is broken.
- An explanatory panel when nothing is visible at all, instead of an empty popover.

### Changed

### Changed

- A theme now renders the whole popover. Previously each theme was a decorative
  header stacked on top of one shared list, so switching skin changed nothing
  that mattered and showed the same numbers twice.
- Removed the "AI USAGE / 사용 가능량" banner. It repeated the figures directly
  below it and pushed the real content down.
- One meter per reported window instead of one per provider. Codex currently
  reports a weekly window, Claude reports 5-hour and weekly, so the meter count
  follows the provider rather than a hardcoded assumption.
- Two new themes, five in total: `TERMINAL` (monospaced console block bars) and
  `TIDE` (vertical reservoirs filling from the bottom). Block bars fill from the
  right like every other meter, and unknown data draws dots rather than an empty
  bar, which would read as exhausted.
- Every theme now shows plan, sample age and staleness, window label, remaining
  percent, state word, used percent and reset time. A theme is a change of
  clothes, not of content.
- Themed dark surfaces use an explicitly light-blended accent. `Pressure`
  resolves against the system appearance, so on a light system its text colour
  would have landed on RELIQUARY's near-black card at roughly 2:1.
- Theme raw values are pinned by a test, since they persist in UserDefaults and a
  rename would silently reset the user's chosen skin.

## 1.2.0

Correctness and robustness pass. No new user-facing features.

### Fixed

- Child processes could deadlock permanently: the output pipe was only drained
  after `waitUntilExit()`, so a child filling the ~64 KB pipe buffer blocked
  forever. Both pipes are now drained concurrently, with a terminate/kill
  watchdog.
- Reset alerts were routed by matching a localised window label, so a provider
  renaming or resizing a window silently disabled them. Alerts are now keyed by
  window length, and every window with a known length is covered.
- Alert failures were swallowed. They now retry three times with backoff and
  report the reason in the UI.
- Alert timers were cancelled and rebuilt on every refresh, restarting each
  countdown. They are now re-armed only when the event set actually changes.
- The notification permission result was discarded, so a denied prompt left the
  toggle switched on with nothing scheduled.
- Mail alerts ran a synchronous AppleScript on the main actor, freezing the UI
  while Mail started. Sending now happens out of process.
- Out-of-range provider values were displayed as-is; a negative percentage
  rendered as a full gauge labelled 여유. Invalid values now reject the snapshot.
- Missing data could render as 0% remaining. Unknown is now `nil` end to end and
  displays as `—`.
- The menu bar gauge kept a stale outline colour after a light/dark switch.
- `RELIQUARY` and `HALO` replaced their contents with the theme name for
  VoiceOver, hiding every number. All themes now speak both providers' values.

### Changed

- Renamed from Token Usage Widget to **Ration**. The old name described a token
  counter, which this app deliberately is not. The bundle identifier is
  unchanged, so an existing install keeps its settings, permissions and Keychain
  entry.
- Split into `RationCore` (logic, unit tested) and `Ration` (SwiftUI shell).
  66 tests added.
- Codex reads no longer shell out to `find` + `grep` across the whole session
  tree every 30 seconds. Sessions are enumerated directly and each candidate is
  read backwards from EOF, with an mtime cache that skips unchanged files. Poll
  interval is 60 s.
- All fonts are relative to a text style and gauges use `@ScaledMetric`, so the
  widget follows the system text size.
- Waking from sleep, a clock change or a time-zone change forces a re-read and
  re-arms every alert.
- The menu bar always names the provider it is tracking, including in auto mode.
- Telegram tokens are stored with an explicit "when unlocked", non-syncing
  Keychain attribute, and can be disconnected from the UI.
- Mail values are passed as process arguments instead of being interpolated into
  AppleScript source.
- The email recipient has no default. It used to ship with a personal address.
- Added `LICENSE`, `PRIVACY.md`, `SECURITY.md` and a `.gitignore` that also
  blocks provider data files. CI now runs tests, a strict-concurrency build, app
  packaging, and a secret scan.

## 1.1.0

Released as Token Usage Widget. Menu bar widget with Codex and Claude usage,
three themes, plan selection, local notifications, and optional Telegram and
email reset alerts.
