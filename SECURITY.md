# Security Policy

## Supported versions

Only the latest release receives fixes.

| Version | Supported |
| --- | --- |
| 1.3.x | yes |
| < 1.3 | no |

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Use GitHub's private reporting (**Security → Report a vulnerability**) on this
repository. Expect an acknowledgement within 7 days.

Useful details: macOS version, app version, whether Telegram or email alerts were
enabled, and the smallest reproduction you have. Never attach real session files,
`plan-usage-history.json`, or a bot token — describe the shape of the data
instead.

## Threat model

The app runs unsandboxed as a menu bar utility, reads two local files read-only,
and holds one optional secret.

In scope:

- reading anything from the session files beyond the `rate_limits` object
- writing provider data, prompts, or paths to disk, logs, or the network
- exposing the Telegram bot token outside the Keychain
- sending alert content that contains usage figures, prompts, or project data
- command or AppleScript injection through user-entered values (recipient,
  bot token, plan label)

Out of scope:

- another local process on the same account reading the same files
- the accuracy of provider-reported percentages
- delivery of alerts while the Mac is asleep, which the app explicitly does not
  promise
