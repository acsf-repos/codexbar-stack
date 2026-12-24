#!/usr/bin/env python3
"""Loopback balances feed for providers the dashboard cannot draw.

Serves GET /balances.json on 127.0.0.1:8099 with rows:
  {"who": "...", "amount": "..."}
Credentials are read from the container config; nothing leaves the host except
the upstream calls themselves.
"""
import base64
import json
import os
import re
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CACHE_TTL = 60
_cache = {"at": 0, "body": b"[]"}
_lock = threading.Lock()

UA = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36")


def config():
    out = subprocess.run(["podman", "exec", "codexbar", "codexbar", "config",
                          "dump", "--show-secrets"], capture_output=True, timeout=20)
    return {p["id"]: p for p in json.loads(out.stdout)["providers"]}


def get(url, headers, timeout=20):
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, r.read()


def perplexity(cfg):
    p = cfg.get("perplexity") or {}
    ck = p.get("cookieHeader") or ""
    if not ck:
        return None
    # Cloudflare rejects the full browser cookie jar from curl; the session token
    # alone passes. Keep the stored header but send only that pair.
    m = re.search(r"__Secure-next-auth\.session-token=[^;\s]+", ck)
    if not m:
        return ("Perplexity", "no session token")
    headers = {
        "Cookie": m.group(0), "User-Agent": UA, "Accept": "*/*",
        "Accept-Language": "en-US,en;q=0.5", "Referer": "https://www.perplexity.ai/",
        "Origin": "https://www.perplexity.ai", "Sec-Fetch-Dest": "empty",
        "Sec-Fetch-Mode": "cors", "Sec-Fetch-Site": "same-origin",
    }
    try:
        status, body = get("https://www.perplexity.ai/rest/billing/quota"
                           "?version=2.18&source=default", headers)
    except urllib.error.HTTPError as e:
        return ("Perplexity", "HTTP %d" % e.code)
    if status != 200:
        return ("Perplexity", "HTTP %d" % status)
    d = json.loads(body)
    used = d.get("percent_used")
    if not isinstance(used, (int, float)):
        return ("Perplexity", "no quota reported")
    left = max(0.0, 100.0 - float(used))
    reset = (d.get("reset_date") or "")[:10]
    who = "Perplexity Subscription - Edu Pro Tier"
    tail = (" - Resets " + reset) if reset else ""
    return (who, "%.0f%% Weekly Left%s" % (left, tail))


