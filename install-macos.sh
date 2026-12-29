#!/usr/bin/env bash
set -euo pipefail

SSH_HOST=""
AGY_BIN=""
COLOR_MODE=""
LANGUAGE=""
DISPLAY_MODE=""
SHOW_RESET_TIME=""
TIME_FORMAT=""
SHOW_BUCKETS=""
SHOW_GROUPS=""
FONT_PRESET=""
INTERVAL="5m"
INTERVAL_EXPLICIT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ssh-host)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        echo "Error: --ssh-host requires a hostname or SSH alias." >&2
        exit 1
      fi
      SSH_HOST="$2"
      shift 2
      ;;
    --agy-bin)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        echo "Error: --agy-bin requires a path to the agy binary." >&2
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
    --lang)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(en|de)$ ]]; then
        echo "Error: --lang must be 'en' or 'de'." >&2
        exit 1
      fi
      LANGUAGE="$2"
      shift 2
      ;;
    --display)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(ring|both|percent)$ ]]; then
        echo "Error: --display must be 'ring', 'both', or 'percent'." >&2
        exit 1
      fi
      DISPLAY_MODE="$2"
      shift 2
      ;;
    --reset)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(clock|countdown|off)$ ]]; then
        echo "Error: --reset must be 'clock', 'countdown', or 'off'." >&2
        exit 1
      fi
      SHOW_RESET_TIME="$2"
      shift 2
      ;;
    --time)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(24h|12h)$ ]]; then
        echo "Error: --time must be '24h' or '12h'." >&2
        exit 1
      fi
      TIME_FORMAT="$2"
      shift 2
      ;;
    --buckets)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(both|5h|weekly)$ ]]; then
        echo "Error: --buckets must be 'both', '5h', or 'weekly'." >&2
        exit 1
      fi
      SHOW_BUCKETS="$2"
      shift 2
      ;;
    --models)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(gemini|all|3p)$ ]]; then
        echo "Error: --models must be 'gemini', 'all', or '3p'." >&2
        exit 1
      fi
      SHOW_GROUPS="$2"
      shift 2
      ;;
    --font)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^(menubar|menubar-13|sf-regular-13|sf-regular-13-smooth|sf-regular-14|sf-medium-13|sf-medium-13\.5|sf-medium-14|sf-semibold-13|sf-rounded-13|helvetica-13)$ ]]; then
        echo "Error: --font must be a valid preset (menubar, menubar-13, sf-regular-13, sf-regular-13-smooth, sf-regular-14, sf-medium-13, sf-medium-13.5, sf-medium-14, sf-semibold-13, sf-rounded-13, helvetica-13)." >&2
        exit 1
      fi
      FONT_PRESET="$2"
      shift 2
      ;;
    --interval)
      if [[ $# -lt 2 || ! "${2:-}" =~ ^[0-9]+[smhd]$ ]]; then
        echo "Error: --interval must match SwiftBar format (e.g. 30s, 1m, 2m, 5m, 10m)." >&2
        exit 1
      fi
      INTERVAL="$2"
      INTERVAL_EXPLICIT=1
      shift 2
      ;;
    --help|-h)
      cat <<EOF
Usage: $0 [options]

Options:
  --ssh-host <host>              Query agy on a remote host via SSH (skips local agy install)
  --agy-bin <path>               Use a specific local agy binary (skips local agy install)
  --color | --mono               Colored rings (default) or monochrome rings
  --lang <en|de>                 UI language (default: en)
  --display <ring|both|percent>  Menu bar layout (default: ring)
  --reset <clock|countdown|off>  Reset label style (default: countdown)
  --time <24h|12h>               Clock format (default: 24h)
  --buckets <both|5h|weekly>     Visible quota buckets (default: both)
  --models <gemini|all|3p>       Visible model groups (default: gemini)
  --font <preset>                Native macOS font preset (default: sf-medium-13)
  --interval <30s|1m|2m|5m|10m>  SwiftBar refresh interval (default: 5m)
  -h, --help                     Show this help
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1 (use --help)" >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This installer is intended for macOS (detected: $(uname -s))." >&2
  echo "Please run it in your Mac Terminal." >&2
  exit 1
fi

PLUGIN_DIR="$HOME/Library/Application Support/SwiftBar/Plugins"
CONFIG_FILE="$HOME/.config/antigravity-menubar.conf"
SUPPORT_DIR="$HOME/.local/share/antigravity-menubar"
SWIFT_SRC="$SUPPORT_DIR/render-pill.swift"
NATIVE_BIN="$SUPPORT_DIR/render-pill"

read_config() {
  local key="$1"
  [[ -f "$CONFIG_FILE" ]] || return 1
  awk -v k="$key" '
    {
      line = $0
      sub(/^[ \t]+/, "", line)
      if (line !~ /^#/ && index(line, "=") > 0) {
        ck = substr(line, 1, index(line, "=") - 1)
        sub(/[ \t]+$/, "", ck)
        if (ck == k) {
          val = substr(line, index(line, "=") + 1)
          sub(/^[ \t]+/, "", val)
          sub(/[ \t]+$/, "", val)
          if (length(val) >= 2 && ((substr(val, 1, 1) == "\"" && substr(val, length(val), 1) == "\"") || (substr(val, 1, 1) == "\047" && substr(val, length(val), 1) == "\047"))) {
            val = substr(val, 2, length(val) - 2)
          }
          print val
          found = 1
          exit
        }
      }
    }
    END { if (!found) exit 1 }
  ' "$CONFIG_FILE"
}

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
    echo "Installing SwiftBar via Homebrew..."
    brew install --cask swiftbar
  else
    echo "SwiftBar was not found and Homebrew is not installed." >&2
    echo "Download SwiftBar: https://github.com/swiftbar/SwiftBar/releases/latest" >&2
    echo "Move SwiftBar.app into /Applications and re-run this script." >&2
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
  echo "Configured remote SSH host: $SSH_HOST ($CONFIG_FILE)"
elif [[ -n "$AGY_BIN" ]]; then
  if [[ ! -x "$AGY_BIN" ]]; then
    echo "Error: specified agy binary is missing or not executable: $AGY_BIN" >&2
    exit 1
  fi
  upsert_config "AGY_BIN" "$AGY_BIN"
  echo "Configured local agy binary: $AGY_BIN ($CONFIG_FILE)"
else
  EXISTING_SSH_HOST="$(read_config "SSH_HOST" || true)"
  EXISTING_AGY_BIN="$(read_config "AGY_BIN" || true)"
  if [[ -n "$EXISTING_SSH_HOST" ]]; then
    echo "Keeping existing remote SSH host from config: $EXISTING_SSH_HOST"
  elif [[ -n "$EXISTING_AGY_BIN" && -x "$EXISTING_AGY_BIN" ]]; then
    echo "Keeping existing local agy binary from config: $EXISTING_AGY_BIN"
  elif ! AGY_PATH="$(find_local_agy)"; then
    echo "Installing Antigravity CLI (agy) locally on macOS..."
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    if ! AGY_PATH="$(find_local_agy)"; then
      echo "Warning: agy could not be located after installation." >&2
      echo "Check ~/.local/bin/agy or re-run with --ssh-host <host> or --agy-bin <path>." >&2
      exit 1
    fi
    echo "Found local agy: $AGY_PATH"
  else
    echo "Found local agy: $AGY_PATH"
  fi
fi

[[ -n "$COLOR_MODE" ]] && upsert_config "COLOR_MODE" "$COLOR_MODE"
[[ -n "$LANGUAGE" ]] && upsert_config "LANGUAGE" "$LANGUAGE"
[[ -n "$DISPLAY_MODE" ]] && upsert_config "DISPLAY_MODE" "$DISPLAY_MODE"
[[ -n "$SHOW_RESET_TIME" ]] && upsert_config "SHOW_RESET_TIME" "$SHOW_RESET_TIME"
[[ -n "$TIME_FORMAT" ]] && upsert_config "TIME_FORMAT" "$TIME_FORMAT"
[[ -n "$SHOW_BUCKETS" ]] && upsert_config "SHOW_BUCKETS" "$SHOW_BUCKETS"
[[ -n "$SHOW_GROUPS" ]] && upsert_config "SHOW_GROUPS" "$SHOW_GROUPS"
[[ -n "$FONT_PRESET" ]] && upsert_config "FONT_PRESET" "$FONT_PRESET"
if [[ "$INTERVAL_EXPLICIT" -eq 1 ]]; then
  upsert_config "REFRESH_INTERVAL" "$INTERVAL"
else
  EXISTING_INTERVAL="$(read_config "REFRESH_INTERVAL" || true)"
  if [[ "$EXISTING_INTERVAL" =~ ^[0-9]+[smhd]$ ]]; then
    INTERVAL="$EXISTING_INTERVAL"
  fi
fi
PLUGIN_FILE="$PLUGIN_DIR/antigravity-usage.${INTERVAL}.py"

mkdir -p "$SUPPORT_DIR"
cat <<'SWIFT_EOF' > "$SWIFT_SRC"
import AppKit
import Foundation

struct PillItem: Decodable {
    let frac: Double
    let label: String
    let prefix: String?
    let sep: Bool?
}

struct PillRequest: Decodable {
    let items: [PillItem]
    let stale: Bool
    let mono: Bool
    let font: String?
}

private func resolveFont(_ preset: String?) -> (font: NSFont, smooth: Bool) {
    switch preset ?? "sf-medium-13" {
    case "menubar":
        return (NSFont.menuBarFont(ofSize: 0), false)
    case "menubar-13":
        return (NSFont.menuBarFont(ofSize: 13.0), false)
    case "sf-regular-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .regular), false)
    case "sf-regular-13-smooth":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .regular), true)
    case "sf-regular-14":
        return (NSFont.monospacedDigitSystemFont(ofSize: 14.0, weight: .regular), false)
    case "sf-medium-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium), false)
    case "sf-medium-13.5":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium), false)
    case "sf-medium-14":
        return (NSFont.monospacedDigitSystemFont(ofSize: 14.0, weight: .medium), false)
    case "sf-semibold-13":
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .semibold), false)
    case "sf-rounded-13":
        let base = NSFont.systemFont(ofSize: 13.0, weight: .medium)
        if let desc = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: desc, size: 13.0) {
            return (rounded, false)
        }
        return (base, false)
    case "helvetica-13":
        let hn = NSFont(name: "HelveticaNeue", size: 13.0)
            ?? NSFont.systemFont(ofSize: 13.0, weight: .regular)
        return (hn, false)
    default:
        return (NSFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium), false)
    }
}

