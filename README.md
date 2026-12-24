# CodexBar stack (containerized backend, host-side window)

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
~/.local/share/codexbar-stack/codexbar-auth codex <name>    # one ChatGPT home per account
~/.local/share/codexbar-stack/codexbar-auth claude
~/.local/share/codexbar-stack/codexbar-auth grok

printf '%s' 'sk-...' | .../codexbar-auth key openai        # org admin key
printf '%s' 'sk-...' | .../codexbar-auth key venice
printf '%s' '...'    | .../codexbar-auth cookie claudeplatform
printf '%s' '...'    | .../codexbar-auth cookie mistral
printf '%s' '...'    | .../codexbar-auth cookie perplexity
printf '%s' '...'    | .../codexbar-auth cookie grok        # instead of `grok login`
printf '%s' '...'    | .../codexbar-auth cookie lumo
```

Each ChatGPT account needs its own home and its own `codex login`; a home is
registered in `codexProfileHomePaths` the first time you sign in with it.

`set-api-key` overwrites the provider key, so a second OpenAI org key only stays
separate as a token account. If the dashboard shows one OpenAI card, that is why.

## Known limits

- **No tray, no Quick View, no Settings UI.** Config is CLI-only, by design.
- The served dashboard cannot draw API balances, so the window carries a **Spend** strip fed
  by loopback `/usage` and a local balances feed (`codexbar-balances.service`, port 8099).
  It shows balances only, in three sections: API Reserves, Subscription Usage Credits, Miscellaneous Additional Credits.
- Card titles, strip rows and provider names come from runtime tables outside the repo
  (in `~/.local/share/codexbar-stack`): `labels.tsv` (email, card title, strip row;
  row order sets the Codex card order), `claude-seats.tsv` (email, card title for the
  cswap slots) and `openai-orgs.tsv`.
- `venice` needs `~/.local/share/codexbar-stack/venice.session`: line 1 the Clerk session
  id, line 2 the `__client` and `__client_uat` cookies. The feed mints a 60-second token per
  request and reads `bundledCredits` from `/api/user/session`; plan credits, not API USD.
- `perplexity` and `venice` are disabled as providers: their cards are broken or fake, so the
  feed serves their balances instead. Their credentials stay in the config for that reason;
  do not delete them. `openai` is disabled too; balances come from `openai-orgs.tsv`.
- API balances for OpenAI orgs come from a browser session token, because every API key
  type is refused (`sk-admin-` gets org usage, `sk-svcacct-` and `at-` get neither). Put
  `label<TAB>sess-...<TAB>org-...` lines in `~/.local/share/codexbar-stack/openai-orgs.tsv`
  (`0600`); the launcher passes them to the window, which calls `credit_grants` directly.
- **Sign out** in the page clears the injected token; relaunch `codexbar-ui`.
- Cookies sit in the config inside the volume. `claudeplatform` and `mistral` have
  no durable alternative; `venice` uses the Admin key because its Clerk cookie
  expires in about 60 seconds.
- Extra Claude accounts are cookies rather than claude-swap slots.
- A Claude `setup-token` value is inference-scoped, so `/usage` reports "No usage
  limits to show for this sign-in" and CodexBar cannot read quota from it. Use a
  full `/login` instead; `claude-token` is only useful for spend, not quota.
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
