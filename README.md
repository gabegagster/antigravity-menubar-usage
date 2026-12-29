# Antigravity Menubar Usage (SwiftBar)

Displays your **Google Antigravity Gemini 5-hour and 7-day quota limits** directly in the **macOS menu bar** – each circular progress ring paired directly with its own remaining time until reset, with no hovering or clicking required.

![Antigravity Menubar Usage Preview](assets/preview.png)

## Why this plugin?

- **Reset countdowns always visible:** Each ring sits right beside its remaining time until reset (`◯ 2h 30m   ◯ 2d 18h`, switchable to clock end time) – no popover required.
- **Native macOS menu bar font & vibrancy:** During installation, a tiny optional AppKit helper (`render-pill.swift`) is compiled locally with `swiftc` defaulting to SF Pro Medium 13pt (`NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)`, matching the macOS clock) (with 11 switchable font presets under **Settings → Font** to match any macOS version or clock style). In **Monochrome** mode, the header renders as a true macOS `templateImage=` so the system applies native vibrancy and wallpaper shadow just like the clock and Battery Monitor. If `swiftc` isn't available, it falls back seamlessly to a built-in `@2x` Retina glyph renderer.
- **Remote SSH out of the box:** Works with a local `agy` CLI on macOS *or* queries a remote Linux VM over SSH (`--ssh-host`).
- **Transparent & zero dependencies:** Pure Python 3 standard library (compatible with macOS `/usr/bin/python3` 3.9+), calling only the official `agy -p "/usage" --output-format json` command. No third-party apps, no background daemons, no scraping.
- **Battery-friendly defaults:** Refreshes every 5 minutes by default, caches dropdown ring PNGs in `~/.cache/antigravity-menubar/rings-v1.json`, and reuses SSH connections via `ControlMaster` (`ControlPersist=12m`, no keepalive wakeups) when querying a remote host.
- **1-click Settings submenu:** Customize style, layout, reset format, clock format, visible buckets, and language directly from the menu bar dropdown with instant cache-backed re-rendering.

## Quick Install (macOS)

