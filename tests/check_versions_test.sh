#!/bin/sh
# Tests scripts/check_versions.py. Offline cases use tests/fixtures/hub; one live case hits Docker Hub.
# Usage: tests/check_versions_test.sh
set -u
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fails=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1 — $2"; fails=$((fails+1)); }
pins() { grep -oE 'PORTAINER_VERSION:-[0-9.]+|MCP_VERSION:-[0-9.]+' "$1" | tr '\n' ' '; }

sed -e 's/PORTAINER_VERSION:-[0-9.]*/PORTAINER_VERSION:-2.45.4/g' -e 's/MCP_VERSION:-[0-9.]*/MCP_VERSION:-2.45/g' compose.yaml > "$T/compose.yaml"

# 1. new LTS with matching MCP -> reports update, --apply bumps both pins together
out=$(HUB_FIXTURES=tests/fixtures/hub/update python3 -I scripts/check_versions.py --compose "$T/compose.yaml" --apply); rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "PORTAINER=2.46.2 MCP=2.46" && pass "update found: $out" || fail "update case" "rc=$rc out=$out"
[ "$(pins "$T/compose.yaml")" = "PORTAINER_VERSION:-2.46.2 PORTAINER_VERSION:-2.46.2 MCP_VERSION:-2.46 " ] && pass "--apply bumps Portainer, agent and MCP pins" || fail "--apply" "$(pins "$T/compose.yaml")"

# 2. same again -> up to date, file untouched
cp "$T/compose.yaml" "$T/before"
out=$(HUB_FIXTURES=tests/fixtures/hub/update python3 -I scripts/check_versions.py --compose "$T/compose.yaml" --apply); rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "STATUS=up-to-date" && cmp -s "$T/compose.yaml" "$T/before" && pass "already current: no change" || fail "up-to-date case" "rc=$rc out=$out"

# 3. new LTS but no MCP for it yet -> exit 2, no change
sed -e 's/PORTAINER_VERSION:-[0-9.]*/PORTAINER_VERSION:-2.45.4/g' -e 's/MCP_VERSION:-[0-9.]*/MCP_VERSION:-2.45/g' compose.yaml > "$T/compose.yaml"; cp "$T/compose.yaml" "$T/before"
out=$(HUB_FIXTURES=tests/fixtures/hub/no-mcp python3 -I scripts/check_versions.py --compose "$T/compose.yaml" --apply); rc=$?
[ $rc = 2 ] && echo "$out" | grep -q "STATUS=no-mcp" && cmp -s "$T/compose.yaml" "$T/before" && pass "no matching MCP: no change, exit 2" || fail "no-mcp case" "rc=$rc out=$out"

# 4. never downgrade: pins ahead of LTS stay
sed -e 's/PORTAINER_VERSION:-[0-9.]*/PORTAINER_VERSION:-2.47.0/g' -e 's/MCP_VERSION:-[0-9.]*/MCP_VERSION:-2.47/g' compose.yaml > "$T/compose.yaml"; cp "$T/compose.yaml" "$T/before"
out=$(HUB_FIXTURES=tests/fixtures/hub/update python3 -I scripts/check_versions.py --compose "$T/compose.yaml" --apply); rc=$?
[ $rc = 0 ] && cmp -s "$T/compose.yaml" "$T/before" && pass "never downgrades ($out)" || fail "downgrade case" "rc=$rc out=$out"

# 5. live Docker Hub: answers with a real LTS version and its MCP line
out=$(python3 -I scripts/check_versions.py --compose compose.yaml); rc=$?
echo "$out" | grep -qE "PORTAINER=[0-9]+\.[0-9]+\.[0-9]+ MCP=[0-9]+\.[0-9]+" && [ $rc != 1 ] && pass "live Docker Hub: $out" || fail "live case" "rc=$rc out=$out"

echo; [ $fails = 0 ] && echo "check_versions: all checks passed" || echo "check_versions: $fails failed"
exit $fails
