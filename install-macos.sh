#!/usr/bin/env bash
set -euo pipefail

SSH_HOST=""
AGY_BIN=""
COLOR_MODE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ssh-host)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        echo "Fehler: --ssh-host benötigt einen Hostnamen oder SSH-Alias." >&2
        exit 1
      fi
      SSH_HOST="$2"
      shift 2
      ;;
    --agy-bin)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        echo "Fehler: --agy-bin benötigt einen Pfad zur agy-Binary." >&2
        exit 1
      fi
      AGY_BIN="$2"
      shift 2
      ;;
    --mono)
      COLOR_MODE="mono"
      shift
      ;;
    --color)
      COLOR_MODE="color"
      shift
      ;;
    --help|-h)
      echo "Verwendung: $0 [--ssh-host <ssh-alias> | --agy-bin <pfad>] [--mono | --color]"
      echo "  Ohne Argument: nutzt lokales agy auf dem Mac (installiert es bei Bedarf)."
      echo "  --ssh-host <host>: fragt agy auf der angegebenen Remote-VM per SSH ab."
      echo "  --agy-bin <pfad>: nutzt die angegebene lokale agy-Binary (überspringt Installation)."
      echo "  --mono: startet mit farblosen (monochromen) Ringen."
      echo "  --color: startet mit farbigen Ringen (Standard)."
      exit 0
      ;;
    *)
      echo "Unbekannte Option: $1 (nutze --help)" >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Dieses Installationsskript ist für macOS gedacht (gefunden: $(uname -s))." >&2
  echo "Führe es bitte im Terminal auf deinem Mac aus." >&2
  exit 1
fi

PLUGIN_DIR="$HOME/Library/Application Support/SwiftBar/Plugins"
PLUGIN_FILE="$PLUGIN_DIR/antigravity-usage.2m.py"
CONFIG_FILE="$HOME/.config/antigravity-menubar.conf"

upsert_config() {
  local key="$1"
  local value="$2"
  mkdir -p "$(dirname "$CONFIG_FILE")"
  if [[ -f "$CONFIG_FILE" ]]; then
    local tmp_file
    tmp_file="$(mktemp)"
    awk -v k="$key" -v v="$value" '
      BEGIN { found = 0 }
      {
        line = $0
        sub(/^[ \t]+/, "", line)
        if (line !~ /^#/ && index(line, "=") > 0) {
          ck = substr(line, 1, index(line, "=") - 1)
          sub(/[ \t]+$/, "", ck)
          if (ck == k) {
            print k "=" v
            found = 1
            next
          }
        }
        print $0
      }
      END {
        if (!found) print k "=" v
      }
    ' "$CONFIG_FILE" > "$tmp_file"
    mv "$tmp_file" "$CONFIG_FILE"
  else
    printf '%s=%s\n' "$key" "$value" > "$CONFIG_FILE"
  fi
}

if [[ ! -d "/Applications/SwiftBar.app" ]]; then
  if command -v brew >/dev/null 2>&1; then
    echo "Installiere SwiftBar via Homebrew..."
    brew install --cask swiftbar
  else
    echo "SwiftBar wurde nicht gefunden und Homebrew ist nicht installiert." >&2
    echo "Bitte lade SwiftBar herunter: https://github.com/swiftbar/SwiftBar/releases/latest" >&2
    echo "Lege SwiftBar.app in /Applications ab und führe dieses Skript danach erneut aus." >&2
    exit 1
  fi
fi

find_local_agy() {
  for candidate in "$HOME/.local/bin/agy" "$HOME/bin/agy" "/opt/homebrew/bin/agy" "/usr/local/bin/agy"; do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  local expanded_path="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/bin:$PATH"
  if PATH="$expanded_path" command -v agy >/dev/null 2>&1; then
    PATH="$expanded_path" command -v agy
    return 0
  fi
  return 1
}

if [[ -n "$SSH_HOST" ]]; then
  upsert_config "SSH_HOST" "$SSH_HOST"
  echo "Konfiguriert für Remote-Abruf über SSH-Host: $SSH_HOST ($CONFIG_FILE)"
