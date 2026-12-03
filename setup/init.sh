#!/bin/sh
# Creates the Portainer API key that the MCP uses, and stores it in /out/api-key.
# Safe to run any number of times: an existing, still-valid key is kept.
set -eu

API=http://portainer:9000/api
KEY_FILE=/out/api-key
DESC=portainer-mcp-bundle
PASSWORD=$(cat /run/secrets/admin_password)

fail() { echo "setup: $*" >&2; exit 1; }

# Prints the response body; empty on any HTTP error.
call() { # method path [json] [auth-header]
  curl -fsS -X "$1" ${4:+-H "$4"} -H 'Content-Type: application/json' \
    ${3:+--data "$3"} "$API$2" 2>/dev/null || true
}
json_get() { # key  (string or number value, first match)
  sed -n "s/.*\"$1\":\"\{0,1\}\([^\",}]*\).*/\1/p" | head -n1
}

if [ -s "$KEY_FILE" ] && [ -n "$(call GET /users/me '' "X-API-KEY: $(cat "$KEY_FILE")")" ]; then
  echo "setup: API key present and valid, nothing to do"
  exit 0
fi

JWT=$(call POST /auth "{\"username\":\"$ADMIN_USERNAME\",\"password\":\"$PASSWORD\"}" | json_get jwt)
[ -n "$JWT" ] || fail "cannot log in to Portainer as '$ADMIN_USERNAME'. ADMIN_PASSWORD in .env must be that user's current Portainer password (after a migration: your old password)."
AUTH="Authorization: Bearer $JWT"
USER_ID=$(call GET /users/me '' "$AUTH" | json_get Id)
[ -n "$USER_ID" ] || fail "cannot read the admin user from Portainer"

# Remove keys a previous run left behind, so exactly one bundle key exists.
call GET "/users/$USER_ID/tokens" '' "$AUTH" | tr '{' '\n' | grep "\"description\":\"$DESC\"" |
  sed -n 's/.*"id":\([0-9]*\).*/\1/p' | while read -r id; do
    call DELETE "/users/$USER_ID/tokens/$id" '' "$AUTH" >/dev/null
  done

KEY=$(call POST "/users/$USER_ID/tokens" "{\"description\":\"$DESC\",\"password\":\"$PASSWORD\"}" "$AUTH" | json_get rawAPIKey)
[ -n "$KEY" ] || fail "Portainer did not return an API key"

umask 077
printf '%s' "$KEY" > "$KEY_FILE.tmp" && mv "$KEY_FILE.tmp" "$KEY_FILE"
echo "setup: created API key for the MCP"
