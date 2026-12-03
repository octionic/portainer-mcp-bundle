#!/bin/sh
# Each required .env value, when empty, must stop `docker compose` with a message naming it.
# Usage: tests/config_test.sh
set -u
cd "$(dirname "$0")/.."
T=$(mktemp); trap 'rm -f "$T"' EXIT
fails=0
for v in PORTAINER_DOMAIN MCP_DOMAIN ACME_EMAIL ADMIN_PASSWORD MCP_PASSWORD MCP_GATE_TOKEN; do
  sed "s/^$v=.*/$v=/" tests/env.local > "$T"
  out=$(docker compose --env-file "$T" config -q 2>&1) && { echo "FAIL  empty $v accepted"; fails=$((fails+1)); continue; }
  echo "$out" | grep -q "set $v in .env" && echo "PASS  empty $v rejected with a clear message" || { echo "FAIL  empty $v: unclear message: $out"; fails=$((fails+1)); }
done
docker compose --env-file tests/env.local config -q && echo "PASS  complete .env accepted" || { echo "FAIL  complete .env rejected"; fails=$((fails+1)); }
exit $fails
