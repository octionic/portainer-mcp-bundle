#!/usr/bin/env python3
"""End-to-end check of a running bundle, driven the way Claude drives it.

Usage:  python3 -I tests/e2e.py <env-file>

Reads PORTAINER_DOMAIN, MCP_DOMAIN, ADMIN_PASSWORD, MCP_PASSWORD from the env file.
Test-only knobs (environment): E2E_RESOLVE=127.0.0.1 points both domains at that IP;
E2E_INSECURE_TLS=1 accepts self-signed certificates (local Caddy/Traefik test certs).

Prints one line per check and exits 0 only if every check passed.
Uses only the Python standard library so it runs anywhere.
"""
import base64
import hashlib
import html.parser
import http.cookiejar
import json
import os
import secrets
import socket
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request

WRITE_WORDS = ("Create", "Delete", "Update", "Start", "Stop", "Remove", "Kill", "Restart", "Prune")
CALLBACK = "http://127.0.0.1:9/callback"  # never served: we stop at the redirect


def load_env(path):
    env = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"').strip("'")
    return env


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


class Forms(html.parser.HTMLParser):
    """Collects <form> elements with their inputs."""

    def __init__(self):
        super().__init__()
        self.forms, self._cur = [], None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "form":
            self._cur = {"action": a.get("action", ""), "method": a.get("method", "get").lower(), "inputs": {}}
            self.forms.append(self._cur)
        elif tag == "input" and self._cur is not None and a.get("name"):
            self._cur["inputs"][a["name"]] = a.get("value", "")

    def handle_endtag(self, tag):
        if tag == "form":
            self._cur = None


class Client:
    def __init__(self, insecure):
        ctx = ssl.create_default_context()
        if insecure:
            ctx.check_hostname, ctx.verify_mode = False, ssl.CERT_NONE
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPSHandler(context=ctx),
            urllib.request.HTTPCookieProcessor(self.jar),
            NoRedirect,
        )

    def req(self, method, url, body=None, headers=None):
        """Returns (status, headers, body_text). Never raises on HTTP status."""
        data = body.encode() if isinstance(body, str) else body
        r = urllib.request.Request(url, data=data, method=method, headers=headers or {})
        try:
            with self.opener.open(r, timeout=30) as resp:
                return resp.status, resp.headers, resp.read().decode(errors="replace")
        except urllib.error.HTTPError as e:
            return e.code, e.headers, e.read().decode(errors="replace")


def pkce():
    verifier = base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=").decode()
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    return verifier, challenge


def authorize(c, base, client_id, challenge, password):
    """Walks authorize -> login -> consent until the redirect to CALLBACK. Returns code or None."""
    q = urllib.parse.urlencode({
        "response_type": "code", "client_id": client_id, "redirect_uri": CALLBACK,
        "code_challenge": challenge, "code_challenge_method": "S256", "state": secrets.token_hex(8),
    })
    url, method, body = f"{base}/.idp/auth?{q}", "GET", None
    for _ in range(15):
        status, headers, text = c.req(method, url, body,
                                      {"Content-Type": "application/x-www-form-urlencoded"} if body else None)
        if status in (301, 302, 303, 307):
            url = urllib.parse.urljoin(url, headers["Location"])
            if url.startswith(CALLBACK):
                return urllib.parse.parse_qs(urllib.parse.urlparse(url).query).get("code", [None])[0]
            method, body = "GET", None
            continue
        p = Forms()
        p.feed(text)
        if status != 200 or not p.forms:
            return None
        form = p.forms[0]
        if "password" in form["inputs"] or 'name="password"' in text:
            if "Invalid password" in text:
                return None
            form["inputs"]["password"] = password
        url = urllib.parse.urljoin(url, form["action"] or url)
        method, body = "POST", urllib.parse.urlencode(form["inputs"])
    return None


def mcp_call(c, base, token, payload, session=None):
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if token:
        h["Authorization"] = f"Bearer {token}"
    if session:
        h["Mcp-Session-Id"] = session
    status, headers, text = c.req("POST", f"{base}/mcp", json.dumps(payload), h)
    msg = None
    if status == 200:
        if text.lstrip().startswith("{"):
            msg = json.loads(text)
        else:
            for line in text.splitlines():
                if line.startswith("data:") and line[5:].strip():
                    msg = json.loads(line[5:])
    return status, headers, msg


