#!/usr/bin/env python3
"""Finds the Portainer LTS version and whether a matching Portainer MCP exists.

Portainer, its agent and the MCP must move together: the MCP's major.minor must equal
Portainer's. This looks up the exact version behind `portainer/portainer-ce:lts` and the
`portainer/portainer-mcp:<major.minor>` tag, compares them with the pins in compose.yaml
and, with --apply, rewrites the pins (never downgrading).

Prints one line:  PORTAINER=<x.y.z> MCP=<x.y> CURRENT=<x.y.z>/<x.y> STATUS=<status>
Exit codes: 0 = up-to-date / update (applied or available) / ahead, 1 = error,
            2 = new LTS exists but no MCP for it yet (nothing changed).

HUB_FIXTURES=<prefix> reads Docker Hub answers from <prefix>.<key>.json files (tests).
"""
import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

HUB = "https://hub.docker.com/v2/repositories"
EXACT = re.compile(r"^\d+\.\d+\.\d+$")
PIN_P = re.compile(r"(PORTAINER_VERSION:-)(\d+\.\d+\.\d+)")
PIN_M = re.compile(r"(MCP_VERSION:-)(\d+\.\d+)")


def hub(key, path):
    """Docker Hub JSON for `path`, or None on 404. `key` names the fixture file."""
    fixtures = os.environ.get("HUB_FIXTURES")
    if fixtures:
        f = f"{fixtures}.{key}.json"
        return json.load(open(f)) if os.path.exists(f) else None
    try:
        with urllib.request.urlopen(f"{HUB}/{path}", timeout=30) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


def amd64_digest(images):
    for i in images or []:
        if i.get("os") == "linux" and i.get("architecture") == "amd64":
            return i.get("digest")
    return None


def vtuple(v):
    return tuple(int(x) for x in v.split("."))


def lts_version():
    lts = hub("portainer-ce.lts", "portainer/portainer-ce/tags/lts")
    digest = amd64_digest((lts or {}).get("images"))
    if not digest:
        raise RuntimeError("could not read the portainer-ce:lts tag")
    tags = hub("portainer-ce.list", "portainer/portainer-ce/tags?page_size=100&ordering=last_updated")
    for t in (tags or {}).get("results", []):
        if EXACT.match(t["name"]) and amd64_digest(t.get("images")) == digest:
            return t["name"]
    raise RuntimeError("no exact version tag matches portainer-ce:lts")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--compose", default="compose.yaml")
    ap.add_argument("--apply", action="store_true", help="rewrite the pins in --compose")
    a = ap.parse_args()

    text = open(a.compose).read()
    cur_p, cur_m = PIN_P.search(text), PIN_M.search(text)
    if not cur_p or not cur_m:
        print(f"error: no PORTAINER_VERSION/MCP_VERSION pins found in {a.compose}", file=sys.stderr)
        return 1
    cur_p, cur_m = cur_p.group(2), cur_m.group(2)

    try:
        new_p = lts_version()
        new_m = ".".join(new_p.split(".")[:2])
        has_mcp = hub(f"portainer-mcp.{new_m}", f"portainer/portainer-mcp/tags/{new_m}") is not None
    except Exception as e:  # network or Docker Hub format problem
        print(f"error: {e}", file=sys.stderr)
        return 1

    if vtuple(new_p) == vtuple(cur_p):
        status, rc = "up-to-date", 0
    elif vtuple(new_p) < vtuple(cur_p):
        status, rc = "ahead", 0
    elif not has_mcp:
        status, rc = "no-mcp", 2
    else:
        status, rc = ("updated" if a.apply else "update-available"), 0
        if a.apply:
            text = PIN_P.sub(lambda m: m.group(1) + new_p, text)
            text = PIN_M.sub(lambda m: m.group(1) + new_m, text)
            with open(a.compose, "w") as f:
                f.write(text)

    print(f"PORTAINER={new_p} MCP={new_m} CURRENT={cur_p}/{cur_m} STATUS={status}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