Requires [SwiftBar](https://github.com/swiftbar/SwiftBar) (installed automatically via Homebrew if missing).

### Easiest way (let Antigravity set it up)

Paste this prompt into your Antigravity chat – it handles both **local macOS** and **remote SSH** setups and detects your `agy` CLI path automatically:

> Install https://github.com/gabrielhimmelein/antigravity-menubar-usage for my macOS menu bar. First check whether you are running locally on macOS (`Darwin`) or on a remote Linux host:
> 1. Locate the `agy` CLI binary (`command -v agy`, `~/.local/bin/agy`, `/opt/homebrew/bin/agy`, `/usr/local/bin/agy`, or inside `/Applications/Antigravity.app`) and verify `agy -p "/usage" --output-format json` works.
> 2. If you are running locally on macOS, run `curl -fsSL https://raw.githubusercontent.com/gabrielhimmelein/antigravity-menubar-usage/main/install-macos.sh | bash -s -- --agy-bin "<found-path>"` (or omit `--agy-bin` so the installer installs `agy` if it is missing).
> 3. If you are running on a remote Linux host, ask me for my macOS SSH alias from `~/.ssh/config` and give me the exact one-line macOS Terminal command using `--ssh-host <alias>` (plus setting `REMOTE_AGY_BIN=<found-path>` in `~/.config/antigravity-menubar.conf` if `agy` is not in the default remote path).

### Option A: Local `agy` CLI on macOS

```bash
curl -fsSL https://raw.githubusercontent.com/gabrielhimmelein/antigravity-menubar-usage/main/install-macos.sh | bash
```

### Option B: Remote `agy` over SSH

If `agy` is authenticated on a remote host (key-based SSH login without password prompt):

```bash
curl -fsSL https://raw.githubusercontent.com/gabrielhimmelein/antigravity-menubar-usage/main/install-macos.sh | bash -s -- --ssh-host <ssh-host>
```

### Installer Flags

| Flag | Values | Default | Description |
| --- | --- | --- | --- |
| `--ssh-host <host>` | SSH alias / host | *(local)* | Fetch quota over SSH instead of local `agy` |
| `--agy-bin <path>` | File path | *(auto)* | Use a specific local `agy` binary (skips installer) |
| `--color` / `--mono` | – | `--color` | Colored (green/amber/red) or monochrome rings |
| `--lang <val>` | `en` \| `de` | `en` | UI language (English or German) |
| `--display <val>` | `ring` \| `both` \| `percent` | `ring` | Ring + label, Ring + `%` + label, or text only |
| `--reset <val>` | `clock` \| `countdown` \| `off` | `countdown` | Countdown, end time, or hidden |
| `--time <val>` | `24h` \| `12h` | `24h` | 24-hour or 12-hour clock format |
| `--buckets <val>` | `both` \| `5h` \| `weekly` | `both` | Show both limits, 5h only, or 7-day only |
| `--models <val>` | `gemini` \| `all` \| `3p` | `gemini` | Show Gemini only, Gemini + Claude/GPT, or Claude/GPT only |
| `--font <preset>` | `sf-medium-13`, `menubar`, etc. | `sf-medium-13` | Native macOS font preset (11 presets available) |
| `--interval <val>` | e.g. `30s`, `1m`, `2m`, `5m`, `10m` | `5m` | SwiftBar refresh interval |

## Settings Submenu

Click the menu bar item and open **Settings** to change any option with one click (switches immediately using the local cache):

- **Style:** Color · Monochrome
- **Display:** Ring · Ring + `%` · Text only
- **Reset Label:** End Time · Countdown · Hidden
- **Time Format:** 24-hour · 12-hour
- **Buckets:** 5h + 7-Day · 5h only · 7-Day only
- **Models:** Gemini only · Gemini + Claude/GPT · Claude/GPT only
- **Font:** 11 macOS presets (`macOS Menu Bar (System)`, `SF Pro Regular/Medium/Semibold/Rounded`, `Helvetica Neue`)
- **Language:** English · Deutsch
- **Refresh Interval:** 1 min · 2 min · 5 min · 10 min · 15 min · 30 min
- **Updates:** Every 12 hours · Every 24 hours · Weekly · Off · Check Now
- **Open Config:** Opens `~/.config/antigravity-menubar.conf` in your text editor

## Manual Configuration

All settings are stored in `~/.config/antigravity-menubar.conf` (and can also be overridden with environment variables):

```ini
# Optional: query a remote host via SSH instead of local agy
# SSH_HOST=<ssh-host>

# Optional: reuse SSH connections across refreshes (on by default)
# SSH_MULTIPLEX=on

# Optional: explicit path to local or remote agy binary
# AGY_BIN=/opt/homebrew/bin/agy
# REMOTE_AGY_BIN=$HOME/.local/bin/agy

LANGUAGE=en
COLOR_MODE=color
DISPLAY_MODE=ring
SHOW_RESET_TIME=countdown
TIME_FORMAT=24h
SHOW_BUCKETS=both
SHOW_GROUPS=gemini
FONT_RENDERER=auto
FONT_PRESET=sf-medium-13
# REFRESH_INTERVAL=5m
CHECK_UPDATES=24h
```

## Privacy & Security

- Reads **only** the JSON output of the official `agy -p "/usage" --output-format json` command.
- Consumes **zero** model tokens.
- Sends **no** telemetry. By default, checks the public GitHub Releases endpoint (`releases/latest`) at most once every 24 hours (configurable to `12h`, `24h`, `7d`, or `off`) to show an optional update notice – updates are **never** installed silently in the background. Disable anytime via **Settings → Updates → Off** (`CHECK_UPDATES=off`).
- Stores only the last parsed quota JSON (`last.json`), cached dropdown rings (`rings-v1.json`), and update check timestamp (`update.json`) in `~/.cache/antigravity-menubar/`.

## Rebuilding the Fallback Glyph Atlas

If you modify the fallback Python renderer characters:

```bash
node scripts/build-glyph-atlas.mjs
```

## License

MIT – see [LICENSE](LICENSE).