private func ringColor(pct: Int, dark: Bool, mono: Bool) -> NSColor {
    if mono {
        return dark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            : NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
    }
    if pct <= 15 {
        return dark
            ? NSColor(srgbRed: 1.0, green: 0.333, blue: 0.290, alpha: 1.0)
            : NSColor(srgbRed: 0.851, green: 0.188, blue: 0.145, alpha: 1.0)
    }
    if pct <= 35 {
        return dark
            ? NSColor(srgbRed: 0.984, green: 0.737, blue: 0.016, alpha: 1.0)
            : NSColor(srgbRed: 0.890, green: 0.455, blue: 0.0, alpha: 1.0)
    }
    return dark
        ? NSColor(srgbRed: 0.357, green: 0.725, blue: 0.455, alpha: 1.0)
        : NSColor(srgbRed: 0.118, green: 0.557, blue: 0.243, alpha: 1.0)
}

private func renderPNG(request: PillRequest, dark: Bool) -> Data? {
    let scale: CGFloat = 2.0
    let ptH: CGFloat = 20.0
    let leftMargin: CGFloat = 1.0
    let rightMargin: CGFloat = 1.0
    let ringDiameter: CGFloat = 13.0
    let ringRadius: CGFloat = 5.5
    let lineWidth: CGFloat = 2.0
    let ringLabelGap: CGFloat = 4.0
    let prefixGap: CGFloat = 4.0
    let itemGap: CGFloat = 9.0
    let sepPad: CGFloat = 7.0
    let sepWidth: CGFloat = 1.0
    let sepHeight: CGFloat = 11.0
    let warnGap: CGFloat = 3.0

    let (font, smooth) = resolveFont(request.font)
    let isTemplate = request.mono && !dark

    let textColor: NSColor
    let prefixColor: NSColor
    let sepColor: NSColor
    let trackColor: NSColor
    if isTemplate {
        textColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
        prefixColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.65)
        sepColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.25)
        trackColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.28)
    } else if dark {
        textColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        prefixColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.68)
        sepColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.28)
        trackColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.24)
    } else {
        textColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.88)
        prefixColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.58)
        sepColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.22)
        trackColor = NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.19)
    }

    let warnColor: NSColor
    if request.mono {
        warnColor = textColor
    } else {
        warnColor = dark
            ? NSColor(srgbRed: 0.984, green: 0.737, blue: 0.016, alpha: 1.0)
            : NSColor(srgbRed: 0.890, green: 0.455, blue: 0.0, alpha: 1.0)
    }

    let warnAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: warnColor,
    ]
    let prefixAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: prefixColor,
    ]
    let textAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: textColor,
    ]

    let warnStr = NSAttributedString(string: "!", attributes: warnAttrs)
    let prefixStrs: [NSAttributedString?] = request.items.map { item in
        if let p = item.prefix, !p.isEmpty {
            return NSAttributedString(string: p, attributes: prefixAttrs)
        }
        return nil
    }
    let labelStrs = request.items.map { NSAttributedString(string: $0.label, attributes: textAttrs) }

    var ptW = leftMargin
    if request.stale {
        ptW += ceil(warnStr.size().width) + warnGap
    }
    for (idx, item) in request.items.enumerated() {
        if idx > 0 {
            if item.sep == true {
                ptW += sepPad + sepWidth + sepPad
            } else {
                ptW += itemGap
            }
        }
        if let pStr = prefixStrs[idx] {
            ptW += ceil(pStr.size().width) + prefixGap
        }
        ptW += ringDiameter
        if !item.label.isEmpty {
            ptW += ringLabelGap + ceil(labelStrs[idx].size().width)
        }
    }
    ptW += rightMargin
    ptW = max(1.0, ceil(ptW))

    let pxW = Int(ptW * scale)
    let pxH = Int(ptH * scale)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: ptW, height: ptH)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    defer { NSGraphicsContext.restoreGraphicsState() }

    ctx.cgContext.setAllowsFontSmoothing(smooth)
    ctx.cgContext.setShouldSmoothFonts(smooth)
    ctx.imageInterpolation = .high
    ctx.shouldAntialias = true

    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: ptW, height: ptH).fill()

    let originY = round(((ptH - font.capHeight) / 2.0 + font.descender) * scale) / scale
    var cursorX = leftMargin

    if request.stale {
        warnStr.draw(at: NSPoint(x: cursorX, y: originY))
        cursorX += ceil(warnStr.size().width) + warnGap
    }

    for (idx, item) in request.items.enumerated() {
        if idx > 0 {
            if item.sep == true {
                cursorX += sepPad
                sepColor.setFill()
                let sepY = (ptH - sepHeight) / 2.0
                NSRect(x: cursorX, y: sepY, width: sepWidth, height: sepHeight).fill()
                cursorX += sepWidth + sepPad
            } else {
                cursorX += itemGap
            }
        }

        if let pStr = prefixStrs[idx] {
            pStr.draw(at: NSPoint(x: cursorX, y: originY))
            cursorX += ceil(pStr.size().width) + prefixGap
        }

        let center = NSPoint(x: cursorX + (ringDiameter / 2.0), y: ptH / 2.0)
        let frac = min(1.0, max(0.0, item.frac))
        let pct = max(0, min(100, Int((frac * 100.0).rounded())))

        let ovalRect = NSRect(
            x: center.x - ringRadius,
            y: center.y - ringRadius,
            width: ringRadius * 2.0,
            height: ringRadius * 2.0
        )

        let trackPath = NSBezierPath(ovalIn: ovalRect)
        trackPath.lineWidth = lineWidth
        trackColor.setStroke()
        trackPath.stroke()

        if frac > 0.001 {
            let arcColor = ringColor(pct: pct, dark: dark, mono: request.mono)
            arcColor.setStroke()
            if frac >= 0.999 {
                let fullPath = NSBezierPath(ovalIn: ovalRect)
                fullPath.lineWidth = lineWidth
                fullPath.stroke()
            } else {
                let arcPath = NSBezierPath()
                arcPath.appendArc(
                    withCenter: center,
                    radius: ringRadius,
                    startAngle: 90.0,
                    endAngle: 90.0 - 360.0 * frac,
                    clockwise: true
                )
                arcPath.lineWidth = lineWidth
                arcPath.lineCapStyle = .round
                arcPath.stroke()
            }
        }

        cursorX += ringDiameter

        if !item.label.isEmpty {
            cursorX += ringLabelGap
            labelStrs[idx].draw(at: NSPoint(x: cursorX, y: originY))
            cursorX += ceil(labelStrs[idx].size().width)
        }
    }

    return rep.representation(using: .png, properties: [:])
}

let inputData = FileHandle.standardInput.readDataToEndOfFile()
guard
    let request = try? JSONDecoder().decode(PillRequest.self, from: inputData),
    let lightData = renderPNG(request: request, dark: false),
    let darkData = renderPNG(request: request, dark: true)
