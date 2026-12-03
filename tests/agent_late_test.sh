#!/bin/sh
# Fresh install where Portainer starts before its agent is reachable (slow host, slow pull).
# Portainer must stay up, and once the agent runs, the bundle must work end to end.
# Usage: tests/agent_late_test.sh   (uses tests/env.special's project; cleans up after itself)
set -u
cd "$(dirname "$0")/.."
ENVF=tests/env.special
export E2E_RESOLVE=127.0.0.1 E2E_INSECURE_TLS=1
fails=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; fails=$((fails+1)); }
dc() { docker compose --env-file $ENVF "$@"; }

dc down -v >/dev/null 2>&1; rm -rf tests/.run
# Something sits at the agent's address but refuses connections, like an agent still starting.
dc up --no-start >/dev/null 2>&1
AGENT_IP=$(sed -n 's/^AGENT_IP=//p' $ENVF); AGENT_IP=${AGENT_IP:-172.31.250.202}
docker run -d --rm --name agent-placeholder --network "$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' $ENVF)_bundle" \
  --ip "$AGENT_IP" curlimages/curl:8.22.0 sleep 300 >/dev/null
docker start "$(dc ps -aq portainer)" >/dev/null   # directly: compose would also start the agent
sleep 40
st=$(dc ps --format '{{.State}} {{.Health}}' portainer)
[ "$st" = "running healthy" ] && pass "Portainer stays up without its agent ($st)" || fail "Portainer without its agent: $st"

docker rm -f agent-placeholder >/dev/null 2>&1
dc up -d --wait --wait-timeout 180 >/dev/null 2>&1     # now everything, agent included
python3 -I tests/e2e.py $ENVF > tests/.run/agent-late.out 2>&1 && pass "bundle works once the agent is up" \
  || { fail "bundle broken after late agent"; grep FAIL tests/.run/agent-late.out; }
docker rm -f agent-placeholder >/dev/null 2>&1; dc down -v >/dev/null 2>&1; rm -rf tests/.run

echo; [ $fails = 0 ] && echo "agent-late: all checks passed" || echo "agent-late: $fails failed"
exit $fails
