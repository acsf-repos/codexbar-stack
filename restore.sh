#!/bin/bash
# Import a tarball made by backup.sh into a fresh volume. Destroys current data.
set -euo pipefail
src="${1:?usage: restore <tarball>}"
[ -s "$src" ] || { echo "no such file: $src" >&2; exit 1; }
systemctl --user stop codexbar.service || true
podman volume exists codexbar-home && podman volume rm -f codexbar-home >/dev/null || true
podman volume create codexbar-home >/dev/null
podman volume import codexbar-home "$src"
systemctl --user start codexbar.service
echo "restored from $src"
