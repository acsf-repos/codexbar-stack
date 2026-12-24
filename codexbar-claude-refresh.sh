#!/bin/bash
# Refresh the Claude Code OAuth access token (8h lifetime) by letting the
# container's claude start once and exit. No prompt is sent, so no quota is used.
set -u
if ! podman container exists codexbar || [ "$(podman inspect -f '{{.State.Running}}' codexbar 2>/dev/null)" != "true" ]; then
  exit 0
fi

before=$(podman exec codexbar python3 -c '
import json
try: print(json.load(open("/home/codexbar/.claude/.credentials.json"))["claudeAiOauth"].get("expiresAt", 0))
except Exception: print(0)')

podman exec -i codexbar python3 - <<'PY'
import os, pty, select, time
pid, fd = pty.fork()
if pid == 0:
    os.execvpe("claude", ["claude"], os.environ)
t = time.time()
while time.time() - t < 15:
    r, _, _ = select.select([fd], [], [], 1)
    if r:
        try:
            if not os.read(fd, 65536):
                break
        except OSError:
            break
try:
    os.write(fd, b"/exit\r")
except OSError:
    pass
time.sleep(1)
PY

after=$(podman exec codexbar python3 -c '
import json
try: print(json.load(open("/home/codexbar/.claude/.credentials.json"))["claudeAiOauth"].get("expiresAt", 0))
except Exception: print(0)')

if [ "$after" != "$before" ] && [ "$after" != "0" ]; then
  echo "claude token refreshed: ${before} -> ${after}"
elif [ "$after" = "0" ]; then
  echo "no claude credentials; login required" >&2
else
  # claude only re-mints when close to expiry; unchanged is fine while valid
  now_ms=$(( $(date +%s) * 1000 ))
  left_min=$(( (after - now_ms) / 60000 ))
  if [ "$left_min" -lt 30 ]; then
    echo "claude token still expiring (${left_min}m left); login may be required" >&2
    exit 1
  fi
  echo "claude token valid for another ${left_min} minutes"
fi