elif [[ -n "$AGY_BIN" ]]; then
  if [[ ! -x "$AGY_BIN" ]]; then
    echo "Fehler: Angegebene agy-Binary ist nicht ausführbar oder existiert nicht: $AGY_BIN" >&2
    exit 1
  fi
  upsert_config "AGY_BIN" "$AGY_BIN"
  echo "Konfiguriert für lokales agy: $AGY_BIN ($CONFIG_FILE)"
else
  if ! AGY_PATH="$(find_local_agy)"; then
    echo "Installiere Antigravity CLI (agy) lokal auf macOS..."
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    if ! AGY_PATH="$(find_local_agy)"; then
      echo "Warnung: agy konnte nach der Installation nicht gefunden werden." >&2
      echo "Prüfe ~/.local/bin/agy oder führe das Skript mit --ssh-host <host> bzw. --agy-bin <pfad> aus." >&2
      exit 1
    fi
  fi
  echo "Lokales agy gefunden: $AGY_PATH"
fi

if [[ -n "$COLOR_MODE" ]]; then
  upsert_config "COLOR_MODE" "$COLOR_MODE"
  echo "Farbmodus gesetzt: $COLOR_MODE ($CONFIG_FILE)"
fi

mkdir -p "$PLUGIN_DIR"

cat <<'EOF' > "$PLUGIN_FILE"
#!/usr/bin/env python3
# <bitbar.title>Antigravity Gemini Usage</bitbar.title>
# <bitbar.version>1.2</bitbar.version>
# <bitbar.author>Gabriel Himmelein</bitbar.author>
# <bitbar.desc>Shows Antigravity Gemini 5h and 7-day quota usage as circular progress rings paired directly with their reset times in the macOS menu bar.</bitbar.desc>
# <bitbar.dependencies>python3,agy</bitbar.dependencies>
# <swiftbar.hideAbout>true</swiftbar.hideAbout>
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideLastUpdated>false</swiftbar.hideLastUpdated>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <swiftbar.hideSwiftBar>false</swiftbar.hideSwiftBar>

from __future__ import annotations

import base64
import datetime
import json
import math
import os
import pathlib
import re
import shlex
import shutil
import struct
import subprocess
import sys
import time
import zlib

WEEKDAYS_DE = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
CONFIG_PATH = pathlib.Path.home() / ".config" / "antigravity-menubar.conf"
CACHE_PATH = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "last.json"
FAST_REFRESH_MARKER = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "fast-refresh"

TRACK_DARK = (255, 255, 255, 62)
TRACK_LIGHT = (0, 0, 0, 48)
TEXT_DARK = (255, 255, 255, 242)
TEXT_LIGHT = (0, 0, 0, 232)

# @2x Retina glyph atlas (Liberation Sans Regular 25px) generated by scripts/build-glyph-atlas.mjs
GLYPH_ATLAS_B64 = (
    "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"
)

_GLYPH_ATLAS_CACHE = None


def _get_glyph_atlas() -> tuple[float, dict, bytes]:
    global _GLYPH_ATLAS_CACHE
    if _GLYPH_ATLAS_CACHE is None:
        packed = zlib.decompress(base64.b64decode(GLYPH_ATLAS_B64))
        meta_len = struct.unpack(">I", packed[:4])[0]
        meta = json.loads(packed[4 : 4 + meta_len].decode("utf-8"))
        alpha_buf = packed[4 + meta_len :]
        _GLYPH_ATLAS_CACHE = (float(meta["cap_center"]), meta["g"], alpha_buf)
    return _GLYPH_ATLAS_CACHE


def _clamp(value: float, lo: float = 0.0, hi: float = 1.0) -> float:
    if value < lo:
        return lo
    if value > hi:
        return hi
    return value


