#!/bin/sh
# Migration test: start the core bundle (no web server) on a COPY of an existing Portainer
# data folder, the way someone moving their old Portainer into the bundle would.
#   1. wrong ADMIN_PASSWORD -> setup fails with a clear message, the login proxy never starts
#   2. right ADMIN_PASSWORD -> setup succeeds and leaves exactly one bundle API key
# Needs tests/run.sh to have run first (it copies tests/.run/data/portainer).
# Usage: tests/migration.sh
set -eu
cd "$(dirname "$0")/.."
SRC=tests/.run/data/portainer
[ -d "$SRC" ] || { echo "run tests/run.sh first"; exit 1; }
MIG=tests/.run/migration
ENVF=$MIG/env
GOOD=$(sed -n 's/^ADMIN_PASSWORD=//p' tests/env.local)
fails=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; fails=$((fails+1)); }

write_env() {
  cat > "$ENVF" <<EOF
COMPOSE_PROJECT_NAME=mcpbundle-migration
COMPOSE_FILE=compose.yaml
PORTAINER_DOMAIN=portainer.localhost
MCP_DOMAIN=mcp.localhost
ADMIN_PASSWORD=$1
MCP_PASSWORD=migration-test-password-123
MCP_GATE_TOKEN=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210
DATA_DIR=./$MIG/data
BUNDLE_SUBNET=172.31.251.0/24
BUNDLE_IP_RANGE=172.31.251.0/25
MCP_AUTH_IP=172.31.251.200
MCP_IP=172.31.251.201
AGENT_IP=172.31.251.202
AGENT_NAME=mcpbundle-migration-agent
EOF
}
dc() { docker compose --env-file "$ENVF" "$@"; }

docker compose --env-file tests/env.local stop portainer >/dev/null 2>&1   # consistent copy
rm -rf "$MIG"; mkdir -p "$MIG/data"; cp -R "$SRC" "$MIG/data/portainer"
docker compose --env-file tests/env.local start portainer >/dev/null 2>&1

write_env "not-the-old-password-123"
dc up -d >/dev/null 2>&1 || true
dc wait setup >/dev/null 2>&1 || true
code=$(docker inspect -f '{{.State.ExitCode}}' "$(dc ps -aq setup)")
[ "$code" = 1 ] && pass "wrong admin password: setup exits 1" || fail "wrong admin password: setup exit code $code"
dc logs setup 2>&1 | grep -q "ADMIN_PASSWORD in .env must be" && pass "wrong admin password: message tells the user what to fix" || fail "no clear message in setup logs"
[ -z "$(dc ps -q mcp-auth)" ] && pass "wrong admin password: login proxy not started" || fail "login proxy started anyway"
dc down >/dev/null 2>&1

write_env "$GOOD"
dc up -d --wait --wait-timeout 180 >/dev/null 2>&1 && pass "right admin password: bundle starts healthy" || fail "bundle did not start healthy"
K=$(cat "$MIG/data/setup/api-key" 2>/dev/null || true)
n=$(dc exec -T mcp-auth curl -fsS -H "X-API-KEY: $K" http://portainer:9000/api/users/1/tokens 2>/dev/null | grep -o '"description":"portainer-mcp-bundle"' | wc -l | tr -d ' ')
[ "$n" = 1 ] && pass "migrated data: exactly one bundle API key" || fail "migrated data: $n bundle API keys"
urls=$(dc exec -T mcp-auth curl -fsS -H "X-API-KEY: $K" http://portainer:9000/api/endpoints 2>/dev/null | grep -o '"URL":"[^"]*"' | tr '\n' ' ')
echo "$urls" | grep -q '"URL":"tcp://mcpbundle-migration-agent:9001"' && pass "migrated data: environment points at this bundle's agent" || fail "migrated data: environments $urls"
dc down -v >/dev/null 2>&1; rm -rf "$MIG"

echo; [ $fails = 0 ] && echo "migration: all checks passed" || echo "migration: $fails check(s) failed"
exit $fails
