# CodexBar backend. UI is the host-side WebEngine wrapper; this image carries no Qt.
FROM registry.fedoraproject.org/fedora:45

ARG CODEX_CLI_VERSION=0.180.0
ARG CLAUDE_CLI_VERSION=2.1.357
ARG GROK_CLI_VERSION=2.0.25
ARG CSWAP_VERSION=1.7.0
# grok's published feed, pinned; see pins.env

# libcurl is CodexBar's Linux HTTP transport; the rest are the provider runtimes.
RUN dnf -y --setopt=install_weak_deps=False install \
      nodejs22 nodejs22-npm libcurl libcurl-devel ca-certificates python3 python3-pip zstd \
 && dnf -y clean all \
 && rm -rf /var/cache/dnf

# Pin the exact CLI paths so the container path never depends on a login shell.
RUN set -eu; \
    for spec in \
      "@openai/codex@${CODEX_CLI_VERSION}" \
      "@anthropic-ai/claude-code@${CLAUDE_CLI_VERSION}"; do \
      npm install -g --no-fund --no-audit "$spec"; \
    done; \
    npm cache clean --force

# claude-swap (cswap): multi-account Claude Code switcher, pinned from PyPI.
RUN set -eu; \
    python3 -m pip install --no-cache-dir --break-system-packages "claude-swap==${CSWAP_VERSION}"; \
    command -v cswap

# Grok Build CLI from xAI's public feed (checksum-verified by its own installer).
RUN set -eu; \
    curl -fsSL -A 'curl/8.21' https://x.ai/cli/unified/install.sh -o /tmp/grok-install.sh; \
    GROK_HOME=/opt/grok HOME=/root bash /tmp/grok-install.sh "${GROK_CLI_VERSION}"; \
    rm -f /tmp/grok-install.sh; \
    ln -sfn /opt/grok/bin/grok /usr/local/bin/grok; \
    chmod -R a+rX /opt/grok

COPY codexbar-cli/ /opt/codexbar/
RUN ln -s /opt/codexbar/codexbar /usr/local/bin/codexbar \
 && chmod 0755 /opt/codexbar/CodexBarCLI

COPY seed/config.json /usr/share/codexbar-stack/seed/config.json
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

# The CLIs must not swap their own code between rebuilds.
ENV DISABLE_AUTOUPDATER=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    CODEX_HOME=/home/codexbar/.codex \
    CLAUDE_CONFIG_DIR=/home/codexbar/.claude \
    LUMO_HOME=/home/codexbar/.lumo \
    GROK_HOME=/home/codexbar/.grok \
    XDG_CONFIG_HOME=/home/codexbar/.config \
    XDG_DATA_HOME=/home/codexbar/.local/share \
    HOME=/home/codexbar \
    PATH=/home/codexbar/.local/bin:/usr/local/bin:/usr/bin:/bin

RUN useradd --uid 1000 --create-home --home-dir /home/codexbar --shell /bin/bash codexbar \
 && mkdir -p /home/codexbar/.local/bin /home/codexbar/.config/codexbar \
 && chown -R 1000:1000 /home/codexbar \
 && ln -sfn /opt/codexbar/codexbar /home/codexbar/.local/bin/codexbar

USER 1000
WORKDIR /home/codexbar
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
