#!/bin/bash
# Export the volume (credentials and config) to a tarball outside the repo.
set -euo pipefail
dest="${1:-$HOME/codexbar-backup-$(date +%Y%m%d-%H%M%S).tar.gz}"
podman volume export codexbar-home --output "$dest"
chmod 0600 "$dest"
echo "$dest"
