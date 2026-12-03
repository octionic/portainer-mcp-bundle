#!/bin/sh
# Runs the whole suite in all three web-server modes, each from a clean state, and cleans up.
# Needs ports 80/443 free on this machine. Usage: tests/all.sh
set -u
cd "$(dirname "$0")/.."
rc=0
clean() {
  for e in env.local env.special env.traefik-bundled env.traefik-existing; do
    docker compose --env-file tests/$e down -v --remove-orphans >/dev/null 2>&1
  done
  docker compose -f tests/fake-traefik.yaml down >/dev/null 2>&1
  rm -rf tests/.run
}
summary() { grep -E "^(FAIL|==)|checks passed|migration:" "$1"; }
mkdir -p tests/.logs

echo "### Config and version checks"
tests/config_test.sh > tests/.logs/config.log 2>&1 || rc=1; grep -c PASS tests/.logs/config.log | sed 's/$/ config checks passed/'; grep FAIL tests/.logs/config.log
tests/check_versions_test.sh > tests/.logs/versions.log 2>&1 || rc=1; tail -1 tests/.logs/versions.log; grep FAIL tests/.logs/versions.log

clean; echo "### Caddy included";            tests/run.sh tests/env.local > tests/.logs/caddy.log 2>&1 || rc=1; summary tests/.logs/caddy.log
echo "== recovery";  tests/recovery_test.sh > tests/.logs/recovery.log 2>&1 || rc=1; grep -E "^(PASS|FAIL)" tests/.logs/recovery.log
echo "== upgrade";   tests/upgrade_test.sh > tests/.logs/upgrade.log 2>&1 || rc=1; grep -E "^(PASS|FAIL)" tests/.logs/upgrade.log
clean; echo "### Agent starts late"; tests/agent_late_test.sh > tests/.logs/agent-late.log 2>&1 || rc=1; grep -E "^(PASS|FAIL)" tests/.logs/agent-late.log
clean; echo "### Passwords with \$ # \" \\ and spaces"; tests/run.sh tests/env.special > tests/.logs/special.log 2>&1 || rc=1; summary tests/.logs/special.log
clean; echo "### Traefik included";          tests/run.sh tests/env.traefik-bundled > tests/.logs/traefik-bundled.log 2>&1 || rc=1; summary tests/.logs/traefik-bundled.log
clean; echo "### Existing Traefik"
docker compose -f tests/fake-traefik.yaml up -d >/dev/null 2>&1
tests/run.sh tests/env.traefik-existing > tests/.logs/traefik-existing.log 2>&1 || rc=1; summary tests/.logs/traefik-existing.log
clean
echo; [ $rc = 0 ] && echo "ALL MODES PASSED" || echo "SOME MODE FAILED (see tests/.logs/)"
exit $rc