else {
    exit(1)
}

let out = "\(lightData.base64EncodedString()),\(darkData.base64EncodedString())\n"
FileHandle.standardOutput.write(Data(out.utf8))
SWIFT_EOF

if command -v swiftc >/dev/null 2>&1; then
  echo "Compiling native macOS SF Pro renderer (render-pill)..."
  if swiftc -O "$SWIFT_SRC" -o "$NATIVE_BIN" 2>/tmp/antigravity-swiftc.log; then
    chmod +x "$NATIVE_BIN"
    rm -f /tmp/antigravity-swiftc.log
    echo "Native SF Pro font renderer enabled: $NATIVE_BIN"
  else
    echo "Note: Could not compile render-pill.swift (falling back to built-in glyph renderer)." >&2
    tail -n 5 /tmp/antigravity-swiftc.log >&2 || true
  fi
else
  echo "Note: swiftc not found (install Xcode Command Line Tools with 'xcode-select --install' for native SF Pro rendering). Using built-in glyph renderer."
fi

mkdir -p "$PLUGIN_DIR"

# Remove older antigravity-usage.*.py plugin files to avoid duplicates when changing --interval
shopt -s nullglob
for old_file in "$PLUGIN_DIR"/antigravity-usage.*.py; do
  if [[ "$old_file" != "$PLUGIN_FILE" ]]; then
    rm -f "$old_file"
  fi
done
shopt -u nullglob

cat <<'EOF' > "$PLUGIN_FILE"
#!/usr/bin/env python3
# <bitbar.title>Antigravity Gemini Usage</bitbar.title>
# <bitbar.version>2.4</bitbar.version>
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
import hashlib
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
import urllib.error
import urllib.request
import zlib

PLUGIN_VERSION = "2.4"
GITHUB_REPO = "gabrielhimmelein/antigravity-menubar-usage"
INSTALLER_URL = f"https://raw.githubusercontent.com/{GITHUB_REPO}/main/install-macos.sh"
RELEASES_API_URL = f"https://api.github.com/repos/{GITHUB_REPO}/releases/latest"
RELEASES_FALLBACK_URL = f"https://github.com/{GITHUB_REPO}/releases/latest"

CONFIG_PATH = pathlib.Path.home() / ".config" / "antigravity-menubar.conf"
CACHE_PATH = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "last.json"
FAST_REFRESH_MARKER = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "fast-refresh"
RING_CACHE_PATH = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "rings-v1.json"
UPDATE_CACHE_PATH = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "update.json"
SSH_SOCKET_DIR = pathlib.Path.home() / ".cache" / "antigravity-menubar" / "ssh"
NATIVE_RENDERER_PATH = pathlib.Path.home() / ".local" / "share" / "antigravity-menubar" / "render-pill"
UPDATE_CHECK_TTLS = {"12h": 43200.0, "24h": 86400.0, "7d": 604800.0}
UPDATE_ERROR_RETRY_TTL = 3600.0
MANUAL_UPDATE_NOTICE_TTL = 120.0
REFRESH_INTERVALS = ("1m", "2m", "5m", "10m", "15m", "30m")
_RING_CACHE: dict[str, str] | None = None

TRACK_DARK = (255, 255, 255, 62)
TRACK_LIGHT = (0, 0, 0, 48)
TEXT_DARK = (255, 255, 255, 242)
TEXT_LIGHT = (0, 0, 0, 232)

FONT_PRESETS = (
    ("menubar", "macOS Menu Bar (System)"),
    ("menubar-13", "macOS Menu Bar 13pt"),
    ("sf-regular-13", "SF Pro Regular 13pt"),
    ("sf-regular-13-smooth", "SF Pro Regular 13pt (smooth)"),
    ("sf-regular-14", "SF Pro Regular 14pt"),
    ("sf-medium-13", "SF Pro Medium 13pt"),
    ("sf-medium-13.5", "SF Pro Medium 13.5pt"),
    ("sf-medium-14", "SF Pro Medium 14pt"),
    ("sf-semibold-13", "SF Pro Semibold 13pt"),
    ("sf-rounded-13", "SF Pro Rounded 13pt"),
    ("helvetica-13", "Helvetica Neue 13pt"),
)

ALLOWED_SETTINGS = {
    "LANGUAGE": ("en", "de"),
    "COLOR_MODE": ("color", "mono"),
    "DISPLAY_MODE": ("ring", "both", "percent"),
    "SHOW_RESET_TIME": ("clock", "countdown", "off"),
    "TIME_FORMAT": ("24h", "12h"),
    "SHOW_BUCKETS": ("both", "5h", "weekly"),
    "SHOW_GROUPS": ("gemini", "all", "3p"),
    "FONT_RENDERER": ("auto", "native", "builtin"),
    "FONT_PRESET": tuple(k for k, _ in FONT_PRESETS),
    "CHECK_UPDATES": ("12h", "24h", "7d", "off"),
}

DEFAULTS = {
    "LANGUAGE": "en",
    "COLOR_MODE": "color",
    "DISPLAY_MODE": "ring",
    "SHOW_RESET_TIME": "countdown",
    "TIME_FORMAT": "24h",
    "SHOW_BUCKETS": "both",
    "SHOW_GROUPS": "gemini",
    "FONT_RENDERER": "auto",
    "FONT_PRESET": "sf-medium-13",
    "CHECK_UPDATES": "24h",
}

MONTHS_EN = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
]

STRINGS = {
    "en": {
        "weekdays": ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
        "limit_5h": "5h Limit",
        "limit_weekly": "7-Day Limit",
        "limit_fallback": "Limit",
        "reset": "Resets",
        "in_prefix": "in",
        "updated": "Updated",
        "cached": "Cached",
        "fetch_failed": "fetch failed",
        "reason": "Reason",
        "refresh": "Refresh Now",
        "no_gemini": "No Gemini quota data found.",
        "error": "Error",
        "err_no_json": "No JSON output received from agy.",
        "err_bad_json": "Unexpected JSON format from agy.",
        "err_no_groups": "No quota groups found in response.",
        "err_agy_missing": "agy not found (checked ~/.local/bin/agy, /opt/homebrew/bin/agy, PATH).",
        "err_timeout": "Timed out fetching agy /usage (25s).",
        "err_start": "Failed to launch",
        "err_exit": "Fetch failed",
        "settings": "Settings",
        "style": "Style",
        "style_color": "Color",
        "style_mono": "Monochrome",
        "display": "Display",
        "display_ring": "Ring",
        "display_both": "Ring + %",
        "display_percent": "Text only",
        "reset_label": "Reset Label",
        "reset_clock": "End Time",
        "reset_countdown": "Countdown",
        "reset_off": "Hidden",
        "time_format": "Time Format",
        "time_24h": "24-hour",
        "time_12h": "12-hour",
        "buckets": "Buckets",
        "buckets_both": "5h + 7-Day",
        "buckets_5h": "5h only",
        "buckets_weekly": "7-Day only",
        "models": "Models",
        "models_gemini": "Gemini only",
        "models_all": "Gemini + Claude/GPT",
        "models_3p": "Claude/GPT only",
        "font": "Font",
        "language": "Language",
        "refresh_interval": "Refresh Interval",
        "interval_1m": "1 min",
        "interval_2m": "2 min",
        "interval_5m": "5 min",
        "interval_10m": "10 min",
        "interval_15m": "15 min",
        "interval_30m": "30 min",
        "updates": "Updates",
        "updates_12h": "Every 12 hours",
        "updates_24h": "Every 24 hours",
        "updates_7d": "Weekly",
        "updates_off": "Off",
        "updates_check_now": "Check Now",
        "update_available": "Update available (v{version})",
        "update_install": "Install Update in Terminal",
        "update_release_page": "Open Release Page",
        "update_up_to_date": "Up to date (v{version})",
        "update_check_failed": "Update check failed",
        "open_config": "Open Config",
    },
    "de": {
        "weekdays": ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"],
        "limit_5h": "5h Limit",
        "limit_weekly": "7-Tage Limit",
        "limit_fallback": "Limit",
        "reset": "Reset",
        "in_prefix": "noch",
        "updated": "Aktualisiert",
        "cached": "Cache-Stand",
        "fetch_failed": "Abruf fehlgeschlagen",
        "reason": "Grund",
        "refresh": "Jetzt aktualisieren",
        "no_gemini": "Keine Gemini-Quota-Daten gefunden.",
        "error": "Fehler",
        "err_no_json": "Keine JSON-Ausgabe von agy erhalten.",
        "err_bad_json": "Unerwartetes JSON-Format von agy.",
        "err_no_groups": "Keine Quota-Gruppen in der Antwort gefunden.",
        "err_agy_missing": "agy nicht gefunden (~/.local/bin/agy, /opt/homebrew/bin/agy oder PATH).",
        "err_timeout": "Zeitüberschreitung beim Abruf von agy /usage (25s).",
        "err_start": "Fehler beim Starten von",
        "err_exit": "Abruf fehlgeschlagen",
        "settings": "Einstellungen",
        "style": "Farbstil",
        "style_color": "Farbig",
        "style_mono": "Farblos",
        "display": "Anzeige",
        "display_ring": "Ring",
        "display_both": "Ring + %",
        "display_percent": "Nur Text",
        "reset_label": "Reset-Anzeige",
        "reset_clock": "Endzeit",
        "reset_countdown": "Countdown",
        "reset_off": "Ausgeblendet",
        "time_format": "Zeitformat",
        "time_24h": "24 Stunden",
        "time_12h": "12 Stunden",
        "buckets": "Limits",
        "buckets_both": "5h + 7 Tage",
        "buckets_5h": "Nur 5h",
        "buckets_weekly": "Nur 7 Tage",
        "models": "Modelle",
        "models_gemini": "Nur Gemini",
        "models_all": "Gemini + Claude/GPT",
        "models_3p": "Nur Claude/GPT",
        "font": "Schriftart",
        "language": "Sprache",
        "refresh_interval": "Aktualisierungsintervall",
        "interval_1m": "1 Min.",
        "interval_2m": "2 Min.",
        "interval_5m": "5 Min.",
        "interval_10m": "10 Min.",
        "interval_15m": "15 Min.",
        "interval_30m": "30 Min.",
        "updates": "Updates",
        "updates_12h": "Alle 12 Stunden",
        "updates_24h": "Alle 24 Stunden",
        "updates_7d": "Wöchentlich",
        "updates_off": "Aus",
        "updates_check_now": "Jetzt prüfen",
        "update_available": "Update verfügbar (v{version})",
        "update_install": "Update im Terminal installieren",
        "update_release_page": "Release-Seite öffnen",
        "update_up_to_date": "Aktuell (v{version})",
        "update_check_failed": "Update-Prüfung fehlgeschlagen",
        "open_config": "Konfiguration öffnen",
    },
}