def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def encode_png_rgba(width: int, height: int, rgba_bytes: bytes, dpi: int = 144) -> bytes:
    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    ppm = round(dpi / 0.0254)
    phys = struct.pack(">IIB", ppm, ppm, 1)
    stride = width * 4
    raw = b"".join(
        b"\x00" + rgba_bytes[y * stride : (y + 1) * stride] for y in range(height)
    )
    idat = zlib.compress(raw, level=6)
    return (
        sig
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"pHYs", phys)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )


def is_mono_mode(cfg: dict) -> bool:
    val = str(cfg.get("COLOR_MODE", "")).strip().lower()
    return val in ("mono", "monochrome", "farblos")


def ring_color(pct: int, dark: bool, mono: bool = False) -> tuple[int, int, int, int]:
    if mono:
        return (255, 255, 255, 238) if dark else (0, 0, 0, 224)
    if pct <= 15:
        return (255, 85, 74, 255) if dark else (217, 48, 37, 255)
    if pct <= 35:
        return (251, 188, 4, 255) if dark else (227, 116, 0, 255)
    return (91, 185, 116, 255) if dark else (30, 142, 62, 255)


def _composite_pixel(
    fg: tuple[int, int, int, int],
    fg_cov: float,
    bg: tuple[int, int, int, int],
    bg_cov: float,
) -> tuple[int, int, int, int]:
    src_a = (fg[3] / 255.0) * fg_cov
    dst_a = (bg[3] / 255.0) * bg_cov
    out_a = src_a + dst_a * (1.0 - src_a)
    if out_a <= 0.0:
        return (0, 0, 0, 0)
    inv = 1.0 - src_a
    r = round((fg[0] * src_a + bg[0] * dst_a * inv) / out_a)
    g = round((fg[1] * src_a + bg[1] * dst_a * inv) / out_a)
    b = round((fg[2] * src_a + bg[2] * dst_a * inv) / out_a)
    a = round(_clamp(out_a) * 255.0)
    return (r, g, b, a)


def _blend_onto_buf(
    buf: bytearray,
    width: int,
    height: int,
    x: int,
    y: int,
    color: tuple[int, int, int, int],
    cov: float,
) -> None:
    if cov <= 0.0 or x < 0 or y < 0 or x >= width or y >= height:
        return
    idx = (y * width + x) * 4
    dst_r, dst_g, dst_b, dst_a = buf[idx], buf[idx + 1], buf[idx + 2], buf[idx + 3]
    nr, ng, nb, na = _composite_pixel(color, cov, (dst_r, dst_g, dst_b, dst_a), 1.0)
    buf[idx : idx + 4] = (nr, ng, nb, na)


def _draw_ring(
    light_buf: bytearray,
    dark_buf: bytearray,
    width: int,
    height: int,
    cx: float,
    cy: float,
    radius: float,
    half_stroke: float,
    raw_frac: float,
    mono: bool = False,
) -> None:
    two_pi = 2.0 * math.pi
    frac = _clamp(float(raw_frac))
    pct = max(0, min(100, round(frac * 100.0)))
    col_light = ring_color(pct, dark=False, mono=mono)
    col_dark = ring_color(pct, dark=True, mono=mono)

    pad = radius + half_stroke + 1.5
    x0 = max(0, int(math.floor(cx - pad)))
    x1 = min(width, int(math.ceil(cx + pad)))
    y0 = max(0, int(math.floor(cy - pad)))
    y1 = min(height, int(math.ceil(cy + pad)))

    sweep = frac * two_pi
    start_x = cx
    start_y = cy - radius
    end_x = cx + radius * math.sin(sweep)
    end_y = cy - radius * math.cos(sweep)

    for y in range(y0, y1):
        py = y + 0.5
        dy = py - cy
        row_offset = y * width * 4
        for x in range(x0, x1):
            px = x + 0.5
            dx = px - cx
            r = math.hypot(dx, dy)
            d_track = abs(r - radius) - half_stroke
            track_cov = _clamp(0.5 - d_track)

            if frac <= 0.001:
                arc_cov = 0.0
            elif frac >= 0.999:
                arc_cov = track_cov
            else:
                ang = math.atan2(dx, -dy) % two_pi
                if ang <= sweep:
                    dist_center = abs(r - radius)
                else:
                    d_start = math.hypot(px - start_x, py - start_y)
                    d_end = math.hypot(px - end_x, py - end_y)
                    dist_center = d_start if d_start < d_end else d_end
                arc_cov = _clamp(0.5 - (dist_center - half_stroke))

            if track_cov <= 0.0 and arc_cov <= 0.0:
                continue

            idx = row_offset + x * 4
            lr, lg, lb, la = _composite_pixel(col_light, arc_cov, TRACK_LIGHT, track_cov)
            dr, dg, db, da = _composite_pixel(col_dark, arc_cov, TRACK_DARK, track_cov)
            light_buf[idx : idx + 4] = (lr, lg, lb, la)
            dark_buf[idx : idx + 4] = (dr, dg, db, da)


