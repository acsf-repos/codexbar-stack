#!/bin/bash
# Build the pinned image. Downloads the CLI release, verifies its published
# checksum, then builds from a throwaway context. Fails on any pin drift.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=pins.env
. ./pins.env

ctx=$(mktemp -d)
trap 'rm -rf "$ctx"' EXIT

archive="CodexBarCLI-${CODEXBAR_VERSION}-linux-x86_64.tar.gz"
base="https://github.com/steipete/CodexBar/releases/download/${CODEXBAR_VERSION}"

echo "==> downloading ${archive}"
curl -fsSL --retry 5 --retry-all-errors --retry-delay 3 "$base/$archive" -o "$ctx/$archive"
echo "${CODEXBAR_CLI_SHA256}  ${ctx}/${archive}" | sha256sum -c -

mkdir -p "$ctx/codexbar-cli"
tar -xzf "$ctx/$archive" -C "$ctx/codexbar-cli"
chmod 0755 "$ctx/codexbar-cli/codexbar" "$ctx/codexbar-cli/CodexBarCLI"

cp -a entrypoint.sh "$ctx/entrypoint.sh"
mkdir -p "$ctx/seed"
cp -a seed/config.json "$ctx/seed/config.json"

echo "==> building ${IMAGE}:${CODEXBAR_VERSION}"
podman build \
  --pull=newer \
  --build-arg "CODEX_CLI_VERSION=${CODEX_CLI_VERSION}" \
  --build-arg "CLAUDE_CLI_VERSION=${CLAUDE_CLI_VERSION}" \
  --build-arg "GROK_CLI_VERSION=${GROK_CLI_VERSION}" \
  --build-arg "CSWAP_VERSION=${CSWAP_VERSION}" \
  --tag "${IMAGE}:${CODEXBAR_VERSION}" \
  --tag "${IMAGE}:latest" \
  --file "$PWD/Containerfile" "$ctx"

echo "==> built ${IMAGE}:${CODEXBAR_VERSION}"
