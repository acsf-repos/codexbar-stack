#!/bin/bash
# Weekly read-only check: are newer releases of the pinned pieces available?
# Never updates anything; just reports. Quiet when everything is current.
set -u
state="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"

# Current pins live beside this script (installed copy of pins.env).
[ -r "$state/pins.env" ] && . "$state/pins.env"

newer() { [ -n "$1" ] && [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | tail -1)" = "$1" ]; }
found=()

# CodexBar CLI (GitHub release)
latest=$(curl -fsSL -m 15 https://api.github.com/repos/steipete/CodexBar/releases/latest 2>/dev/null \
  | python3 -c 'import json,sys;print(json.load(sys.stdin).get("tag_name",""))' 2>/dev/null)
newer "$latest" "${CODEXBAR_VERSION:-}" && found+=("CodexBar ${CODEXBAR_VERSION:-?} -> $latest")

# codex CLI (npm)
latest=$(curl -fsSL -m 15 https://registry.npmjs.org/@openai/codex/latest 2>/dev/null \
  | python3 -c 'import json,sys;print(json.load(sys.stdin).get("version",""))' 2>/dev/null)
newer "$latest" "${CODEX_CLI_VERSION:-}" && found+=("codex ${CODEX_CLI_VERSION:-?} -> $latest")

# claude-code (npm)
latest=$(curl -fsSL -m 15 https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null \
  | python3 -c 'import json,sys;print(json.load(sys.stdin).get("version",""))' 2>/dev/null)
newer "$latest" "${CLAUDE_CLI_VERSION:-}" && found+=("claude-code ${CLAUDE_CLI_VERSION:-?} -> $latest")

# grok CLI (xAI feed)
latest=$(curl -fsSL -m 15 https://storage.googleapis.com/grok-build-public-artifacts/cli/unified/latest 2>/dev/null | tr -d '\r\n')
newer "$latest" "${GROK_CLI_VERSION:-}" && found+=("grok ${GROK_CLI_VERSION:-?} -> $latest")

# claude-swap (PyPI)
latest=$(curl -fsSL -m 15 https://pypi.org/pypi/claude-swap/json 2>/dev/null \
  | python3 -c 'import json,sys;print(json.load(sys.stdin)["info"]["version"])' 2>/dev/null)
newer "$latest" "${CSWAP_VERSION:-}" && found+=("claude-swap ${CSWAP_VERSION:-?} -> $latest")

if [ "${#found[@]}" -gt 0 ]; then
  msg=$(printf '%s\n' "${found[@]}")
  echo "$msg"
  command -v notify-send >/dev/null && notify-send -a CodexBar -u normal \
    "CodexBar stack: updates available" "$msg" || true
fi
exit 0
