# Claude Code Usage Menu Bar

Small macOS menu-bar utility that shows live Claude Code usage limits and reset
timing next to the clock. It is a port of the Codex usage menu bar, rebuilt for
Claude Code.

<p align="left">
  <img src="docs/widget-percentage.png" alt="Percentage display" height="43">
  &nbsp;&nbsp;
  <img src="docs/widget-battery.png" alt="Battery display with countdown" height="43">
</p>

The app reads your Claude Code login from the macOS keychain item
`Claude Code-credentials` (the same one the Claude Code CLI uses), refreshes the
OAuth access token when needed, and calls Anthropic's `/api/oauth/usage`
endpoint — the same source that powers the `/usage` command inside Claude Code.

It surfaces:

- The **5-hour session** window (used / left, reset time).
- The **7-day weekly** window (used / left, reset date).
- The **weekly Opus** window when your plan exposes one (Max plans).
- Your plan (Pro / Max) and last-updated time.

No Python runtime and no network credentials of your own are required — it
reuses the existing Claude Code login.

Click the menu-bar item to choose:

- Percentage or battery display.
- Percentage left or percentage used (default: percentage left).
- Which window the menu-bar number tracks: **Session (5h)** or **Weekly (7d)**.
- Reset clock time or a live countdown to reset, or **Hide Time** for a compact
  icon-and-battery item (percentage mode shows just the percentage). The
  countdown and reset time stay in the dropdown.
- Refresh interval: 30 seconds, 1 minute, 3 minutes, or 5 minutes.
- Launch at Login, backed by `SMAppService`.
- **Check for Updates…** — see [Updating](#updating).

### On-pace marker

With **Show Battery** + **Show % Left**, a slim vertical line inside the battery
shows how much quota would remain if usage were spread evenly across the window:

`on-pace % left = (time until reset / window length) × 100`

If the battery fill ends to the right of the line, you have more left than an
even pace predicts. The usage API reports when a window resets but not when it
started, so the window length is the fixed 5 hours (Session) or 7 days (Weekly).
The line is hidden while there is no active window.

The line and the percentage follow the same contrast rule: dark over the empty
part of the battery, a cutout over the fill, so both stay visible in light and
dark menu bars. Where the line passes beneath the percentage it softens to 55%.

## Requirements

- macOS 13 (Ventura) or newer.
- Claude Code CLI installed and signed in (`claude` — so the keychain item
  exists).

## Build & Run

```sh
./scripts/build.sh
open ".build/release/Claude Code Usage Menu Bar.app"
```

The build script produces a universal Apple Silicon/Intel `.app` bundle and
signs it with your code-signing identity if you have one (ad-hoc otherwise).
This local build is not notarized.

### Keychain access (no password prompts)

The app never touches the keychain directly. It reads and writes
`Claude Code-credentials` through `/usr/bin/security` — the same tool, and the
same commands, Claude Code itself uses. That item already trusts
`/usr/bin/security`, so there is no prompt to approve, rebuilding doesn't
matter, and the item's access list is never modified.

Earlier versions wrote the item with `SecItemUpdate`, which replaced its
partition list with this app's identity and locked Claude Code out: the Claude
desktop app / CLI then asked for your login password on every launch. If that
happened to you, click **Always Allow** once on the next prompt that names
`security`, or restore it directly (asks for your login password):

```sh
security set-generic-password-partition-list -s "Claude Code-credentials" -S apple-tool:
```

## Updating

Choose **Check for Updates…** in the menu. The build script records the commit
each build came from, and the app compares it with `main` on GitHub:

- Nothing new → **No updates**.
- Something new → **Update?**, listing the merged PRs. **Yes** runs
  `git pull --ff-only` in the checkout the app was built from, rebuilds it with
  `./scripts/build.sh`, and restarts the app.

The checkout must be on `main`; otherwise the app says so and changes nothing.
To check from a terminal:

```sh
".build/release/Claude Code Usage Menu Bar.app/Contents/MacOS/ClaudeCodeUsageMenuBar" --check-updates
```

## Launch at Login

Use the app menu item **Launch at Login** (macOS `SMAppService`). It does not
use `KeepAlive`, so choosing **Quit** stays quit.

For local development builds, you can also install a per-user LaunchAgent that
opens the built app at login:

```sh
./scripts/install_launch_agent.sh
```

To remove it:

```sh
./scripts/uninstall_launch_agent.sh
```

## How it works

1. Read the `Claude Code-credentials` generic-password item from the keychain
   (`security find-generic-password -w`), cached in memory for the token's
   lifetime.
2. If the OAuth access token is expired (or about to expire), refresh it against
   `https://platform.claude.com/v1/oauth/token` using the stored refresh token,
   then write the rotated tokens back to the same keychain item
   (`security -i` ← `add-generic-password -U … -X <hex>`, so the token never
   appears in `ps`) so the CLI and this widget stay in sync. Refresh tokens are
   single-use, so the write is read back and verified.
3. `GET https://api.anthropic.com/api/oauth/usage` with the bearer token and the
   `anthropic-beta: oauth-2025-04-20` header.
4. Map `five_hour` → the session window and `seven_day` → the weekly window.
   `utilization` is a 0–100 percentage; `resets_at` is an ISO-8601 timestamp.

Claude Code renews the same login, and each refresh token works only once. So
before spending a refresh token the app always looks at the keychain again and
uses a token Claude Code already renewed, if there is one; it does this during
a back-off too, so it recovers on the first poll after Claude Code renews. When
its own refresh fails, the menu shows the server's reason (for example
`invalid_grant: Refresh token not found or invalid … Waiting for Claude Code to
renew its login`) and when it will try again.

If a refresh fails after the app has already fetched usage, it keeps the
last-good percentages but marks them stale, shows the refresh error in the menu,
and replaces an expired reset time/countdown with `--` / `--:--`. On a cold
start with no cached usage, the menu shows an explanatory `Error:` line and the
bar shows `--`.

## Notes

- This is a local-only project; it is not wired to any GitHub repo.
- It started as a port of the Codex usage menu bar, which was used only as
  reference and is not part of this repo.
