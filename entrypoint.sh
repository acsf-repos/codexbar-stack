#!/bin/bash
# Seed a missing config only. Never overwrites an existing one.
set -eu
cfg="$HOME/.config/codexbar/config.json"
if [ ! -s "$cfg" ]; then
  mkdir -p "$(dirname "$cfg")"
  install -m 0600 /usr/share/codexbar-stack/seed/config.json "$cfg"
fi
exec codexbar serve \
  --host 127.0.0.1 \
  --port 8080 \
  --all-accounts \
  --identity redacted \
  --refresh-interval 300