CONFIG_TEMPLATE = """# Antigravity Menubar Usage configuration
# Values can also be toggled from the SwiftBar Settings submenu.

# Optional: query a remote host via SSH instead of local agy
# SSH_HOST=<ssh-host>

# Optional: reuse SSH connections across refreshes (on by default)
# SSH_MULTIPLEX=on

# Optional: explicit path to local or remote agy binary
# AGY_BIN=/opt/homebrew/bin/agy
# REMOTE_AGY_BIN=$HOME/.local/bin/agy

# Interface language: en (default) | de
LANGUAGE=en

# Ring color mode: color (default) | mono
COLOR_MODE=color

# Menu bar display mode: ring (default) | both | percent
DISPLAY_MODE=ring

# Reset label style: countdown (default) | clock | off
SHOW_RESET_TIME=countdown

# Clock format: 24h (default) | 12h
TIME_FORMAT=24h

# Visible Gemini quota buckets: both (default) | 5h | weekly
SHOW_BUCKETS=both

# Visible model groups in menu bar: gemini (default) | all | 3p
SHOW_GROUPS=gemini

# Header font renderer: auto (default, uses native macOS SF Pro if compiled) | native | builtin
FONT_RENDERER=auto

# Native macOS font preset (used when render-pill is compiled)
FONT_PRESET=sf-medium-13

# SwiftBar usage refresh interval: 1m | 2m | 5m (default) | 10m | 15m | 30m
# REFRESH_INTERVAL=5m

# Check GitHub Releases for updates: 12h | 24h (default) | 7d | off
CHECK_UPDATES=24h
"""

