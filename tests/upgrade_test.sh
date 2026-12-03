#!/bin/sh
# Tests ./upgrade.sh on the local Caddy bundle: backup is made, bundle comes back, e2e passes.
# Usage: tests/upgrade_test.sh   (starts the local bundle if it isn't running; leaves it running)
set -u
cd "$(dirname "$0")/.."
ENVF=tests/env.local
export E2E_RESOLVE=127.0.0.1 E2E_INSECURE_TLS=1
fails=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; fails=$((fails+1)); }
DATA=$(sed -n 's/^DATA_DIR=//p' $ENVF)

docker compose --env-file $ENVF up -d --wait --wait-timeout 180 >/dev/null 2>&1
before=$(ls "$DATA/backups" 2>/dev/null | wc -l | tr -d ' ')

./upgrade.sh --env-file $ENVF --no-pull > tests/.run/upgrade.out 2>&1; rc=$?
[ $rc = 0 ] && pass "upgrade.sh exits 0" || { fail "upgrade.sh exit $rc"; cat tests/.run/upgrade.out; }

after=$(ls "$DATA/backups" 2>/dev/null | wc -l | tr -d ' ')
[ "$after" = $((before+1)) ] && pass "one new backup archive" || fail "backups before=$before after=$after"
latest=$(ls -t "$DATA/backups"/portainer-*.tar.gz 2>/dev/null | head -1)
[ -n "$latest" ] && tar -tzf "$latest" | grep -q "portainer.db" && pass "backup contains portainer.db" || fail "backup missing portainer.db ($latest)"

python3 -I tests/e2e.py $ENVF > tests/.run/upgrade-e2e.out 2>&1 && pass "bundle works after upgrade (e2e)" || { fail "e2e after upgrade"; grep FAIL tests/.run/upgrade-e2e.out; }

echo; [ $fails = 0 ] && echo "upgrade: all checks passed" || echo "upgrade: $fails failed"
exit $fails
