#!/bin/bash
# Remove units, assets and launcher. Keeps the volume (credentials) unless --purge.
set -euo pipefail
state="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"
systemctl --user disable --now codexbar-notify.timer 2>/dev/null || true
systemctl --user stop codexbar.service 2>/dev/null || true
rm -f "$HOME/.config/containers/systemd/codexbar.container"
systemctl --user daemon-reload
rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/applications/com.steipete.CodexBar.desktop"
rm -rf "$state"
if [ "${1:-}" = "--purge" ]; then
  podman volume rm -f codexbar-home
  podman rmi -f localhost/codexbar-stack:latest 2>/dev/null || true
  echo "purged volume and image"
else
  echo "kept volume codexbar-home (backup: podman volume export codexbar-home)"
fi