# Fallback @2x Retina glyph atlas (Liberation Sans Regular 25px) generated by scripts/build-glyph-atlas.mjs
GLYPH_ATLAS_B64 = (
    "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"
    "HZ/0tDv9uvPnuWPuA0RF/w22idD7"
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


def _normalize_option(key: str, raw_val: str | None) -> str:
    default = DEFAULTS[key]
    if raw_val is None:
        return default
    val = str(raw_val).strip().lower()
    if key == "COLOR_MODE" and val in ("monochrome", "farblos"):
        return "mono"
    if key == "CHECK_UPDATES":
        if val in ("on", "true", "1", "yes"):
            return "24h"
        if val in ("false", "0", "no"):
            return "off"
    if val in ALLOWED_SETTINGS[key]:
        return val
    return default


def get_prefs(cfg: dict) -> dict:
    return {key: _normalize_option(key, cfg.get(key)) for key in DEFAULTS}


def ring_color(pct: int, dark: bool, mono: bool = False) -> tuple[int, int, int, int]:
    if mono:
        return (255, 255, 255, 255) if dark else (0, 0, 0, 255)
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


def _normalize_pill_items(items: list) -> list[dict]:
    normalized = []
    for item in items:
        if isinstance(item, dict):
            normalized.append({
                "frac": float(item.get("frac", 0.0)),
                "label": str(item.get("label", "")),
                "prefix": str(item.get("prefix") or ""),
                "sep": bool(item.get("sep", False)),
            })
        elif len(item) >= 4:
            normalized.append({
                "frac": float(item[0]),
                "label": str(item[1]),
                "prefix": str(item[2] or ""),
                "sep": bool(item[3]),
            })
        else:
            normalized.append({
                "frac": float(item[0]),
                "label": str(item[1]),
                "prefix": "",
                "sep": False,
            })
    return normalized


def _try_native_renderer(
    items: list,
    stale_error: bool,
    mono: bool,
    font_preset: str = "sf-medium-13",
) -> str | None:
    renderer_bin = NATIVE_RENDERER_PATH
    if not (renderer_bin.is_file() and os.access(str(renderer_bin), os.X_OK)):
        return None
    norm_items = _normalize_pill_items(items)
    payload_items = []
    for item in norm_items:
        entry = {"frac": item["frac"], "label": item["label"]}
        if item["prefix"]:
            entry["prefix"] = item["prefix"]
        if item["sep"]:
            entry["sep"] = True
        payload_items.append(entry)
    payload = json.dumps(
        {
            "items": payload_items,
            "stale": bool(stale_error),
            "mono": bool(mono),
            "font": str(font_preset or "sf-medium-13"),
        }
    )
    try:
        proc = subprocess.run(
            [str(renderer_bin)],
            input=payload,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    if proc.returncode != 0:
        return None
    out = proc.stdout.strip()
    if "," not in out:
        return None
    parts = out.split(",", 1)
    if len(parts[0]) < 16 or len(parts[1]) < 16:
        return None
    return out


def make_header_pill_image(
    items: list,
    stale_error: bool = False,
    mono: bool = False,
    renderer: str = "auto",
    font_preset: str = "sf-medium-13",
) -> str:
    norm_items = _normalize_pill_items(items)
    if renderer != "builtin":
        native_out = _try_native_renderer(
            norm_items, stale_error=stale_error, mono=mono, font_preset=font_preset
        )
        if native_out:
            return native_out

    height = 36
    cy = 18.0
    left_margin = 2
    right_margin = 2
    warn_gap = 6
    ring_box = 27
    ring_radius = 11.0
    ring_half_stroke = 2.0
    ring_label_gap = 7
    prefix_gap = 7
    item_gap = 18
    sep_pad = 14
    sep_width = 2
    sep_height = 22

    if mono:
        lbl_light = (0, 0, 0, 255)
        lbl_dark = (255, 255, 255, 255)
        prefix_light = (0, 0, 0, 166)
        prefix_dark = (255, 255, 255, 174)
        sep_light = (0, 0, 0, 64)
        sep_dark = (255, 255, 255, 72)
    else:
        lbl_light = TEXT_LIGHT
        lbl_dark = TEXT_DARK
        prefix_light = (0, 0, 0, 148)
        prefix_dark = (255, 255, 255, 174)
        sep_light = (0, 0, 0, 56)
        sep_dark = (255, 255, 255, 72)

    width = left_margin
    if stale_error:
        width += _measure_text("!") + warn_gap
    for idx, item in enumerate(norm_items):
        if idx > 0:
            width += (sep_pad * 2 + sep_width) if item["sep"] else item_gap
        if item["prefix"]:
            width += _measure_text(item["prefix"]) + prefix_gap
        width += ring_box
        if item["label"]:
            width += ring_label_gap + _measure_text(item["label"])
    width += right_margin

    light_buf = bytearray(width * height * 4)
    dark_buf = bytearray(width * height * 4)

    cursor_x = left_margin
    if stale_error:
        warn_light = lbl_light if mono else (227, 116, 0, 255)
        warn_dark = lbl_dark if mono else (251, 188, 4, 255)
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

    for idx, item in enumerate(norm_items):
        if idx > 0:
            if item["sep"]:
                cursor_x += sep_pad
                sep_y0 = (height - sep_height) // 2
                for sy in range(sep_y0, sep_y0 + sep_height):
                    for sx in range(cursor_x, cursor_x + sep_width):
                        _blend_onto_buf(light_buf, width, height, sx, sy, sep_light, 1.0)
                        _blend_onto_buf(dark_buf, width, height, sx, sy, sep_dark, 1.0)
                cursor_x += sep_width + sep_pad
            else:
                cursor_x += item_gap

        if item["prefix"]:
            cursor_x = _draw_text(
                light_buf,
                dark_buf,
                width,
                height,
                cursor_x,
                cy,
                item["prefix"],
                light_color=prefix_light,
                dark_color=prefix_dark,
            )
            cursor_x += prefix_gap

        _draw_ring(
            light_buf,
            dark_buf,
            width,
            height,
            cursor_x + (ring_box / 2.0),
            cy,
            ring_radius,
            ring_half_stroke,
            item["frac"],
            mono=mono,
        )
        cursor_x += ring_box
        if item["label"]:
            cursor_x += ring_label_gap
            cursor_x = _draw_text(
                light_buf,
                dark_buf,
                width,
                height,
                cursor_x,
                cy,
                item["label"],
                light_color=lbl_light,
                dark_color=lbl_dark,
            )

    return _encode_pair(light_buf, dark_buf, width, height)


def _load_ring_cache() -> dict[str, str]:
    global _RING_CACHE
    if _RING_CACHE is not None:
        return _RING_CACHE
    data: dict[str, str] = {}
    if RING_CACHE_PATH.is_file():
        try:
            loaded = json.loads(RING_CACHE_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                data = {
                    str(k): str(v)
                    for k, v in loaded.items()
                    if isinstance(k, str) and isinstance(v, str)
                }
        except (OSError, ValueError):
            data = {}
    _RING_CACHE = data
    return _RING_CACHE


def _save_ring_cache(cache: dict[str, str]) -> None:
    try:
        RING_CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        tmp_path = RING_CACHE_PATH.with_suffix(".tmp")
        tmp_path.write_text(json.dumps(cache, separators=(",", ":")), encoding="utf-8")
        os.replace(str(tmp_path), str(RING_CACHE_PATH))
    except OSError:
        pass


def make_single_ring_image(frac: float, mono: bool = False) -> str:
    pct = max(0, min(100, round(_clamp(float(frac)) * 100.0)))
    cache_key = f"{'m' if mono else 'c'}{pct}"
    ring_cache = _load_ring_cache()
    cached_b64 = ring_cache.get(cache_key)
    if cached_b64:
        return cached_b64

    width = 32
    height = 32
    cx = 16.0
    cy = 16.0
    radius = 10.5
    half_stroke = 2.1
    two_pi = 2.0 * math.pi
    clamped = pct / 100.0

    if mono:
        arc_col = (0, 0, 0, 255)
        track_col = (0, 0, 0, 72)
    else:
        if pct <= 15:
            arc_col = (255, 69, 58, 255)
        elif pct <= 35:
            arc_col = (255, 159, 10, 255)
        else:
            arc_col = (52, 199, 89, 255)
        track_col = (142, 142, 147, 92)

    buf = bytearray(width * height * 4)
    pad = radius + half_stroke + 1.5
    x0 = max(0, int(math.floor(cx - pad)))
    x1 = min(width, int(math.ceil(cx + pad)))
    y0 = max(0, int(math.floor(cy - pad)))
    y1 = min(height, int(math.ceil(cy + pad)))

    sweep = clamped * two_pi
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

            if clamped <= 0.001:
                arc_cov = 0.0
            elif clamped >= 0.999:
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
            buf[idx : idx + 4] = _composite_pixel(arc_col, arc_cov, track_col, track_cov)

    png_bytes = encode_png_rgba(width, height, bytes(buf), dpi=144)
    encoded = base64.b64encode(png_bytes).decode("ascii")
    ring_cache[cache_key] = encoded
    _save_ring_cache(ring_cache)
    return encoded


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
    env_keys = (
        "AGY_BIN",
        "SSH_HOST",
        "REMOTE_AGY_BIN",
        "SSH_MULTIPLEX",
        "REFRESH_INTERVAL",
    ) + tuple(DEFAULTS.keys())
    for key in env_keys:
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


def open_config_file() -> int:
    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)
    if not CONFIG_PATH.is_file():
        CONFIG_PATH.write_text(CONFIG_TEMPLATE, encoding="utf-8")
    opener = shutil.which("open")
    if opener:
        subprocess.run([opener, "-t", str(CONFIG_PATH)], check=False)
    else:
        sys.stdout.write(str(CONFIG_PATH) + "\n")
    return 0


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


def parse_json_output(raw: str, strings: dict) -> dict:
    idx = raw.find("{")
    if idx == -1:
        raise ValueError(strings["err_no_json"])
    data = json.loads(raw[idx:])
    if not isinstance(data, dict):
        raise ValueError(strings["err_bad_json"])
    if extract_groups(data) is None:
        raise ValueError(strings["err_no_groups"])
    return data


def _ssh_control_socket_path(ssh_host: str) -> pathlib.Path:
    host_hash = hashlib.sha256(ssh_host.encode("utf-8")).hexdigest()[:12]
    try:
        SSH_SOCKET_DIR.mkdir(parents=True, exist_ok=True)
        os.chmod(str(SSH_SOCKET_DIR), 0o700)
    except OSError:
        pass
    candidate = SSH_SOCKET_DIR / host_hash
    if len(str(candidate)) > 90:
        return pathlib.Path(f"/tmp/agy-ssh-{os.getuid()}-{host_hash}")
    return candidate


def _cleanup_ssh_control_socket(
    sock_path: pathlib.Path,
    ssh_host: str,
    env: dict[str, str],
) -> None:
    try:
        subprocess.run(
            [
                "ssh",
                "-o", "BatchMode=yes",
                "-o", f"ControlPath={sock_path}",
                "-O", "exit",
                ssh_host,
            ],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
            env=env,
        )
    except (OSError, subprocess.TimeoutExpired):
        pass
    try:
        if sock_path.exists():
            sock_path.unlink()
    except OSError:
        pass


def fetch_usage(cfg: dict, strings: dict) -> dict:
    ssh_host = cfg.get("SSH_HOST", "").strip()
    env = build_subprocess_env()
    sock_path: pathlib.Path | None = None
    use_multiplex = False

    if ssh_host:
        remote_bin = cfg.get("REMOTE_AGY_BIN", "").strip() or "$HOME/.local/bin/agy"
        if remote_bin.startswith("$HOME/"):
            quoted_bin = '"$HOME"/' + shlex.quote(remote_bin[len("$HOME/"):])
        elif remote_bin.startswith("~/"):
            quoted_bin = '"$HOME"/' + shlex.quote(remote_bin[2:])
        else:
            quoted_bin = shlex.quote(remote_bin)
        remote_cmd = f'{quoted_bin} -p "/usage" --output-format json'
        use_multiplex = cfg.get("SSH_MULTIPLEX", "on").strip().lower() not in (
            "off",
            "0",
            "false",
            "no",
        )
        cmd = [
            "ssh",
            "-n",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=8",
        ]
        if use_multiplex:
            sock_path = _ssh_control_socket_path(ssh_host)
            cmd.extend([
                "-o", "ControlMaster=auto",
                "-o", "ControlPersist=12m",
                "-o", f"ControlPath={sock_path}",
            ])
        cmd.extend([ssh_host, remote_cmd])
    else:
        agy_bin = find_local_agy(cfg)
        if not agy_bin:
            raise FileNotFoundError(strings["err_agy_missing"])
        cmd = [agy_bin, "-p", "/usage", "--output-format", "json"]

    def _run_cmd() -> subprocess.CompletedProcess:
        try:
            return subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=25,
                check=False,
                env=env,
            )
        except subprocess.TimeoutExpired as exc:
            raise TimeoutError(strings["err_timeout"]) from exc
        except OSError as exc:
            raise RuntimeError(f"{strings['err_start']} {cmd[0]}: {exc}") from exc

    try:
        proc = _run_cmd()
    except TimeoutError:
        if use_multiplex and sock_path is not None and sock_path.exists():
            _cleanup_ssh_control_socket(sock_path, ssh_host, env)
            proc = _run_cmd()
        else:
            raise

    if (
        proc.returncode == 255
        and use_multiplex
        and sock_path is not None
        and sock_path.exists()
    ):
        _cleanup_ssh_control_socket(sock_path, ssh_host, env)
        proc = _run_cmd()

    if proc.returncode != 0:
        err_text = (proc.stderr or proc.stdout or "").strip().splitlines()
        detail = err_text[-1] if err_text else f"Exit code {proc.returncode}"
        raise RuntimeError(f"{strings['err_exit']}: {detail}")

    return parse_json_output(proc.stdout, strings)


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


def format_clock_time(dt: datetime.datetime, time_format: str) -> str:
    if time_format == "12h":
        return dt.strftime("%I:%M %p").lstrip("0")
    return dt.strftime("%H:%M")


def format_dropdown_datetime(dt: datetime.datetime, lang: str, time_format: str) -> str:
    t_str = format_clock_time(dt, time_format)
    if lang == "de":
        return f"{dt.strftime('%d.%m.')} {t_str}"
    month = MONTHS_EN[dt.month - 1]
    return f"{month} {dt.day}, {t_str}"


def format_countdown_short(dt: datetime.datetime, now: datetime.datetime) -> str | None:
    delta = dt - now
    total_seconds = int(delta.total_seconds())
    if total_seconds <= 0:
        return None
    days, rem = divmod(total_seconds, 86400)
    hours, rem = divmod(rem, 3600)
    minutes = rem // 60
    if days > 0:
        return f"{days}d {hours}h"
    if hours > 0:
        return f"{hours}h {minutes}m"
    return f"{max(1, minutes)}m"


def format_reset_label(
    dt: datetime.datetime | None,
    now: datetime.datetime,
    is_weekly: bool,
    prefs: dict,
    strings: dict,
) -> str:
    mode = prefs["SHOW_RESET_TIME"]
    if mode == "off" or dt is None:
        return ""
    if mode == "countdown":
        return format_countdown_short(dt, now) or ""
    t_str = format_clock_time(dt, prefs["TIME_FORMAT"])
    if is_weekly:
        wd = strings["weekdays"][dt.weekday()]
        return f"{wd} {t_str}"
    return t_str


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


def find_third_party_group(groups: list[dict], exclude: dict | None = None) -> dict | None:
    for group in groups:
        if group is exclude:
            continue
        name = str(group.get("name", "")).lower()
        if "claude" in name or "gpt" in name:
            return group
    for group in groups:
        if group is exclude:
            continue
        buckets = group.get("buckets") or []
        for bucket in buckets:
            bid = str(bucket.get("id", "")).lower()
            if bid.startswith("3p-"):
                return group
    return None


def find_bucket(group: dict, window: str, fallback_suffix: str) -> dict | None:
    buckets = group.get("buckets") or []
    for bucket in buckets:
        if str(bucket.get("window", "")).lower() == window:
            return bucket
    for bucket in buckets:
        bid = str(bucket.get("id", "")).lower()
        if bid.endswith(fallback_suffix):
            return bucket
    return None


def format_bucket_label(bucket: dict, strings: dict) -> str:
    window = str(bucket.get("window", "")).lower()
    if window == "5h":
        return strings["limit_5h"]
    if window == "weekly":
        return strings["limit_weekly"]
    return str(bucket.get("name") or bucket.get("id") or strings["limit_fallback"])


def sanitize_line(text: str) -> str:
    return text.replace("|", "/").replace("\n", " ").strip()


def _parse_version(raw: str | None) -> tuple[int, ...] | None:
    if not raw or not isinstance(raw, str):
        return None
    cleaned = raw.strip()
    if cleaned.lower().startswith("v"):
        cleaned = cleaned[1:]
    cleaned = cleaned.split("-", 1)[0].split("+", 1)[0].strip()
    if not cleaned:
        return None
    parts = cleaned.split(".")
    nums = []
    for part in parts:
        if not part.isdigit():
            return None
        nums.append(int(part))
    return tuple(nums) if nums else None


def _is_newer_version(latest: str | None, current: str = PLUGIN_VERSION) -> bool:
    latest_parsed = _parse_version(latest)
    current_parsed = _parse_version(current)
    if not latest_parsed or not current_parsed:
        return False
    max_len = max(len(latest_parsed), len(current_parsed))
    latest_padded = latest_parsed + (0,) * (max_len - len(latest_parsed))
    current_padded = current_parsed + (0,) * (max_len - len(current_parsed))
    return latest_padded > current_padded


def _load_update_cache() -> dict | None:
    if not UPDATE_CACHE_PATH.is_file():
        return None
    try:
        loaded = json.loads(UPDATE_CACHE_PATH.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            return loaded
    except (OSError, ValueError):
        pass
    return None


def _save_update_cache(data: dict) -> None:
    try:
        UPDATE_CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        tmp_path = UPDATE_CACHE_PATH.with_suffix(".tmp")
        tmp_path.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
        os.replace(str(tmp_path), str(UPDATE_CACHE_PATH))
    except OSError:
        pass


def _is_recent_manual_check(update_info: dict | None, now_ts: float) -> bool:
    if not update_info or not update_info.get("manual"):
        return False
    try:
        checked_at = float(update_info.get("checked_at") or 0.0)
    except (TypeError, ValueError):
        return False
    return (now_ts - checked_at) < MANUAL_UPDATE_NOTICE_TTL


def _fetch_latest_release_info(timeout: float = 3.0) -> tuple[str, str]:
    req = urllib.request.Request(
        RELEASES_API_URL,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": f"antigravity-menubar-usage/{PLUGIN_VERSION}",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Unexpected release payload")
    tag_name = str(data.get("tag_name") or "").strip()
    parsed = _parse_version(tag_name)
    if not parsed:
        raise ValueError("Invalid release tag")
    clean_version = tag_name[1:] if tag_name.lower().startswith("v") else tag_name
    html_url = str(data.get("html_url") or "").strip()
    allowed_prefix = f"https://github.com/{GITHUB_REPO}/"
    if not html_url.startswith(allowed_prefix):
        html_url = RELEASES_FALLBACK_URL
    return clean_version, html_url


def check_for_updates(
    force: bool = False,
    schedule: str = "24h",
    now_ts: float | None = None,
) -> dict | None:
    ts = time.time() if now_ts is None else now_ts
    cached = _load_update_cache()
    sched = str(schedule or "24h").strip().lower()
    if sched in ("on", "true", "1", "yes"):
        sched = "24h"
    if not force:
        ttl = UPDATE_CHECK_TTLS.get(sched)
        if ttl is None:
            if _is_recent_manual_check(cached, ts):
                return cached
            return None
        if cached is not None:
            try:
                checked_at = float(cached.get("checked_at") or 0.0)
            except (TypeError, ValueError):
                checked_at = 0.0
            effective_ttl = UPDATE_ERROR_RETRY_TTL if cached.get("error") else ttl
            if checked_at > 0.0 and (ts - checked_at) < effective_ttl:
                return cached

    try:
        latest_version, release_url = _fetch_latest_release_info()
        info = {
            "checked_at": ts,
            "latest_version": latest_version,
            "release_url": release_url,
            "error": None,
            "manual": bool(force),
        }
    except (OSError, urllib.error.URLError, ValueError) as exc:
        info = {
            "checked_at": ts,
            "latest_version": (cached or {}).get("latest_version"),
            "release_url": (cached or {}).get("release_url") or RELEASES_FALLBACK_URL,
            "error": str(exc) or exc.__class__.__name__,
            "manual": bool(force),
        }
    _save_update_cache(info)
    return info


def _detect_current_interval(script_path: pathlib.Path | None = None) -> str:
    target = pathlib.Path(__file__) if script_path is None else script_path
    match = re.match(r"^antigravity-usage\.([0-9]+[smhd])\.py$", target.name)
    if match:
        return match.group(1)
    return "5m"


def set_refresh_interval(
    new_interval: str,
    script_path: pathlib.Path | None = None,
) -> int:
    interval = str(new_interval or "").strip().lower()
    if not re.match(r"^[0-9]+[smhd]$", interval):
        sys.stderr.write(f"Invalid interval: {new_interval}\n")
        return 2
    update_config_key("REFRESH_INTERVAL", interval)
    write_fast_refresh_marker()
    cur_path = pathlib.Path(os.path.abspath(str(__file__ if script_path is None else script_path)))
    if (
        re.match(r"^antigravity-usage\.[0-9]+[smhd]\.py$", cur_path.name)
        and not (cur_path.parent / ".git").exists()
    ):
        new_path = cur_path.with_name(f"antigravity-usage.{interval}.py")
        if new_path != cur_path:
            cur_path.rename(new_path)
            for sibling in cur_path.parent.glob("antigravity-usage.*.py"):
                if sibling != new_path:
                    try:
                        sibling.unlink()
                    except OSError:
                        pass
    return 0


def install_plugin_update() -> int:
    interval = _detect_current_interval()
    shell_cmd = (
        f'curl -fsSL {shlex.quote(INSTALLER_URL)} '
        f'| bash -s -- --interval {shlex.quote(interval)}'
    )
    print(f"Updating Antigravity Menubar Usage (current: v{PLUGIN_VERSION}, interval: {interval})...")
    proc = subprocess.run(["bash", "-c", shell_cmd], check=False)
    if proc.returncode == 0:
        try:
            if UPDATE_CACHE_PATH.exists():
                UPDATE_CACHE_PATH.unlink()
        except OSError:
            pass
    return proc.returncode


def _python_exec_for_menu() -> str:
    if os.path.isfile("/usr/bin/python3") and os.access("/usr/bin/python3", os.X_OK):
        return "/usr/bin/python3"
    return sys.executable


def _build_update_notice_lines(
    prefs: dict,
    strings: dict,
    update_info: dict | None,
    now_ts: float,
) -> list[str]:
    if not update_info:
        return []
    show_notice = (prefs.get("CHECK_UPDATES") != "off") or _is_recent_manual_check(
        update_info, now_ts
    )
    if not show_notice:
        return []
    latest_raw = update_info.get("latest_version")
    if not _is_newer_version(latest_raw, PLUGIN_VERSION):
        return []
    latest_clean = str(latest_raw).strip()
    if latest_clean.lower().startswith("v"):
        latest_clean = latest_clean[1:]
    release_url = str(update_info.get("release_url") or RELEASES_FALLBACK_URL).strip()
    allowed_prefix = f"https://github.com/{GITHUB_REPO}/"
    if not release_url.startswith(allowed_prefix):
        release_url = RELEASES_FALLBACK_URL
    py_exec = _python_exec_for_menu()
    script_abs = os.path.abspath(__file__)
    return [
        strings["update_available"].format(version=sanitize_line(latest_clean)),
        (
            f"-- {strings['update_install']} | bash={py_exec} "
            f"param1=\"{script_abs}\" param2=--install-update terminal=true refresh=true"
        ),
        f"-- {strings['update_release_page']} | href={release_url}",
    ]


def _build_settings_submenu(
    prefs: dict,
    strings: dict,
    update_info: dict | None = None,
    now_ts: float | None = None,
) -> list[str]:
    py_exec = _python_exec_for_menu()
    script_abs = os.path.abspath(__file__)
    ts = time.time() if now_ts is None else now_ts
    current_interval = _detect_current_interval()

    def option_line(label: str, key: str, value: str) -> str:
        checked = " checked=true" if prefs[key] == value else ""
        return (
            f"---- {label} | bash={py_exec} param1=\"{script_abs}\" "
            f"param2=--set param3={key} param4={value} terminal=false refresh=true{checked}"
        )

    interval_lines = [f"-- {strings['refresh_interval']}"] + [
        (
            f"---- {strings[f'interval_{val}']} | bash={py_exec} param1=\"{script_abs}\" "
            f"param2=--set-interval param3={val} terminal=false"
            + (" checked=true" if current_interval == val else "")
        )
        for val in REFRESH_INTERVALS
    ]

    updates_lines = [
        f"-- {strings['updates']}",
        option_line(strings["updates_12h"], "CHECK_UPDATES", "12h"),
        option_line(strings["updates_24h"], "CHECK_UPDATES", "24h"),
        option_line(strings["updates_7d"], "CHECK_UPDATES", "7d"),
        option_line(strings["updates_off"], "CHECK_UPDATES", "off"),
        "---- ---",
        (
            f"---- {strings['updates_check_now']} | bash={py_exec} "
            f"param1=\"{script_abs}\" param2=--check-updates terminal=false refresh=true"
        ),
    ]
    if _is_recent_manual_check(update_info, ts):
        if update_info.get("error"):
            updates_lines.append(f"---- {strings['update_check_failed']} | size=11")
        elif not _is_newer_version(update_info.get("latest_version"), PLUGIN_VERSION):
            updates_lines.append(
                f"---- {strings['update_up_to_date'].format(version=PLUGIN_VERSION)} | size=11"
            )

    return [
        strings["settings"],
        f"-- {strings['style']}",
        option_line(strings["style_color"], "COLOR_MODE", "color"),
        option_line(strings["style_mono"], "COLOR_MODE", "mono"),
        f"-- {strings['display']}",
        option_line(strings["display_ring"], "DISPLAY_MODE", "ring"),
        option_line(strings["display_both"], "DISPLAY_MODE", "both"),
        option_line(strings["display_percent"], "DISPLAY_MODE", "percent"),
        f"-- {strings['reset_label']}",
        option_line(strings["reset_clock"], "SHOW_RESET_TIME", "clock"),
        option_line(strings["reset_countdown"], "SHOW_RESET_TIME", "countdown"),
        option_line(strings["reset_off"], "SHOW_RESET_TIME", "off"),
        f"-- {strings['time_format']}",
        option_line(strings["time_24h"], "TIME_FORMAT", "24h"),
        option_line(strings["time_12h"], "TIME_FORMAT", "12h"),
        f"-- {strings['buckets']}",
        option_line(strings["buckets_both"], "SHOW_BUCKETS", "both"),
        option_line(strings["buckets_5h"], "SHOW_BUCKETS", "5h"),
        option_line(strings["buckets_weekly"], "SHOW_BUCKETS", "weekly"),
        f"-- {strings['models']}",
        option_line(strings["models_gemini"], "SHOW_GROUPS", "gemini"),
        option_line(strings["models_all"], "SHOW_GROUPS", "all"),
        option_line(strings["models_3p"], "SHOW_GROUPS", "3p"),
        f"-- {strings['font']}",
    ] + [
        option_line(label, "FONT_PRESET", preset_key)
        for preset_key, label in FONT_PRESETS
    ] + [
        f"-- {strings['language']}",
        option_line("English", "LANGUAGE", "en"),
        option_line("Deutsch", "LANGUAGE", "de"),
    ] + interval_lines + updates_lines + [
        "-- ---",
        (
            f"-- {strings['open_config']} | bash={py_exec} "
            f"param1=\"{script_abs}\" param2=--open-config terminal=false"
        ),
    ]


def render_usage(
    payload: dict,
    updated_ts: float,
    stale_error: str | None = None,
    now: datetime.datetime | None = None,
    mono: bool | None = None,
    prefs: dict | None = None,
    update_info: dict | None = None,
) -> list[str]:
    if now is None:
        now = datetime.datetime.now().astimezone()

    effective_prefs = dict(DEFAULTS)
    if prefs is not None:
        effective_prefs.update(prefs)
    if mono is not None:
        effective_prefs["COLOR_MODE"] = "mono" if mono else "color"

    lang = effective_prefs["LANGUAGE"]
    strings = STRINGS.get(lang, STRINGS["en"])
    is_mono = effective_prefs["COLOR_MODE"] == "mono"
    display_mode = effective_prefs["DISPLAY_MODE"]
    show_buckets = effective_prefs["SHOW_BUCKETS"]
    show_groups = effective_prefs["SHOW_GROUPS"]
    time_format = effective_prefs["TIME_FORMAT"]
    renderer = effective_prefs["FONT_RENDERER"]
    font_preset = effective_prefs["FONT_PRESET"]

    groups = extract_groups(payload) or []
    gemini = find_gemini_group(groups)
    third_party = find_third_party_group(groups, exclude=gemini)
    if not gemini and not third_party:
        return [
            "Usage ? | color=#FF9F0A",
            "---",
            strings["no_gemini"],
            f"{strings['refresh']} | refresh=true",
        ]

    selected_groups = []
    if show_groups == "all":
        if gemini is not None:
            selected_groups.append(("G", gemini))
        if third_party is not None:
            selected_groups.append(("C", third_party))
    elif show_groups == "3p":
        if third_party is not None:
            selected_groups.append(("C", third_party))
        elif gemini is not None:
            selected_groups.append(("G", gemini))
    else:
        if gemini is not None:
            selected_groups.append(("G", gemini))

    multi_group = len(selected_groups) > 1
    grouped_buckets = []
    for prefix, grp in selected_groups:
        b5 = find_bucket(grp, "5h", "-5h")
        b7 = find_bucket(grp, "weekly", "-weekly")
        grp_items = []
        if show_buckets in ("both", "5h") and b5 is not None:
            grp_items.append(("5h", False, b5))
        if show_buckets in ("both", "weekly") and b7 is not None:
            grp_items.append(("7d", True, b7))
        if grp_items:
            grouped_buckets.append((prefix, grp_items))

    if not grouped_buckets:
        lines = ["Usage ? | color=#FF9F0A", "---"]
    elif display_mode == "percent":
        group_texts = []
        pcts = []
        for prefix, grp_items in grouped_buckets:
            text_parts = []
            for short_name, is_weekly, bucket in grp_items:
                frac = frac_from_bucket(bucket)
                pct = max(0, min(100, round(frac * 100.0)))
                pcts.append(pct)
                dt = parse_reset_time(bucket.get("reset_time"))
                r_label = format_reset_label(dt, now, is_weekly, effective_prefs, strings)
                if r_label:
                    text_parts.append(f"{short_name} {pct}% ({r_label})")
                else:
                    text_parts.append(f"{short_name} {pct}%")
            joined = " · ".join(text_parts)
            if multi_group:
                group_texts.append(f"{prefix}: {joined}")
            else:
                group_texts.append(joined)
        header_text = "  │  ".join(group_texts)
        if stale_error:
            header_text = f"! {header_text}"
        attrs = ["size=13"]
        if not is_mono and pcts:
            min_pct = min(pcts)
            if min_pct <= 15:
                attrs.append("color=#FF554A")
            elif min_pct <= 35:
                attrs.append("color=#FBBC04")
        lines = [f"{header_text} | {' '.join(attrs)}", "---"]
    else:
        pill_items = []
        for g_idx, (prefix, grp_items) in enumerate(grouped_buckets):
            for b_idx, (_, is_weekly, bucket) in enumerate(grp_items):
                frac = frac_from_bucket(bucket)
                pct = max(0, min(100, round(frac * 100.0)))
                dt = parse_reset_time(bucket.get("reset_time"))
                r_label = format_reset_label(dt, now, is_weekly, effective_prefs, strings)
                if display_mode == "both":
                    label = f"{pct}% ({r_label})" if r_label else f"{pct}%"
                else:
                    label = r_label
                pill_items.append({
                    "frac": frac,
                    "label": label,
                    "prefix": prefix if (multi_group and b_idx == 0) else "",
                    "sep": (g_idx > 0 and b_idx == 0),
                })
        image_param = make_header_pill_image(
            pill_items,
            stale_error=bool(stale_error),
            mono=is_mono,
            renderer=renderer,
            font_preset=font_preset,
        )
        if is_mono:
            tpl_b64 = image_param.split(",", 1)[0]
            lines = [f" | templateImage={tpl_b64}", "---"]
        else:
            lines = [f" | image={image_param}", "---"]

    for idx, group in enumerate(groups):
        if idx > 0:
            lines.append("---")
        gname = sanitize_line(str(group.get("name") or "Models"))
        lines.append(f"{gname} | font=SFProText-Semibold bash=/usr/bin/true terminal=false")
        for bucket in group.get("buckets") or []:
            label = sanitize_line(format_bucket_label(bucket, strings))
            frac = frac_from_bucket(bucket)
            pct = max(0, min(100, round(frac * 100.0)))
            ring_img = make_single_ring_image(frac, mono=is_mono)
            dt = parse_reset_time(bucket.get("reset_time"))
            if dt:
                full_ts = format_dropdown_datetime(dt, lang, time_format)
                short_cd = format_countdown_short(dt, now)
                if short_cd:
                    item_text = (
                        f"{label}: {pct}% · {strings['reset']} {full_ts} "
                        f"({strings['in_prefix']} {short_cd})"
                    )
                else:
                    item_text = f"{label}: {pct}% · {strings['reset']} {full_ts}"
            else:
                item_text = f"{label}: {pct}%"
            img_param = f"templateImage={ring_img}" if is_mono else f"image={ring_img}"
            lines.append(f"{item_text} | bash=/usr/bin/true terminal=false {img_param}")

    lines.append("---")
    updated_dt = datetime.datetime.fromtimestamp(updated_ts).astimezone()
    updated_str = (
        updated_dt.strftime("%I:%M:%S %p").lstrip("0")
        if time_format == "12h"
        else updated_dt.strftime("%H:%M:%S")
    )
    if stale_error:
        lines.append(
            f"! {strings['cached']}: {updated_str} ({strings['fetch_failed']}) | color=#FF9F0A"
        )
        lines.append(f"{strings['reason']}: {sanitize_line(stale_error)} | size=11")
    else:
        lines.append(f"{strings['updated']}: {updated_str} | size=11")

    now_ts = now.timestamp()
    lines.extend(_build_update_notice_lines(effective_prefs, strings, update_info, now_ts))
    lines.extend(
        _build_settings_submenu(effective_prefs, strings, update_info=update_info, now_ts=now_ts)
    )
    lines.append(f"{strings['refresh']} | refresh=true")
    return lines


def _handle_cli_action(args: list[str]) -> int | None:
    if len(args) >= 3 and args[0] == "--set":
        key = args[1].strip().upper()
        value = args[2].strip().lower()
        if key == "COLOR_MODE" and value in ("monochrome", "farblos"):
            value = "mono"
        if key == "CHECK_UPDATES":
            if value in ("on", "true", "1", "yes"):
                value = "24h"
            elif value in ("false", "0", "no"):
                value = "off"
        if key not in ALLOWED_SETTINGS or value not in ALLOWED_SETTINGS[key]:
            sys.stderr.write(f"Invalid setting: {key}={value}\n")
            return 2
        update_config_key(key, value)
        write_fast_refresh_marker()
        return 0
    if len(args) >= 2 and args[0] == "--set-interval":
        return set_refresh_interval(args[1])
    if len(args) >= 2 and args[0] == "--set-color-mode":
        target = args[1].strip().lower()
        mode = "mono" if target in ("mono", "monochrome", "farblos") else "color"
        update_config_key("COLOR_MODE", mode)
        write_fast_refresh_marker()
        return 0
    if len(args) >= 1 and args[0] == "--check-updates":
        check_for_updates(force=True, schedule="24h")
        write_fast_refresh_marker()
        return 0
    if len(args) >= 1 and args[0] == "--install-update":
        return install_plugin_update()
    if len(args) >= 1 and args[0] == "--open-config":
        return open_config_file()
    return None


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    cli_rc = _handle_cli_action(args)
    if cli_rc is not None:
        return cli_rc

    cfg = load_config()
    prefs = get_prefs(cfg)
    strings = STRINGS.get(prefs["LANGUAGE"], STRINGS["en"])
    now_dt = datetime.datetime.now().astimezone()
    now_ts = now_dt.timestamp()

    if consume_fast_refresh_marker():
        cached = load_cache()
        if cached is not None:
            cached_payload, cached_ts = cached
            update_info = _load_update_cache()
            lines = render_usage(
                cached_payload,
                cached_ts,
                stale_error=None,
                now=now_dt,
                prefs=prefs,
                update_info=update_info,
            )
            sys.stdout.write("\n".join(lines) + "\n")
            return 0

    update_info = check_for_updates(
        force=False,
        schedule=prefs["CHECK_UPDATES"],
        now_ts=now_ts,
    )

    try:
        payload = fetch_usage(cfg, strings)
        save_cache(payload, now_ts)
        lines = render_usage(
            payload,
            now_ts,
            stale_error=None,
            now=now_dt,
            prefs=prefs,
            update_info=update_info,
        )
    except Exception as exc:
        err_msg = str(exc) or exc.__class__.__name__
        cached = load_cache()
        if cached is not None:
            cached_payload, cached_ts = cached
            lines = render_usage(
                cached_payload,
                cached_ts,
                stale_error=err_msg,
                now=now_dt,
                prefs=prefs,
                update_info=update_info,
            )
        else:
            lines = [
                "Usage ? | color=#FF9F0A",
                "---",
                f"{strings['error']}: {sanitize_line(err_msg)}",
            ]
            lines.extend(_build_update_notice_lines(prefs, strings, update_info, now_ts))
            lines.extend(
                _build_settings_submenu(prefs, strings, update_info=update_info, now_ts=now_ts)
            )
            lines.append(f"{strings['refresh']} | refresh=true")

    sys.stdout.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
EOF

chmod +x "$PLUGIN_FILE"

echo "Testing usage fetch (may take ~10 seconds)..."
"$PLUGIN_FILE" | sed -E 's/(templateImage|image)=[^ ]*/\1=<ok>/g' | head -n 6 || true
echo ""

defaults write com.ameba.SwiftBar PluginDirectory "$PLUGIN_DIR"

if pgrep -x SwiftBar >/dev/null 2>&1; then
  killall SwiftBar || true
  sleep 1
fi
open -a SwiftBar

echo ""
echo "Done! Plugin installed at: $PLUGIN_FILE"
echo "Open the dropdown -> Settings to switch Style, Display, Reset Label, Time Format, Buckets, and Language anytime."