def main():
    env = load_env(sys.argv[1])
    resolve = os.environ.get("E2E_RESOLVE")
    if resolve:
        names = {env["PORTAINER_DOMAIN"], env["MCP_DOMAIN"]}
        real = socket.getaddrinfo
        socket.getaddrinfo = lambda h, *a, **k: real(resolve if h in names else h, *a, **k)
    c = Client(os.environ.get("E2E_INSECURE_TLS") == "1")
    pbase, mbase = f"https://{env['PORTAINER_DOMAIN']}", f"https://{env['MCP_DOMAIN']}"
    results = []

    def check(name, ok, detail=""):
        results.append(ok)
        print(f"{'PASS' if ok else 'FAIL'}  {name}{'  — ' + detail if detail and not ok else ''}")
        return ok

    try:
        s, _, t = c.req("GET", f"{pbase}/api/system/status")
        check("Portainer answers on HTTPS", s == 200 and "Version" in t, f"status {s}")

        s, h, _ = mcp_call(c, mbase, None, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
        check("MCP without token is refused (401)", s == 401 and "WWW-Authenticate" in h, f"status {s}")

        s, h, _ = mcp_call(c, mbase, "forged." + secrets.token_hex(20) + ".token", {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
        check("MCP with forged token is refused (401)", s == 401, f"status {s}")

        s, _, t = c.req("GET", f"{mbase}/.well-known/oauth-authorization-server")
        meta = json.loads(t) if s == 200 else {}
        check("OAuth metadata published", "registration_endpoint" in meta and "token_endpoint" in meta, f"status {s}")

        s, _, t = c.req("POST", meta.get("registration_endpoint", f"{mbase}/.idp/register"), json.dumps({
            "client_name": "e2e", "redirect_uris": [CALLBACK], "token_endpoint_auth_method": "none",
            "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
        }), {"Content-Type": "application/json"})
        client_id = json.loads(t).get("client_id") if s in (200, 201) else None
        check("Client registration (DCR) works", bool(client_id), f"status {s}: {t[:200]}")

        verifier, challenge = pkce()
        wrong = authorize(Client(os.environ.get("E2E_INSECURE_TLS") == "1"), mbase, client_id, challenge, "wrong-" + secrets.token_hex(6))
        check("Wrong password gets no authorization code", wrong is None)

        code = authorize(c, mbase, client_id, challenge, env["MCP_PASSWORD"])
        check("Correct password gets an authorization code", bool(code))

        s, _, t = c.req("POST", meta.get("token_endpoint", f"{mbase}/.idp/token"), urllib.parse.urlencode({
            "grant_type": "authorization_code", "code": code or "", "redirect_uri": CALLBACK,
            "client_id": client_id or "", "code_verifier": verifier,
        }), {"Content-Type": "application/x-www-form-urlencoded"})
        token = json.loads(t).get("access_token") if s == 200 else None
        check("Code exchanges for an access token", bool(token), f"status {s}: {t[:200]}")

        s, h, msg = mcp_call(c, mbase, token, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "e2e", "version": "1"}}})
        session = h.get("Mcp-Session-Id") if h else None
        check("MCP initialize succeeds with the token", s == 200 and msg and "result" in msg, f"status {s}: {msg}")
        mcp_call(c, mbase, token, {"jsonrpc": "2.0", "method": "notifications/initialized"}, session)

        s, _, msg = mcp_call(c, mbase, token, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}, session)
        names = [t["name"] for t in (msg or {}).get("result", {}).get("tools", [])]
        check("MCP lists tools", len(names) > 0, f"status {s}")
        ro = os.environ.get("E2E_EXPECT_READ_ONLY", "0") == "1"
        writes = [n for n in names if any(w in n for w in WRITE_WORDS)]
        if not ro:
            check("Write access: write tools offered by default", bool(writes), f"{len(names)} tools, none for writing")
        if ro:
            check("Read-only: no write tools offered", not writes, f"write tools: {writes[:5]}")

        envs = []
        for i in range(2):  # first call may be answered with the operating guide (guidance gate)
            s, _, msg = mcp_call(c, mbase, token, {"jsonrpc": "2.0", "id": 10 + i, "method": "tools/call",
                                                   "params": {"name": "EndpointList", "arguments": {}}}, session)
            try:
                envs = json.loads((msg or {})["result"]["content"][0]["text"])
            except (KeyError, IndexError, ValueError, TypeError):
                envs = []
            if isinstance(envs, list) and envs:
                break
        check("MCP reaches Portainer (EndpointList returns an environment)", isinstance(envs, list) and len(envs) > 0, str(msg)[:300])
        env_id = envs[0].get("Id", 1) if isinstance(envs, list) and envs and isinstance(envs[0], dict) else 1

        _, _, m = {}, {}, None
        for i in range(2):  # guidance gate may answer the first call
            _, _, m = mcp_call(c, mbase, token, {"jsonrpc": "2.0", "id": 20 + i, "method": "tools/call", "params": {
                "name": "dockerImagesList", "arguments": {"environmentId": env_id}}}, session)
            if "portainer/agent" in json.dumps(m):
                break
        check("MCP queries Docker live through the agent", "portainer/agent" in json.dumps(m), json.dumps(m)[:300])

        def proxy(method, path, i, select=None):
            m = None
            args = {"environment_id": env_id, "path": path, "method": method}
            if select:  # big hosts exceed the MCP's response cap; ask only for what's needed
                args["select"] = select
            for k in range(2):  # guidance gate may answer the first call
                _, _, m = mcp_call(c, mbase, token, {"jsonrpc": "2.0", "id": i + k, "method": "tools/call", "params": {
                    "name": "docker_proxy", "arguments": args}}, session)
                if "guid" not in json.dumps(m).lower()[:300]:
                    break
            return ((m or {}).get("result") or {}).get("content", [{}])[0].get("text", "")

        listing = proxy("GET", "/containers/json", 40, "[].{Id:Id,Names:Names,Image:Image}")
        check("MCP lists the Docker containers", "portainer/agent" in listing, listing[:300])
        auth_id = ""
        try:
            auth_id = [x["Id"] for x in json.loads(listing) if any("mcp-auth" in n for n in x.get("Names", []))][0]
        except (ValueError, IndexError, KeyError, TypeError):
            pass
        inspect = proxy("GET", f"/containers/{auth_id}/json", 50)
        check("Container settings come back with secret values hidden",
              "PASSWORD=[REDACTED]" in inspect and env["MCP_PASSWORD"] not in inspect, inspect[:200])
        if ro:
            refused = proxy("POST", "/containers/create", 60)
            check("Read-only: raw Docker API refuses a write", "read-only" in refused.lower(), refused[:200])

        prev = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".run", "token-" + env.get("COMPOSE_PROJECT_NAME", "default"))
        old_token = open(prev).read().strip() if os.path.exists(prev) else ""
        if old_token:
            s, _, _ = mcp_call(c, mbase, old_token, {"jsonrpc": "2.0", "id": 30, "method": "initialize", "params": {
                "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "e2e", "version": "1"}}})
            check("Token issued by the previous run still works (Claude stays connected)", s == 200, f"status {s}")
        if token:
            os.makedirs(os.path.dirname(prev), exist_ok=True)
            with open(prev, "w") as f:
                f.write(token)

        s, _, t = c.req("POST", f"{pbase}/api/auth", json.dumps({"username": "admin", "password": env["ADMIN_PASSWORD"]}),
                        {"Content-Type": "application/json"})
        jwt = json.loads(t).get("jwt") if s == 200 else None
        s, _, t = c.req("GET", f"{pbase}/api/users/1/tokens", headers={"Authorization": f"Bearer {jwt}"})
        keys = [k for k in (json.loads(t) if s == 200 else []) if k.get("description") == "portainer-mcp-bundle"]
        check("Exactly one bundle API key exists", len(keys) == 1, f"found {len(keys)} (status {s})")
    except Exception as e:  # a crash is a failed run, reported plainly
        check("e2e run completed without error", False, repr(e))

    print(f"\n{sum(results)}/{len(results)} checks passed")
    sys.exit(0 if results and all(results) else 1)


if __name__ == "__main__":
    main()
