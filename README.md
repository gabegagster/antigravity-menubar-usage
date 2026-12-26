# Antigravity Menubar Usage (SwiftBar)

Displays your **Google Antigravity Gemini 5-hour and 7-day quota limits** directly in the **macOS menu bar** — each circular progress ring paired right next to its own reset end time, with no hovering or clicking required.

```text
[Ring 5h] 21:18   [Ring 7d] Di 12:50
```

## Features

- **Inline ring + reset time:** Each `@2x` Retina progress ring sits directly beside its reset time (auto-adapting to macOS Light and Dark Mode).
- **Color or monochrome mode:** Switch between colored rings (green / amber / red, matching the Antigravity App) and monochrome white/black rings with one click right inside the dropdown — or via `COLOR_MODE=mono`.
- **Full dropdown details:** Shows exact remaining percentages, reset dates, live countdowns, and matching mini-rings for both Gemini and third-party model groups.
- **Zero external dependencies:** Pure Python 3 standard library (compatible with macOS's built-in Python 3.9 in `/usr/bin/python3`).
- **Local or SSH:** Works with a local `agy` CLI installation on your Mac or fetches usage from a remote Linux host via SSH (`--ssh-host`).
- **Resilient caching:** Falls back gracefully to the last cached response with a `!` warning indicator on transient errors.

## Installation (macOS)

Requires [SwiftBar](https://github.com/swiftbar/SwiftBar) (installed automatically via Homebrew if missing).

### Option A: Local `agy` CLI on macOS

```bash
bash install-macos.sh
```

### Option B: Remote `agy` over SSH

If `agy` is authenticated on a remote host (key-based SSH login without password prompt):

```bash
bash install-macos.sh --ssh-host <ssh-host>
```

### Optional flags

- `--agy-bin <path>` — Use a specific local `agy` binary (skips installer).
- `--mono` — Start with monochrome (colorless) rings.
- `--color` — Start with colored rings (default).

## Configuration

Settings are stored in `~/.config/antigravity-menubar.conf`:

```ini
# Optional: query a remote host via SSH instead of local agy
SSH_HOST=<ssh-host>

# Optional: explicit path to local or remote agy binary
# AGY_BIN=/opt/homebrew/bin/agy
# REMOTE_AGY_BIN=$HOME/.local/bin/agy

# Ring color mode: "color" (default) or "mono" (colorless)
COLOR_MODE=color
```

You can also toggle between colored and monochrome rings directly from the menu bar dropdown (**Kreise: Farblos aktivieren** / **Kreise: Farbig aktivieren**), which switches instantly using the local cache.

## Regenerating the glyph atlas

The menu bar font glyphs (`Liberation Sans Regular 25px` `@2x`) are pre-packed into `GLYPH_ATLAS_B64` inside `antigravity-usage.2m.py` so runtime has zero font or image dependencies. To rebuild the atlas (requires `playwright-core` and Chromium):

```bash
node scripts/build-glyph-atlas.mjs
```

## License

MIT — see [LICENSE](LICENSE).