def _measure_text(text: str) -> int:
    if not text:
        return 0
    _, glyphs, _ = _get_glyph_atlas()
    total = 0
    for ch in text:
        entry = glyphs.get(ch) or glyphs.get(" ")
        if entry:
            total += int(entry[4])
    return total


def _draw_text(
    light_buf: bytearray,
    dark_buf: bytearray,
    width: int,
    height: int,
    start_x: int,
    center_y: float,
    text: str,
    light_color: tuple[int, int, int, int] = TEXT_LIGHT,
    dark_color: tuple[int, int, int, int] = TEXT_DARK,
) -> int:
    cap_center, glyphs, alpha_buf = _get_glyph_atlas()
    baseline_y = round(center_y - cap_center)
    cursor_x = start_x
    for ch in text:
        entry = glyphs.get(ch) or glyphs.get(" ")
        if not entry:
            continue
        x_off, y_off, gw, gh, advance, offset, length = entry
        if gw > 0 and gh > 0 and length == gw * gh:
            gx0 = cursor_x + int(x_off)
            gy0 = baseline_y + int(y_off)
            for row in range(gh):
                alpha_row = offset + row * gw
                dy = gy0 + row
                if dy < 0 or dy >= height:
                    continue
                for col in range(gw):
                    alpha = alpha_buf[alpha_row + col]
                    if alpha == 0:
                        continue
                    cov = alpha / 255.0
                    dx = gx0 + col
                    _blend_onto_buf(light_buf, width, height, dx, dy, light_color, cov)
                    _blend_onto_buf(dark_buf, width, height, dx, dy, dark_color, cov)
        cursor_x += int(advance)
    return cursor_x


def _encode_pair(light_buf: bytearray, dark_buf: bytearray, width: int, height: int) -> str:
    light_png = encode_png_rgba(width, height, bytes(light_buf), dpi=144)
    dark_png = encode_png_rgba(width, height, bytes(dark_buf), dpi=144)
    light_b64 = base64.b64encode(light_png).decode("ascii")
    dark_b64 = base64.b64encode(dark_png).decode("ascii")
    return f"{light_b64},{dark_b64}"


def make_header_pill_image(
    items: list[tuple[float, str]],
    stale_error: bool = False,
    mono: bool = False,
) -> str:
    height = 36
    cy = 18.0
    left_margin = 2
    right_margin = 2
    warn_gap = 6
    ring_box = 27
    ring_radius = 11.0
    ring_half_stroke = 2.2
    ring_label_gap = 7
    item_gap = 18

    width = left_margin
    if stale_error:
        width += _measure_text("!") + warn_gap
    for idx, (_, label_text) in enumerate(items):
        if idx > 0:
            width += item_gap
        width += ring_box
        if label_text:
            width += ring_label_gap + _measure_text(label_text)
    width += right_margin

    light_buf = bytearray(width * height * 4)
    dark_buf = bytearray(width * height * 4)

    cursor_x = left_margin
    if stale_error:
        warn_light = TEXT_LIGHT if mono else (227, 116, 0, 255)
        warn_dark = TEXT_DARK if mono else (251, 188, 4, 255)
        cursor_x = _draw_text(
            light_buf,
            dark_buf,
            width,
            height,
            cursor_x,
            cy,
            "!",
            light_color=warn_light,
            dark_color=warn_dark,
        )
        cursor_x += warn_gap

    for idx, (frac, label_text) in enumerate(items):
        if idx > 0:
            cursor_x += item_gap
        _draw_ring(
            light_buf,
            dark_buf,
            width,
            height,
            cursor_x + (ring_box / 2.0),
            cy,
            ring_radius,
            ring_half_stroke,
            frac,
            mono=mono,
        )
        cursor_x += ring_box
        if label_text:
            cursor_x += ring_label_gap
            cursor_x = _draw_text(
                light_buf,
                dark_buf,
                width,
                height,
                cursor_x,
                cy,
                label_text,
            )

    return _encode_pair(light_buf, dark_buf, width, height)


