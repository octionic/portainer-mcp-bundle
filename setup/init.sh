#!/bin/sh
# One-shot setup, safe to run any number of times:
#   - makes sure Portainer has an environment for the bundle's agent (tcp://AGENT_NAME:9001)
#   - makes sure /out/api-key holds a valid Portainer API key for the MCP (kept if still valid)
set -eu

API=http://portainer:9000/api
KEY_FILE=/out/api-key
DESC=portainer-mcp-bundle
AGENT_URL=tcp://${AGENT_NAME}:9001
# Addresses that also reach this bundle's agent (older setups, migrations): no duplicate for these.
KNOWN_URLS="$AGENT_URL tcp://${AGENT_IP}:9001 tcp://agent:9001"
PASSWORD=$(cat /run/secrets/admin_password)
[ -n "$PASSWORD" ] || { echo "setup: ADMIN_PASSWORD is empty - set it in .env" >&2; exit 1; }

fail() { echo "setup: $*" >&2; exit 1; }

# call METHOD PATH [JSON] [HEADER] -> body on stdout; HTTP status in $STATUS_FILE
STATUS_FILE=$(mktemp)
call() {
  curl -sS -o /tmp/body -w '%{http_code}' -X "$1" ${4:+-H "$4"} -H 'Content-Type: application/json' \
    ${3:+--data-binary "$3"} "$API$2" > "$STATUS_FILE" 2>/tmp/curl-err || echo 000 > "$STATUS_FILE"
  cat /tmp/body 2>/dev/null || true
}
status() { cat "$STATUS_FILE"; }
json_get() { # key -> first string/number value
  sed -n "s/.*\"$1\":\"\{0,1\}\([^\",}]*\).*/\1/p" | head -n1
}
json_str() { # text -> JSON string literal (escapes \ and ")
  printf '"%s"' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')"
}
key_valid() { # three tries, so a brief hiccup doesn't replace a good key
  [ -s "$KEY_FILE" ] || return 1
  for _ in 1 2 3; do
    call GET /users/me '' "X-API-KEY: $(cat "$KEY_FILE")" >/dev/null
    [ "$(status)" = 200 ] && return 0
    sleep 2
  done
  return 1
}

if key_valid; then
  AUTH="X-API-KEY: $(cat "$KEY_FILE")"
  echo "setup: API key present and valid"
else
  BODY=$(call POST /auth "{\"username\":$(json_str "$ADMIN_USERNAME"),\"password\":$(json_str "$PASSWORD")}")
  JWT=$(printf '%s' "$BODY" | json_get jwt)
  [ -n "$JWT" ] || fail "cannot log in to Portainer as '$ADMIN_USERNAME' (HTTP $(status): $BODY $(cat /tmp/curl-err 2>/dev/null)).
  ADMIN_PASSWORD in .env must be that user's current Portainer password (after a migration: your old one)."
  AUTH="Authorization: Bearer $JWT"
  USER_ID=$(call GET /users/me '' "$AUTH" | json_get Id)
  [ -n "$USER_ID" ] || fail "cannot read the admin user from Portainer (HTTP $(status))"

  # Remove keys an earlier run left behind, so exactly one bundle key exists.
  call GET "/users/$USER_ID/tokens" '' "$AUTH" | tr '{' '\n' | grep "\"description\":\"$DESC\"" |
    sed -n 's/.*"id":\([0-9]*\).*/\1/p' | while read -r id; do
      call DELETE "/users/$USER_ID/tokens/$id" '' "$AUTH" >/dev/null
    done

  BODY=$(call POST "/users/$USER_ID/tokens" "{\"description\":\"$DESC\",\"password\":$(json_str "$PASSWORD")}" "$AUTH")
  KEY=$(printf '%s' "$BODY" | json_get rawAPIKey)
  [ -n "$KEY" ] || fail "Portainer did not return an API key (HTTP $(status): $BODY)"
  umask 077
  printf '%s' "$KEY" > "$KEY_FILE.tmp" && mv "$KEY_FILE.tmp" "$KEY_FILE"
  AUTH="X-API-KEY: $KEY"
  echo "setup: created API key for the MCP"
fi

# The agent environment (fresh install, migrated Portainer, or deleted by hand).
has_agent_env() {
  ENDPOINTS=$(call GET /endpoints '' "$AUTH")
  for u in $KNOWN_URLS; do
    printf '%s' "$ENDPOINTS" | grep -q "\"URL\":\"$u\"" && return 0
  done
  return 1
}
if ! has_agent_env; then
  # The local environment under an outdated address: "primary" (what Portainer's -H flag created,
  # so a migrated Portainer usually has it) or "bundle-agent" (older bundle versions). Repoint it,
  # so its stacks stay attached, instead of adding a second environment.
  OWN_ID=$(call GET /endpoints '' "$AUTH" | tr '{' '\n' | grep -e '"Name":"primary"' -e '"Name":"bundle-agent"' | sed -n 's/.*"Id":\([0-9]*\).*/\1/p' | head -n1)
  if [ -n "$OWN_ID" ]; then
    call PUT "/endpoints/$OWN_ID" "{\"URL\":\"$AGENT_URL\"}" "$AUTH" >/dev/null
    [ "$(status)" = 200 ] || fail "could not point environment $OWN_ID at $AGENT_URL (HTTP $(status))"
    echo "setup: pointed environment $OWN_ID at $AGENT_URL"
  fi
fi
if ! has_agent_env; then
  # Portainer checks the agent when adding it; the agent may still be starting.
  for i in $(seq 1 30); do
    if curl -fsS -o /dev/null -X POST -H "$AUTH" "$API/endpoints" \
         -F Name=primary -F EndpointCreationType=2 -F URL="$AGENT_URL" -F GroupID=1 \
         -F TLS=true -F TLSSkipVerify=true -F TLSSkipClientVerify=true 2>/dev/null; then
      echo "setup: added the agent environment 'primary'"; break
    fi
    [ "$i" = 30 ] && fail "could not add the agent environment ($AGENT_URL) to Portainer - is the agent running? See: docker compose logs agent"
    sleep 3
  done
fi
