# Changelog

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
