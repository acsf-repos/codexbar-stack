#!/bin/bash
# Quota threshold notifier. The dashboard has no D-Bus, so the host does it.
set -euo pipefail
state_dir="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"
token=$(cat "$state_dir/dashboard.token")
threshold="${CODEXBAR_NOTIFY_THRESHOLD:-15}"
state="$state_dir/notify-state.json"

snap=$(curl -fsS -m 20 -H "Authorization: Bearer $token" \
  http://127.0.0.1:8080/dashboard/v1/snapshot) || exit 0

export THRESHOLD="$threshold" STATE="$state" SNAP="$snap"
python3 - <<'PY' | while IFS=$'\t' read -r prov label remaining; do
import json, os, sys
d = json.loads(os.environ["SNAP"])
th = float(os.environ["THRESHOLD"])
state_path = os.environ["STATE"]
try:
    state = json.load(open(state_path))
except Exception:
    state = {}
out = []
seen = set()
for p in d.get("providers", []) or []:
    pid = p.get("id") or "provider"
    wins = p.get("windows") or []
    for i, w in enumerate(wins):
        upd = w.get("usedPercent")
        if not isinstance(upd, (int, float)):
            continue
        key = f"{pid}:{w.get('key') or w.get('label') or i}"
        seen.add(key)
        rem = 100.0 - float(upd)
        if rem > th:
            continue
        bucket = int(rem // 5) * 5
        if state.get(key) == bucket:
            continue
        state[key] = bucket
        out.append(f"{pid}\t{w.get('label') or 'quota'}\t{rem:.0f}")
for k in list(state):
    if k not in seen:
        del state[k]
os.makedirs(os.path.dirname(state_path), exist_ok=True)
tmp = state_path + ".tmp"
json.dump(state, open(tmp, "w"))
os.replace(tmp, state_path)
if out:
    print("\n".join(out))
PY
  [ -n "${remaining:-}" ] || continue
  notify-send -a CodexBar -u normal "CodexBar: ${remaining}% left" \
    "$prov — $label" || true
done