def make_single_ring_image(frac: float, mono: bool = False) -> str:
    width = 32
    height = 32
    light_buf = bytearray(width * height * 4)
    dark_buf = bytearray(width * height * 4)
    _draw_ring(light_buf, dark_buf, width, height, 16.0, 16.0, 10.5, 2.1, frac, mono=mono)
    return _encode_pair(light_buf, dark_buf, width, height)


def load_config() -> dict:
    cfg = {}
    if CONFIG_PATH.is_file():
        try:
            for raw_line in CONFIG_PATH.read_text(encoding="utf-8").splitlines():
                line = raw_line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                key = key.strip()
                value = value.strip()
                if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
                    value = value[1:-1]
                if key:
                    cfg[key] = value
        except OSError:
            pass
    for key in ("AGY_BIN", "SSH_HOST", "REMOTE_AGY_BIN", "COLOR_MODE"):
        env_val = os.environ.get(key)
        if env_val is not None:
            cfg[key] = env_val.strip()
    return cfg


def update_config_key(key: str, value: str) -> None:
    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    lines = []
    if CONFIG_PATH.is_file():
        lines = CONFIG_PATH.read_text(encoding="utf-8").splitlines()
    updated = False
    new_lines = []
    for line in lines:
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in stripped:
            k = stripped.split("=", 1)[0].strip()
            if k == key:
                new_lines.append(f"{key}={value}")
                updated = True
                continue
        new_lines.append(line)
    if not updated:
        new_lines.append(f"{key}={value}")
    CONFIG_PATH.write_text("\n".join(new_lines) + "\n", encoding="utf-8")


def write_fast_refresh_marker() -> None:
    try:
        FAST_REFRESH_MARKER.parent.mkdir(parents=True, exist_ok=True)
        FAST_REFRESH_MARKER.write_text(str(time.time()), encoding="utf-8")
    except OSError:
        pass


def consume_fast_refresh_marker(max_age_seconds: float = 15.0) -> bool:
    if not FAST_REFRESH_MARKER.is_file():
        return False
    try:
        raw = FAST_REFRESH_MARKER.read_text(encoding="utf-8").strip()
        FAST_REFRESH_MARKER.unlink()
        ts = float(raw)
        return (time.time() - ts) < max_age_seconds
    except (OSError, ValueError):
        try:
            FAST_REFRESH_MARKER.unlink()
        except OSError:
            pass
        return False


def build_subprocess_env() -> dict[str, str]:
    env = os.environ.copy()
    home = pathlib.Path.home()
    extra_dirs = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        str(home / ".local" / "bin"),
        str(home / "bin"),
    ]
    current_parts = [p for p in env.get("PATH", "").split(os.pathsep) if p]
    prefix = [d for d in extra_dirs if d not in current_parts]
    if prefix:
        env["PATH"] = os.pathsep.join(prefix + current_parts)
    return env


