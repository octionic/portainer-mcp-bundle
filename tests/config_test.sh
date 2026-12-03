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

# Secrets must not sit in any container's environment, where a read-only MCP could read them back.
cfg=$(docker compose --env-file tests/env.local config --format json)
pw=$(sed -n 's/^ADMIN_PASSWORD=//p' tests/env.local)
echo "$cfg" | python3 -I -c "import sys,json; c=json.load(sys.stdin); pw=sys.argv[1]; bad=[n for n,s in c['services'].items() if pw in json.dumps(s.get('environment',{}))]; sys.exit(1 if bad else 0)" "$pw" \
  && echo "PASS  admin password is in no container environment" || { echo "FAIL  admin password found in a container environment"; fails=$((fails+1)); }

# The login proxy must reach the MCP by fixed address, not by a name another network could answer.
echo "$cfg" | python3 -I -c "import sys,json,re; c=json.load(sys.stdin); cmd=' '.join(c['services']['mcp-auth'].get('command',[])); sys.exit(0 if re.search(r'http://\d+\.\d+\.\d+\.\d+:17717', cmd) else 1)" \
  && echo "PASS  login proxy targets the MCP by fixed IP" || { echo "FAIL  login proxy targets the MCP by name"; fails=$((fails+1)); }
exit $fails
