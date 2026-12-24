#!/bin/bash
# Credential entry. Every secret arrives on stdin, never in argv.
#   codexbar-auth codex premium|standard|personal   ChatGPT OAuth into a dedicated home
#   codebar-auth claude                             Anthropic login
#   codexbar-auth claude-add                         Add another Claude seat via cswap
#   codexbar-auth claude-list                        List cswap slots
#   codexbar-auth claude-token                       Anthropic long-lived token on stdin
#   codexbar-auth grok                              Grok login
#   codexbar-auth lumo                              Lumo file login (optional)
#   codexbar-auth key <provider> <label>            API key on stdin
#   codexbar-auth cookie <provider> [label]         cookie header on stdin
#   codexbar-auth status                            redacted config
set -euo pipefail
c() { podman exec -it codexbar "$@"; }
ct() { podman exec -i codexbar "$@"; }

cfg=/home/codexbar/.config/codexbar/config.json

register_home() { # $1 = absolute container path
  ct python3 - "$1" <<'PY'
import json, os, sys
path = "/home/codexbar/.config/codexbar/config.json"
p = "/" + sys.argv[1].lstrip("/")
c = json.load(open(path))
provs = c.setdefault("providers", [])
e = next((x for x in provs if x.get("id") == "codex"), None)
if e is None:
    e = {"id": "codex", "enabled": True, "source": "oauth"}
    provs.append(e)
homes = e.setdefault("codexProfileHomePaths", [])
if p not in homes:
    homes.append(p)
os.makedirs("/home/codexbar/.config/codexbar", exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(c, f, indent=2)
os.chmod(tmp, 0o600)
os.replace(tmp, path)
print("registered " + p)
PY
}

case "${1:-}" in
  codex)
    name="${2:?premium|standard|personal}"
    home="/home/codexbar/.codex-$name"
    ct mkdir -p "$home"
    echo "==> ChatGPT sign-in for seat: $name"
    c env "CODEX_HOME=$home" codex login
    register_home "$home"
    systemctl --user restart codexbar.service
    ;;
  claude)
    echo "==> Anthropic sign-in: finish /login in the CLI, or pipe a token into 'claude-token'"
    c claude
    ;;
  claude-add)
    echo "==> Other Claude seat: finish the sign-in in the browser (keep the existing seat active)"
    c cswap login
    ;;
  claude-list)
    ct cswap list
    ;;
  claude-token)
    tok=$(cat)
    [ -n "$tok" ] || { echo "no token on stdin" >&2; exit 1; }
    state="${XDG_DATA_HOME:-$HOME/.local/share}/codexbar-stack"
    umask 077
    printf 'CLAUDE_OAUTH_TOKEN=%s\n' "$tok" > "$state/claude.env"
    chmod 0600 "$state/claude.env"
    systemctl --user restart codexbar.service
    echo "stored CLAUDE_OAUTH_TOKEN and restarted"
    ;;
  grok)
    echo "==> Grok sign-in (device code)"
    c grok login --device-auth
    ;;
  lumo)
    echo "==> Lumo sign-in"
    c lumo login
    ;;
  key)
    prov="${2:?provider}"; label="${3:-}"
    if [ -n "$label" ]; then
      # A labelled key becomes an extra token account, so it does not overwrite
      # the provider's main key. set-api-key cannot express this.
      tok=$(cat)
      [ -n "$tok" ] || { echo "no key on stdin" >&2; exit 1; }
      ct python3 - "$prov" "$label" "$tok" <<'PY'
import json, os, sys, time, uuid
prov, label, tok = sys.argv[1], sys.argv[2], sys.argv[3]
path = "/home/codexbar/.config/codexbar/config.json"
c = json.load(open(path))
e = next(x for x in c["providers"] if x["id"] == prov)
ta = e.get("tokenAccounts") or {"version": 1, "activeIndex": 0, "accounts": []}
ta.setdefault("accounts", [])
# The provider-level key is ignored once token accounts exist, so migrate it in.
if e.get("apiKey") and not ta["accounts"]:
    ta["accounts"].append({"id": str(uuid.uuid4()), "label": "Primary key",
                           "token": e["apiKey"], "addedAt": int(time.time())})
ta["accounts"].append({
    "id": str(uuid.uuid4()),
    "label": label,
    "token": tok,
    "addedAt": int(time.time()),
})
e["tokenAccounts"] = ta
tmp = path + ".tmp"
json.dump(c, open(tmp, "w"), indent=2)
os.chmod(tmp, 0o600)
os.replace(tmp, path)
print("added token account " + repr(label) + " for " + prov)
PY
      systemctl --user restart codexbar.service
    else
      ct codexbar config set-api-key --provider "$prov" --stdin
    fi
    ;;
  cookie)
    prov="${2:?provider}"; label="${3:-}"
    ct codexbar config set-cookie --provider "$prov" --stdin
    ;;
  status)
    ct codexbar config dump
    ;;
  *)
    sed -n '2,11p' "$0"
    exit 2
    ;;
esac
