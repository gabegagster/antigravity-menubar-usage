# AGENTS

Project guidelines for contributors and coding agents working in `antigravity-menubar-usage`. Keep this file named `AGENTS.md` (uppercase) so Antigravity loads it automatically.

## Documentation Maintenance (`DESIGN.md`)

- Maintain `DESIGN.md` in the repository root as a compact design overview (architecture, UI/UX decisions, technical constraints, verification status) organized into clear, self-contained milestones and tasks (`[x]` / `[ ]`) so a new session can pick up a single task without replanning.
- After every commit or project change (planning, feature, refactoring, bugfix, UI/UX, or documentation), update `DESIGN.md`: mark completed tasks `[x]` and keep the documented final design aligned with the real state of the repository.

## Technical Constraints

- **Python 3.9 compatibility**: Keep `antigravity-usage.5m.py` compatible with macOS `/usr/bin/python3` (3.9+) using only the Python standard library. Keep `from __future__ import annotations` and avoid Python 3.10+-only runtime syntax.
- **Self-contained installer**: Whenever `antigravity-usage.5m.py` or `render-pill.swift` changes, update the embedded copies inside `install-macos.sh` so they stay byte-for-byte identical.
- **Official data source only**: Query usage strictly via `agy -p "/usage" --output-format json`. Do not add scraping, telemetry, third-party dependencies, or debug-port injection.
- **macOS menu bar / SwiftBar quirks**: Keep `templateImage=` for monochrome headers and single theme-neutral `image=` PNGs for color dropdown rows, and test dropdown/hover changes carefully on macOS before claiming visual verification.

## Privacy & Style

- Never commit personal SSH aliases, hostnames, API keys, tokens, secrets, or local config files.
- Do not use em-dashes (`U+2014`) in documentation, comments, or responses – use ` – ` (en-dash `U+2013` with spaces) instead.
