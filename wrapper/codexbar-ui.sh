#!/bin/bash
# Launch the CodexBar window: ensure the backend is up, then run the QML shell.
set -euo pipefail
state="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"
token="$state/dashboard.token"
qml="/usr/lib64/qt6/bin/qml"

if [ ! -s "$token" ]; then
  echo "missing $token - run install.sh" >&2
  exit 1
fi

if ! systemctl --user is-active --quiet codexbar.service; then
  systemctl --user start codexbar.service
fi

for _ in $(seq 1 40); do
  if curl -fsS -m 2 http://127.0.0.1:8080/health >/dev/null 2>&1; then
    orgs=""
    if [ -r "$state/openai-orgs.tsv" ]; then
      orgs=$(awk -F'\t' 'NF>=3 {printf "%s|%s|%s;", $1, $2, $3}' "$state/openai-orgs.tsv")
    fi
    labels=""
    if [ -r "$state/labels.tsv" ]; then
      labels=$(awk -F'\t' 'NF>=2 {printf "%s|%s;", $1, $2}' "$state/labels.tsv")
    fi
    export CODEXBAR_ICON="$state/icon.svg"
    if [ -x "$state/codexbar-ui-bin" ]; then
      exec "$state/codexbar-ui-bin" "$(dirname "$0")/codexbar.qml" "$token" "$(cat "$token")" "$orgs" "$labels"
    fi
    exec "$qml" "$(dirname "$0")/codexbar.qml" "$token" "$(cat "$token")" "$orgs" "$labels"
  fi
  sleep 0.25
done

echo "backend did not answer on 127.0.0.1:8080; see: journalctl --user -u codexbar" >&2
exit 1
