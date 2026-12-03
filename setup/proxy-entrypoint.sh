#!/bin/sh
# Starts the login proxy with the Portainer API key (written by the setup service)
# added as a header to every request it forwards to the MCP.
set -eu
KEY_FILE=/bundle-setup/api-key
[ -s "$KEY_FILE" ] || { echo "proxy: $KEY_FILE missing - did the setup service fail? See: docker compose logs setup" >&2; exit 1; }
PROXY_HEADERS="X-Portainer-API-Key:$(cat "$KEY_FILE")"
export PROXY_HEADERS
exec /usr/local/bin/mcp-auth-proxy "$@"