def find_local_agy(cfg: dict) -> str | None:
    candidates = []
    if cfg.get("AGY_BIN"):
        candidates.append(os.path.expanduser(cfg["AGY_BIN"]))
    home = pathlib.Path.home()
    candidates.extend([
        str(home / ".local" / "bin" / "agy"),
        str(home / "bin" / "agy"),
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
    ])
    which_agy = shutil.which("agy", path=build_subprocess_env().get("PATH"))
    if which_agy:
        candidates.append(which_agy)

    for path in candidates:
        if path and os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return None


def extract_groups(payload: dict) -> list[dict] | None:
    if isinstance(payload.get("groups"), list):
        return payload["groups"]
    cmd = payload.get("command")
    if isinstance(cmd, dict):
        data = cmd.get("data")
        if isinstance(data, dict) and isinstance(data.get("groups"), list):
            return data["groups"]
    return None


def parse_json_output(raw: str) -> dict:
    idx = raw.find("{")
    if idx == -1:
        raise ValueError("Keine JSON-Ausgabe von agy erhalten.")
    data = json.loads(raw[idx:])
    if not isinstance(data, dict):
        raise ValueError("Unerwartetes JSON-Format von agy.")
    if extract_groups(data) is None:
        raise ValueError("Keine Quota-Gruppen in der Antwort gefunden.")
    return data


def fetch_usage(cfg: dict) -> dict:
    ssh_host = cfg.get("SSH_HOST", "").strip()
    if ssh_host:
        remote_bin = cfg.get("REMOTE_AGY_BIN", "").strip() or "$HOME/.local/bin/agy"
        if remote_bin.startswith("$HOME/"):
            quoted_bin = '"$HOME"/' + shlex.quote(remote_bin[len("$HOME/"):])
        elif remote_bin.startswith("~/"):
            quoted_bin = '"$HOME"/' + shlex.quote(remote_bin[2:])
        else:
            quoted_bin = shlex.quote(remote_bin)
        remote_cmd = f'{quoted_bin} -p "/usage" --output-format json'
        cmd = [
            "ssh",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=8",
            ssh_host,
            remote_cmd,
        ]
    else:
        agy_bin = find_local_agy(cfg)
        if not agy_bin:
            raise FileNotFoundError(
                "agy nicht gefunden (erwartet in ~/.local/bin/agy, /opt/homebrew/bin/agy oder PATH)."
            )
        cmd = [agy_bin, "-p", "/usage", "--output-format", "json"]

    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=25,
            check=False,
            env=build_subprocess_env(),
        )
    except subprocess.TimeoutExpired as exc:
        raise TimeoutError("Zeitüberschreitung beim Abruf von agy /usage (25s).") from exc
    except OSError as exc:
        raise RuntimeError(f"Fehler beim Starten von {cmd[0]}: {exc}") from exc

    if proc.returncode != 0:
        err_text = (proc.stderr or proc.stdout or "").strip().splitlines()
        detail = err_text[-1] if err_text else f"Exit-Code {proc.returncode}"
        raise RuntimeError(f"Abruf fehlgeschlagen: {detail}")

    return parse_json_output(proc.stdout)


def save_cache(payload: dict, timestamp: float) -> None:
    try:
        CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        CACHE_PATH.write_text(
            json.dumps({"timestamp": timestamp, "payload": payload}, ensure_ascii=False),
            encoding="utf-8",
        )
    except OSError:
        pass


def load_cache() -> tuple[dict, float] | None:
    if not CACHE_PATH.is_file():
        return None
    try:
        data = json.loads(CACHE_PATH.read_text(encoding="utf-8"))
        payload = data.get("payload")
        ts = float(data.get("timestamp", 0))
        if isinstance(payload, dict) and extract_groups(payload) is not None:
            return payload, ts
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        pass
    return None


def parse_reset_time(raw: str | None) -> datetime.datetime | None:
    if not raw or not isinstance(raw, str):
        return None
    try:
        cleaned = raw.strip()
        if cleaned.endswith("Z"):
            cleaned = cleaned[:-1] + "+00:00"
        cleaned = re.sub(r"\.\d+", "", cleaned)
        dt = datetime.datetime.fromisoformat(cleaned)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=datetime.timezone.utc)
        if dt.year <= 1971:
            return None
        return dt.astimezone()
    except ValueError:
        return None


