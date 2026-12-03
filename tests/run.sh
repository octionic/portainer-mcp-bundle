#!/bin/sh
# Full local test: start the bundle, run e2e, run `up` again (setup must be a no-op),
# restart everything, run e2e again. Usage: tests/run.sh [env-file]  (default tests/env.local)
# Leaves the bundle running; `tests/down.sh` removes it and its test data.
set -eu
cd "$(dirname "$0")/.."
ENV_FILE=${1:-tests/env.local}
export E2E_RESOLVE=${E2E_RESOLVE:-127.0.0.1} E2E_INSECURE_TLS=${E2E_INSECURE_TLS:-1}
dc() { docker compose --env-file "$ENV_FILE" "$@"; }

wait_healthy() {
  i=0
  while [ $i -lt 60 ]; do
    if dc ps --format '{{.Service}} {{.State}} {{.Health}}' | grep -v '^setup ' | awk '$2!="running" || ($3!="" && $3!="healthy")' | grep -q .; then
      i=$((i+1)); sleep 2
    else
      return 0
    fi
  done
  echo "Bundle did not become healthy:"; dc ps
  for svc in $(dc ps -a --format '{{.Service}} {{.State}} {{.Health}}' | awk '$2!="running" || ($3!="" && $3!="healthy") {print $1}'); do
    echo "--- logs: $svc"; dc logs --no-color --tail 30 "$svc" 2>&1 | cut -c1-400
  done
  return 1
}

echo "== first start"; dc up -d --wait --wait-timeout 180 >/dev/null 2>&1 || true; wait_healthy
python3 -I tests/e2e.py "$ENV_FILE"
echo "== second up (setup must not create another key)"; dc up -d >/dev/null 2>&1; wait_healthy
python3 -I tests/e2e.py "$ENV_FILE"
echo "== restart all"; dc restart >/dev/null 2>&1; wait_healthy
python3 -I tests/e2e.py "$ENV_FILE"

if [ "$ENV_FILE" = tests/env.local ]; then echo "== migration"; tests/migration.sh; fi
