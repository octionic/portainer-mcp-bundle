#!/bin/sh
# Recovery cases on the running local bundle (start it with tests/run.sh first):
#   1. the bundle's API key is deleted in Portainer -> `docker compose up -d` brings Claude's access back
#   2. the agent environment is deleted (e.g. a migrated Portainer that used the socket) -> `up -d` re-adds it
# Usage: tests/recovery_test.sh
set -u
cd "$(dirname "$0")/.."
ENVF=tests/env.local
export E2E_RESOLVE=127.0.0.1 E2E_INSECURE_TLS=1
fails=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; fails=$((fails+1)); }
P=https://portainer.localhost
PW=$(sed -n "s/^ADMIN_PASSWORD=//p" $ENVF)
jwt() { curl -ks "$P/api/auth" -H 'Content-Type: application/json' -d "{\"username\":\"admin\",\"password\":\"$PW\"}" | sed -n 's/.*"jwt":"\([^"]*\)".*/\1/p'; }

# 1. key deleted behind the bundle's back
J=$(jwt)
for id in $(curl -ks "$P/api/users/1/tokens" -H "Authorization: Bearer $J" | tr '{' '\n' | grep '"description":"portainer-mcp-bundle"' | sed -n 's/.*"id":\([0-9]*\).*/\1/p'); do
  curl -ks -X DELETE "$P/api/users/1/tokens/$id" -H "Authorization: Bearer $J" >/dev/null
done
docker compose --env-file $ENVF up -d >/dev/null 2>&1; sleep 25
python3 -I tests/e2e.py $ENVF > tests/.run/recovery1.out 2>&1 && pass "deleted API key: access restored after 'docker compose up -d'" \
  || { fail "deleted API key: access not restored"; grep FAIL tests/.run/recovery1.out; }

# 2. agent environment deleted
J=$(jwt)
for id in $(curl -ks "$P/api/endpoints" -H "Authorization: Bearer $J" | tr '{' '\n' | grep -E '"URL":"tcp://(agent|172\.31\.250\.202|mcpbundle-local-agent):9001"' | sed -n 's/.*"Id":\([0-9]*\).*/\1/p'); do
  curl -ks -X DELETE "$P/api/endpoints/$id" -H "Authorization: Bearer $J" >/dev/null
done
docker compose --env-file $ENVF up -d >/dev/null 2>&1; sleep 10
n=$(curl -ks "$P/api/endpoints" -H "Authorization: Bearer $(jwt)" | grep -oE '"URL":"tcp://(agent|172\.31\.250\.202|mcpbundle-local-agent):9001"' | wc -l | tr -d ' ')
[ "$n" = 1 ] && pass "deleted agent environment: re-added by setup" || fail "deleted agent environment: $n environments point at the agent"

echo; [ $fails = 0 ] && echo "recovery: all checks passed" || echo "recovery: $fails failed"
exit $fails