def format_countdown(dt: datetime.datetime, now: datetime.datetime) -> str | None:
    delta = dt - now
    total_seconds = int(delta.total_seconds())
    if total_seconds <= 0:
        return None
    days, rem = divmod(total_seconds, 86400)
    hours, rem = divmod(rem, 3600)
    minutes = rem // 60
    if days > 0:
        return f"noch {days}d {hours}h"
    if hours > 0:
        return f"noch {hours}h {minutes}m"
    return f"noch {max(1, minutes)}m"


def frac_from_bucket(bucket: dict) -> float:
    frac = bucket.get("remaining_fraction")
    if frac is None:
        return 0.0
    try:
        return _clamp(float(frac))
    except (TypeError, ValueError):
        return 0.0


def find_gemini_group(groups: list[dict]) -> dict | None:
    for group in groups:
        name = str(group.get("name", "")).lower()
        if "gemini" in name:
            return group
    for group in groups:
        buckets = group.get("buckets") or []
        for bucket in buckets:
            bid = str(bucket.get("id", "")).lower()
            if bid in ("gemini-5h", "gemini-weekly"):
                return group
    return groups[0] if groups else None


def find_bucket(group: dict, window: str, fallback_id: str) -> dict | None:
    buckets = group.get("buckets") or []
    for bucket in buckets:
        if str(bucket.get("window", "")).lower() == window:
            return bucket
    for bucket in buckets:
        if str(bucket.get("id", "")).lower() == fallback_id:
            return bucket
    return None


def format_bucket_label(bucket: dict) -> str:
    window = str(bucket.get("window", "")).lower()
    if window == "5h":
        return "5h Limit"
    if window == "weekly":
        return "7-Tage Limit"
    return str(bucket.get("name") or bucket.get("id") or "Limit")


def sanitize_line(text: str) -> str:
    return text.replace("|", "/").replace("\n", " ").strip()


def _python_exec_for_menu() -> str:
    if os.path.isfile("/usr/bin/python3") and os.access("/usr/bin/python3", os.X_OK):
        return "/usr/bin/python3"
    return sys.executable


