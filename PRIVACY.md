# Privacy

Ration reads two local files and, unless you switch on an optional alert channel,
talks to nothing.

## What it reads

| Path | Why | What is taken |
| --- | --- | --- |
| `~/.codex/sessions/**/*.jsonl` | Codex subscription limits | Only the last `rate_limits` object: `used_percent`, `window_minutes`, `resets_at`, `plan_type`, credit balance |
| `~/Library/Application Support/Claude/plan-usage-history.json` | Claude subscription limits | Only sample timestamps and the `fh` / `sd` percentages |

Session files also contain prompts, file paths and command output. The widget
never parses, stores, logs or transmits any of it — it scans backwards from the
end of the file for a single line and discards the rest.

No credential file is read. There is no login, no API key, no telemetry, no
analytics, and no crash reporting.

## What it stores

Local `UserDefaults` only:

- display preferences (menu bar source, skin, plan label override)
- alert toggles, the Telegram chat id, the email recipient you typed
- a list of already-delivered alert identifiers, so one reset cannot notify twice

A Telegram bot token, if you configure one, is stored in the macOS Keychain
(`com.jkun.token-usage-widget.telegram`), marked "when unlocked" and never
synchronised to iCloud. It is never written to `UserDefaults`, source, or logs.

## What leaves the machine

Nothing by default. Two opt-in channels can send outbound messages:

- **Telegram** — a message to your own bot chat, over HTTPS to `api.telegram.org`.
- **Email** — a message through the account already configured in macOS Mail,
  to the recipient you entered.

Both messages contain only the provider name, the window name and the fact that
it reset. No usage figures, prompts, project names, or file paths.

Both channels require the app to be running when the reset happens. Neither is
enabled unless you turn it on.

## Removing your data

- Preferences: `defaults delete com.jkun.token-usage-widget`
- Telegram token: use **해제** in the Telegram panel, or delete the
  `com.jkun.token-usage-widget.telegram` entry in Keychain Access.
