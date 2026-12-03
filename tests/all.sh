#!/bin/sh
# Runs the whole suite in all three web-server modes, each from a clean state, and cleans up.
# Needs ports 80/443 free on this machine. Usage: tests/all.sh
set -u
cd "$(dirname "$0")/.."
rc=0
clean() {
  for e in env.local env.traefik-bundled env.traefik-existing; do
    docker compose --env-file tests/$e down -v --remove-orphans >/dev/null 2>&1
  done
  docker compose -f tests/fake-traefik.yaml down >/dev/null 2>&1
  rm -rf tests/.run
}
summary() { grep -E "^(FAIL|==)|checks passed|migration:" "$1"; }
mkdir -p tests/.logs

clean; echo "### Caddy included";            tests/run.sh tests/env.local > tests/.logs/caddy.log 2>&1 || rc=1; summary tests/.logs/caddy.log
clean; echo "### Traefik included";          tests/run.sh tests/env.traefik-bundled > tests/.logs/traefik-bundled.log 2>&1 || rc=1; summary tests/.logs/traefik-bundled.log
clean; echo "### Existing Traefik"
docker compose -f tests/fake-traefik.yaml up -d >/dev/null 2>&1
tests/run.sh tests/env.traefik-existing > tests/.logs/traefik-existing.log 2>&1 || rc=1; summary tests/.logs/traefik-existing.log
clean
echo; [ $rc = 0 ] && echo "ALL MODES PASSED" || echo "SOME MODE FAILED (see tests/.logs/)"
exit $rc
