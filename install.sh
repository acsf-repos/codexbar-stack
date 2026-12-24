#!/bin/bash
# Install the CodexBar stack: image, quadlet, wrapper, notifier, launcher.
# Idempotent. Re-running repoints everything and keeps existing credentials.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=pins.env
. ./pins.env

state="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"
unitdir="$HOME/.config/containers/systemd"
userunits="$HOME/.config/systemd/user"
deskdir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
forced_build=0
[ "${1:-}" = "--build" ] && forced_build=1

for b in podman curl python3; do
  command -v "$b" >/dev/null || { echo "missing: $b" >&2; exit 1; }
done
[ -x /usr/lib64/qt6/bin/qml ] || { echo "missing: qt6-qtdeclarative-devel (/usr/lib64/qt6/bin/qml)" >&2; exit 1; }

echo "==> image"
if [ "$forced_build" = 1 ] || ! podman image exists "${IMAGE}:latest"; then
  ./build.sh
else
  echo "    ${IMAGE}:latest present (use --build to rebuild)"
fi

echo "==> state dir"
install -d -m 0700 "$state"
if [ ! -s "$state/dashboard.env" ]; then
  tok=$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')
  umask 077
  printf 'CODEXBAR_DASHBOARD_TOKEN=%s\n' "$tok" > "$state/dashboard.env"
  printf '%s' "$tok" > "$state/dashboard.token"
fi
chmod 0600 "$state/dashboard.env" "$state/dashboard.token"
for f in labels.tsv claude-seats.tsv openai-orgs.tsv; do [ -e "$state/$f" ] || install -m 0600 /dev/null "$state/$f"; done

echo "==> assets"
install -m 0755 wrapper/codexbar-ui.sh "$state/codexbar-ui"
install -m 0644 wrapper/codexbar.qml "$state/codexbar.qml"
install -m 0644 wrapper/icon.svg "$state/icon.svg"
if command -v qmake6 >/dev/null && command -v make >/dev/null; then
  proj="$PWD"
  bdir=$(mktemp -d); trap 'rm -rf "$bdir"' EXIT
  ( cd "$bdir" && qmake6 "$proj/wrapper/codexbar-ui.pro" >/dev/null && make -j4 >/dev/null )
  install -m 0755 "$bdir/codexbar-ui-bin" "$state/codexbar-ui-bin"
fi
install -m 0755 codexbar-auth.sh "$state/codexbar-auth"
install -m 0755 codexbar-notify.sh "$state/codexbar-notify.sh"
install -m 0755 codexbar-balances.py "$state/codexbar-balances.py"
install -m 0755 codexbar-claude-refresh.sh "$state/codexbar-claude-refresh.sh"
install -m 0755 codexbar-update-check.sh "$state/codexbar-update-check.sh"
install -m 0644 pins.env "$state/pins.env"
install -m 0755 backup.sh "$state/backup"
install -m 0755 restore.sh "$state/restore"

echo "==> units"
install -d -m 0755 "$unitdir" "$deskdir" "$userunits" "$HOME/.local/share/icons/hicolor/scalable/apps"
install -m 0644 wrapper/icon.svg "$HOME/.local/share/icons/hicolor/scalable/apps/codexbar.svg"
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t -f "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
install -m 0644 codexbar.container "$unitdir/codexbar.container"
install -m 0644 codexbar-notify.service "$userunits/codexbar-notify.service"
install -m 0644 codexbar-notify.timer "$userunits/codexbar-notify.timer"
install -m 0644 codexbar-balances.service "$userunits/codexbar-balances.service"
install -m 0644 codexbar-claude-refresh.service "$userunits/codexbar-claude-refresh.service"
install -m 0644 codexbar-claude-refresh.timer "$userunits/codexbar-claude-refresh.timer"
install -m 0644 codexbar-update-check.service "$userunits/codexbar-update-check.service"
install -m 0644 codexbar-update-check.timer "$userunits/codexbar-update-check.timer"
systemctl --user daemon-reload

echo "==> volume"
podman volume exists codexbar-home || podman volume create codexbar-home >/dev/null

echo "==> launcher"
cat > "$deskdir/com.steipete.CodexBar.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=CodexBar
Comment=Provider quota dashboard (containerized backend)
Exec=$state/codexbar-ui
Icon=codexbar
StartupWMClass=com.steipete.CodexBar
Terminal=false
Categories=Utility;Monitor;
EOF
update-desktop-database "$deskdir" 2>/dev/null || true

echo "==> start"
# codexbar-notify.timer is installed but left disabled by default (blank-popup incident)
systemctl --user enable --now codexbar-balances.service
systemctl --user enable --now codexbar-claude-refresh.timer
systemctl --user enable --now codexbar-update-check.timer
systemctl --user restart codexbar.service

for _ in $(seq 1 60); do
  if curl -fsS -m 2 http://127.0.0.1:8080/health >/dev/null 2>&1; then
    echo "==> backend healthy"
    echo
    echo "Launch: $state/codexbar-ui   (or the CodexBar entry in the menu)"
    echo "Add credentials: $state/codexbar-auth"
    exit 0
  fi
  sleep 0.5
done

echo "backend did not become healthy; journalctl --user -u codexbar" >&2
exit 1