def render_usage(
    payload: dict,
    updated_ts: float,
    stale_error: str | None = None,
    now: datetime.datetime | None = None,
    mono: bool = False,
) -> list[str]:
    if now is None:
        now = datetime.datetime.now().astimezone()

    groups = extract_groups(payload) or []
    gemini = find_gemini_group(groups)
    if not gemini:
        return [
            "✦ Usage ? | color=#FF9F0A",
            "---",
            "Keine Gemini-Quota-Daten gefunden.",
            "Jetzt aktualisieren | refresh=true",
        ]

    b5 = find_bucket(gemini, "5h", "gemini-5h")
    b7 = find_bucket(gemini, "weekly", "gemini-weekly")

    items = []
    if b5 is not None:
        frac5 = frac_from_bucket(b5)
        dt5 = parse_reset_time(b5.get("reset_time"))
        t5 = dt5.strftime("%H:%M") if dt5 else ""
        items.append((frac5, t5))

    if b7 is not None:
        frac7 = frac_from_bucket(b7)
        dt7 = parse_reset_time(b7.get("reset_time"))
        t7 = f"{WEEKDAYS_DE[dt7.weekday()]} {dt7.strftime('%H:%M')}" if dt7 else ""
        items.append((frac7, t7))

    if not items:
        lines = ["✦ Usage ? | color=#FF9F0A", "---"]
    else:
        image_param = make_header_pill_image(items, stale_error=bool(stale_error), mono=mono)
        lines = [f" | image={image_param}", "---"]

    for idx, group in enumerate(groups):
        if idx > 0:
            lines.append("---")
        gname = sanitize_line(str(group.get("name") or "Models"))
        lines.append(f"{gname} | font=SFProText-Semibold")
        for bucket in group.get("buckets") or []:
            label = sanitize_line(format_bucket_label(bucket))
            frac = frac_from_bucket(bucket)
            pct = max(0, min(100, round(frac * 100.0)))
            ring_img = make_single_ring_image(frac, mono=mono)
            dt = parse_reset_time(bucket.get("reset_time"))
            if dt:
                full_ts = dt.strftime("%d.%m. %H:%M")
                countdown = format_countdown(dt, now)
                if countdown:
                    item_text = f"{label}: {pct}% · Reset {full_ts} ({countdown})"
                else:
                    item_text = f"{label}: {pct}% · Reset {full_ts}"
            else:
                item_text = f"{label}: {pct}%"
            lines.append(f"{item_text} | image={ring_img}")

    lines.append("---")
    updated_str = datetime.datetime.fromtimestamp(updated_ts).astimezone().strftime("%H:%M:%S")
    if stale_error:
        lines.append(f"⚠ Cache-Stand: {updated_str} (Abruf fehlgeschlagen) | color=#FF9F0A")
        lines.append(f"Grund: {sanitize_line(stale_error)} | size=11")
    else:
        lines.append(f"Aktualisiert: {updated_str} | size=11")

    py_exec = _python_exec_for_menu()
    script_abs = os.path.abspath(__file__)
    if mono:
        lines.append(
            f'Kreise: Farbig aktivieren | bash={py_exec} param1="{script_abs}" param2=--set-color-mode param3=color terminal=false refresh=true'
        )
    else:
        lines.append(
            f'Kreise: Farblos aktivieren | bash={py_exec} param1="{script_abs}" param2=--set-color-mode param3=mono terminal=false refresh=true'
        )
    lines.append("Jetzt aktualisieren | refresh=true")
    return lines


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) >= 2 and args[0] == "--set-color-mode":
        target = args[1].strip().lower()
        mode = "mono" if target in ("mono", "monochrome", "farblos") else "color"
        update_config_key("COLOR_MODE", mode)
        write_fast_refresh_marker()
        return 0

    cfg = load_config()
    mono = is_mono_mode(cfg)
    now_dt = datetime.datetime.now().astimezone()
    now_ts = now_dt.timestamp()

    if consume_fast_refresh_marker():
        cached = load_cache()
        if cached is not None:
            cached_payload, cached_ts = cached
            lines = render_usage(
                cached_payload, cached_ts, stale_error=None, now=now_dt, mono=mono
            )
            sys.stdout.write("\n".join(lines) + "\n")
            return 0

    try:
        payload = fetch_usage(cfg)
        save_cache(payload, now_ts)
        lines = render_usage(payload, now_ts, stale_error=None, now=now_dt, mono=mono)
    except Exception as exc:
        err_msg = str(exc) or exc.__class__.__name__
        cached = load_cache()
        if cached is not None:
            cached_payload, cached_ts = cached
            lines = render_usage(
                cached_payload, cached_ts, stale_error=err_msg, now=now_dt, mono=mono
            )
        else:
            lines = [
                "✦ Usage ? | color=#FF9F0A",
                "---",
                f"Fehler: {sanitize_line(err_msg)}",
                "Jetzt aktualisieren | refresh=true",
            ]

    sys.stdout.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
EOF

chmod +x "$PLUGIN_FILE"

echo "Teste Usage-Abruf (kann ca. 10 Sekunden dauern)..."
"$PLUGIN_FILE" | sed 's/image=[^ ]*/image=<ok>/g' | head -n 6 || true
echo ""

defaults write com.ameba.SwiftBar PluginDirectory "$PLUGIN_DIR"

if pgrep -x SwiftBar >/dev/null 2>&1; then
  killall SwiftBar || true
  sleep 1
fi
open -a SwiftBar

echo ""
echo "Fertig! Plugin installiert unter: $PLUGIN_FILE"
echo "Die Gemini-Usage erscheint jetzt oben rechts in deiner macOS-Menüleiste (Refresh alle 2 Min.)."
echo "Tipp: Im Dropdown kannst du jederzeit zwischen farbigen und farblosen Ringen umschalten."
