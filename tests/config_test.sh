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

# Portainer may use its own Traefik entrypoint (e.g. a :8443 one) while the MCP stays on HTTPS.
T2=$(mktemp); cp tests/env.traefik-existing "$T2"; echo TRAEFIK_PORTAINER_ENTRYPOINT=secure8443 >> "$T2"
labels=$(docker compose --env-file "$T2" config --format json | python3 -I -c "import sys,json; c=json.load(sys.stdin); print(json.dumps(c['services']['portainer'].get('labels',{})), json.dumps(c['services']['mcp-auth'].get('labels',{})))")
rm -f "$T2"
echo "$labels" | grep -q 'portainer.entrypoints": "secure8443"' && echo "$labels" | grep -q 'mcp.entrypoints": "https"' \
  && echo "PASS  Portainer router can use its own entrypoint" || { echo "FAIL  Portainer entrypoint not separately settable"; fails=$((fails+1)); }

# Portainer must reach its agent by its unique container name, not the shared alias "agent".
echo "$cfg" | python3 -I -c "import sys,json; c=json.load(sys.stdin); n=c['services']['agent'].get('container_name',''); e=c['services']['setup']['environment'].get('AGENT_NAME',''); sys.exit(0 if n and n==e and n!='agent' else 1)" \
  && echo "PASS  agent has a unique container name that setup uses" || { echo "FAIL  agent has no unique name for setup"; fails=$((fails+1)); }
# Portainer must reach its agent by fixed address: on a shared network another 'agent' may exist.
echo "$cfg" | python3 -I -c "import sys,json,re; c=json.load(sys.stdin); ip=c['services']['setup']['environment'].get('AGENT_IP',''); cmd=' '.join(c['services']['portainer'].get('command',[])); sys.exit(0 if re.fullmatch(r'\d+\.\d+\.\d+\.\d+', ip) and 'tcp://agent' not in cmd else 1)" \
  && echo "PASS  Portainer is not pointed at the shared alias "agent"" || { echo "FAIL  Portainer is pointed at the shared alias "agent""; fails=$((fails+1)); }
exit $fails
