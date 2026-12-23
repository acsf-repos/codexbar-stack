# CodexBar stack (containerized backend, host-side window)

Lives at `~/Projects/openchamber/codexbar-stack`; the workstation knowledge base
(`~/Projects/openchamber/local-workstation`) only references it in its logs.

Provider quota and API-spend dashboard with every provider CLI inside a rootless
Podman container. The host runs only: this directory's scripts, the systemd user
unit, and a Qt WebEngine window pointed at `127.0.0.1:8080`.

## Why this shape

CodexBar's CLIs are full agent runtimes. Boxed here they cannot read `~/.ssh`,
your dotfiles, your projects or `/etc`, cannot `sudo`, cannot install packages,
and cannot self-update. The only host path they touch is the `codexbar-home`
volume. The UI is a WebEngine shell because the Qt app would drag the Wayland
socket, D-Bus and a tray host into the container.

Container: `--read-only`, `--cap-drop all` (verified zero CapEff), `--tmpfs /tmp`,
`--pids-limit 512`, `--memory 4g`, `--security-opt no-new-privileges`,
`--userns keep-id`, single volume, `--network host` (needed for the
`127.0.0.1:1455` OAuth callback; the server itself binds loopback only).

## Files

| File | Role |
|---|---|
| `Containerfile` | Fedora 45 + pinned `codex`, `claude`, `codexbar` CLI |
| `pins.env` | Versions and the CLI tarball SHA-256 |
| `build.sh` | Verifies the download, then builds |
| `codexbar.container` | Quadlet: volume, hardening, health check |
| `install.sh` | Builds, seeds, installs units/launcher, starts |
| `wrapper/codexbar.qml` | Window; off-the-record WebEngine profile |
| `wrapper/codexbar-ui.sh` | Launcher: ensure service, wait for health, run window |
| `codexbar-auth.sh` | Credential entry (all secrets on stdin) |
| `codexbar-notify.sh` | Threshold notifier (dashboard has no D-Bus) |
| `backup.sh` / `restore.sh` | Volume export / import |
| `uninstall.sh` | Removal; `--purge` also drops volume and image |

## Install

```sh
./install.sh          # or ./install.sh --build to force a rebuild
```

Then `codexbar-ui` or the **CodexBar** menu entry.

## Credentials

Everything enters on stdin; nothing appears in argv.

```sh
~/.local/share/codexbar-stack/codexbar-auth codex premium   # ChatGPT OAuth
~/.local/share/codexbar-stack/codexbar-auth codex standard
~/.local/share/codexbar-stack/codexbar-auth codex personal
~/.local/share/codexbar-stack/codexbar-auth claude          # seat A only
~/.local/share/codexbar-stack/codexbar-auth grok

printf '%s' 'sk-...' | .../codexbar-auth key openai        # business org admin
printf '%s' 'sk-...' | .../codexbar-auth key openai        # personal org admin (second account)
printf '%s' 'sk-...' | .../codexbar-auth key venice
printf '%s' '...'    | .../codexbar-auth cookie claudeplatform
printf '%s' '...'    | .../codexbar-auth cookie mistral
printf '%s' '...'    | .../codexbar-auth cookie perplexity
printf '%s' '...'    | .../codexbar-auth cookie grok        # instead of `grok login`
printf '%s' '...'    | .../codexbar-auth cookie lumo
```

Per-seat ChatGPT OAuth needs one `codex login` per home; the three homes are
already created and registered in `codexProfileHomePaths`.

Second OpenAI org key: `set-api-key` overwrites the provider key, so the second
key only stays separate if you add it as a token account. If the dashboard shows
one OpenAI card, that is why.

## Known limits

- **No tray, no Quick View, no Settings UI.** Config is CLI-only, by design.
- **Sign out** in the page clears the injected token; relaunch `codexbar-ui`.
- Cookies sit in the config inside the volume. `claudeplatform` and `mistral` have
  no durable alternative; `venice` uses the Admin key because its Clerk cookie
  expires in about 60 seconds.
- Claude seat B is a cookie, not a slot (cswap deliberately omitted).
- `lumo` needs the Lumo file login or a cookie; the CLI is not in the image, so the
  file login requires adding it.
- The window's taskbar identity is `qml`, not CodexBar.

## Rebuild cadence

Nothing updates itself. When a provider breaks, bump `CODEX_CLI_VERSION` /
`CLAUDE_CLI_VERSION` / `CODEXBAR_VERSION` (with its new SHA-256) in `pins.env`,
then `./install.sh --build`. `GET /health` reports the running version.

## Backup, restore, remove

```sh
~/.local/share/codexbar-stack/backup              # tarball outside the repo
~/.local/share/codexbar-stack/restore <tarball>
./uninstall.sh                                    # keeps the volume
./uninstall.sh --purge                            # drops volume and image
```