def venice(cfg):
    """Plan credits only. Clerk JWTs live 60s, so mint one per request."""
    path = os.path.expanduser("~/.local/share/codexbar-stack/venice.session")
    try:
        sess, cookie = open(path).read().split("\n", 1)
        sess, cookie = sess.strip(), cookie.strip()
    except Exception:
        return ("Venice", "no session")
    body = b"organization_id=&tab_state=visible"
    req = urllib.request.Request(
        "https://clerk.venice.ai/v1/client/sessions/" + sess +
        "/tokens?__clerk_api_version=2026-11-18", data=body,
        headers={"Cookie": cookie, "Content-Type": "application/x-www-form-urlencoded",
                 "User-Agent": UA, "Origin": "https://venice.ai",
                 "Referer": "https://venice.ai/"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            jwt = json.loads(r.read())["jwt"]
    except Exception:
        return ("Venice", "token mint failed")
    try:
        status, raw = get("https://outerface.venice.ai/api/user/session",
                          {"Authorization": "Bearer " + jwt, "User-Agent": UA,
                           "Origin": "https://venice.ai"})
    except urllib.error.HTTPError as e:
        return ("Venice", "HTTP %d" % e.code)
    if status != 200:
        return ("Venice", "HTTP %d" % status)
    claims = json.loads(raw).get("token", "").split(".")
    if len(claims) < 2:
        return ("Venice", "unreadable")
    pad = claims[1] + "=" * (-len(claims[1]) % 4)
    c = json.loads(base64.urlsafe_b64decode(pad))
    credits = c.get("bundledCredits")
    if not isinstance(credits, (int, float)):
        return ("Venice", "no plan credits")
    return ("Venice.AI Subscription - Max Tier", "{:,} Credits Remaining".format(int(credits)))


def grok(cfg):
    p = cfg.get("grok") or {}
    try:
        out = subprocess.run(["podman", "exec", "codexbar", "codexbar", "usage",
                              "--provider", "grok", "--json"],
                             capture_output=True, timeout=90)
        d = json.loads(out.stdout)[0]
    except Exception:
        return None
    if d.get("error"):
        return None
    u = d.get("usage") or {}
    for w in (u.get("primary"), u.get("secondary")):
        if w and isinstance(w.get("usedPercent"), (int, float)):
            reset = (w.get("resetsAt") or "")[:10]
            tail = (" - Resets " + reset) if reset else ""
            return ("Grok Subscription - Free Tier", "%.0f%% Weekly Left%s" % (100 - w["usedPercent"], tail))
    return None


def usage_entries():
    try:
        status, body = get("http://127.0.0.1:8080/usage", {"User-Agent": UA})
        return json.loads(body)
    except Exception:
        return []


def openai_balances():
    out = []
    path = os.path.expanduser("~/.local/share/codexbar-stack/openai-orgs.tsv")
    try:
        lines = [l.rstrip("\n").split("\t") for l in open(path) if "\t" in l]
    except Exception:
        return out
    for parts in lines:
        if len(parts) < 3:
            continue
        label, sess, org = parts[0], parts[1], parts[2]
        try:
            status, body = get("https://api.openai.com/v1/dashboard/billing/credit_grants",
                               {"Authorization": "Bearer " + sess,
                                "openai-organization": org, "User-Agent": UA})
            if status == 200:
                avail = float(json.loads(body).get("total_available"))
                out.append({"who": label, "amount": "$%.2f Remaining" % avail})
            else:
                out.append({"who": label, "amount": "HTTP %d" % status})
        except urllib.error.HTTPError as e:
            out.append({"who": label, "amount": "$%.2f Remaining" % 0 if False else "HTTP %d" % e.code})
        except Exception:
            out.append({"who": label, "amount": "unavailable"})
    return out


def build():
    api, subs, misc = [], [], []
    try:
        cfg = config()
    except Exception:
        cfg = {}
    api.extend(openai_balances())
    for e in usage_entries():
        u = e.get("usage") or {}
        pc = u.get("providerCost") or {}
        bal = pc.get("balance")
        if e.get("provider") == "claudeplatform" and isinstance(bal, (int, float)):
            api.append({"who": "Anthropic API - Business Org - Adams Agents",
                        "amount": "$%.2f Remaining" % bal})
        if e.get("provider") == "codex" and isinstance(bal, (int, float)):
            email = e.get("account") or ""
            name = label_map(2).get(email, email)
            if name:
                misc.append({"who": name, "amount": "%.0f Credits Remaining" % bal})
    for fn in (venice, perplexity, grok):
        try:
            r = fn(cfg)
        except Exception:
            r = None
        if r:
            subs.append({"who": r[0], "amount": r[1]})
    return [
        {"title": "API Reserves", "lines": align_lines(api)},
        {"title": "Subscription Usage Credits", "lines": align_lines(subs)},
        {"title": "Miscellaneous Additional Credits", "lines": align_lines(misc)},
    ]


def align_lines(rows):
    """Pad the ' - '-separated fields so columns start at the same position."""
    split = [r["who"].split(" - ") for r in rows]
    ncols = max((len(x) for x in split), default=0)
    widths = [max((len(x[i]) for x in split if len(x) > i), default=0) for i in range(ncols)]
    out = []
    for cells, r in zip(split, rows):
        parts = [cells[i].ljust(widths[i]) for i in range(len(cells))]
        out.append(("  ".join(parts) + "  " if parts else "") + r["amount"])
    return out


UPSTREAM = "http://127.0.0.1:8080"
STATE = os.path.expanduser("~/.local/share/codexbar-stack")
LABEL_FILE = os.path.join(STATE, "labels.tsv")
SEAT_FILE = os.path.join(STATE, "claude-seats.tsv")


def claude_seat_names():
    """email<TAB>card title, kept outside the repo so no emails ship with it."""
    out = {}
    try:
        for line in open(SEAT_FILE):
            if "\t" in line:
                k, v = line.rstrip("\n").split("\t", 1)
                if k and v:
                    out[k] = v
    except Exception:
        pass
    return out


def label_map(column=1):
    """column 1 = card title, 2 = strip row (used for /usage responses)."""
    out = {}
    try:
        for line in open(LABEL_FILE):
            if "\t" in line:
                parts = line.rstrip("\n").split("\t")
                if len(parts) > column and parts[column]:
                    out[parts[0]] = parts[column]
    except Exception:
        pass
    return out


def rewrite(body: bytes, ctype: str, path: str = "") -> bytes:
    if not any(t in ctype for t in ("text/html", "application/json", "text/javascript")):
        return body
    text = body.decode("utf-8", "replace")
    route = path.split("?")[0].rstrip("/")
    col = 2 if route == "/usage" else 1
    if route == "/dashboard/v1/snapshot" and "application/json" in ctype:
        try:
            d = json.loads(text)
            # Claude Platform's percent bar duplicates the API reserve shown in the
            # strip, so the card is dropped from the snapshot.
            d["providers"] = [p for p in d.get("providers", []) if p.get("id") != "claudeplatform"]
            order = {"codex": 0, "claude": 1, "mistral": 2, "grok": 3}
            d["providers"].sort(key=lambda p: order.get(p.get("id"), 9))
            for p in d.get("providers", []):
                if p.get("id") == "mistral" and isinstance(p.get("display"), dict):
                    p["display"]["sortKey"] = 30
                if p.get("id") == "codex":
                    # Card order follows the row order of labels.tsv.
                    pref = [k for k in label_map(1) if "@" in k]
                    acc = p.get("accounts") or []
                    acc.sort(key=lambda a: pref.index((a.get("identity") or {}).get("accountEmail")
                                                      or a.get("label"))
                             if ((a.get("identity") or {}).get("accountEmail") or a.get("label")) in pref else 99)
                    p["accounts"] = acc
                # the "Codex local spend" card has nothing to scan in the container
                if p.get("id") in ("codex", "claude"):
                    p["cost"] = None
                # Claude accounts share an email domain with Codex seats, so the
                # flat text map would mislabel them; name them structurally first.
                if p.get("id") == "claude":
                    for a in p.get("accounts") or []:
                        email = (a.get("identity") or {}).get("accountEmail") or a.get("label") or ""
                        name = claude_seat_names().get(email)
                        if name:
                            a["label"] = name
                            if isinstance(a.get("identity"), dict):
                                a["identity"]["accountEmail"] = name
            text = json.dumps(d)
        except Exception:
            pass
    for k, v in label_map(col).items():
        text = text.replace(k, v)
    return text.encode()


class Handler(BaseHTTPRequestHandler):
    """Serves /balances.json; proxies everything else to the codexbar server
    and rewrites account labels so cards read the friendly names."""

    def log_message(self, *a):
        pass

    def do_GET(self):
        if self.path.split("?")[0] == "/balances.json":
            return self.balances()
        self.forward("GET")

    def do_HEAD(self):
        self.forward("HEAD")

    def do_POST(self):
        self.forward("POST")

    def balances(self):
        with _lock:
            if time.time() - _cache["at"] > CACHE_TTL:
                _cache["body"] = json.dumps(build()).encode()
                _cache["at"] = time.time()
            body = _cache["body"]
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def forward(self, method):
        length = int(self.headers.get("Content-Length") or 0)
        payload = self.rfile.read(length) if length else None
        req = urllib.request.Request(UPSTREAM + self.path, data=payload, method=method)
        for h, v in self.headers.items():
            if h.lower() not in ("host", "content-length", "connection"):
                req.add_header(h, v)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                body, status, ctype, hdrs = r.read(), r.status, r.headers.get("Content-Type", ""), r.headers
        except urllib.error.HTTPError as e:
            body, status, ctype, hdrs = e.read(), e.code, e.headers.get("Content-Type", ""), e.headers
        body = rewrite(body, ctype, self.path)
        self.send_response(status)
        for h, v in hdrs.items():
            if h.lower() not in ("content-length", "transfer-encoding", "content-encoding", "connection"):
                self.send_header(h, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if method != "HEAD" and body:
            self.wfile.write(body)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8099), Handler).serve_forever()
