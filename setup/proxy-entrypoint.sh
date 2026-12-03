#!/bin/sh
# Starts the login proxy with the Portainer API key (written by the setup service) added
# as a header to every request it forwards to the MCP. If setup later replaces the key,
# the proxy stops and Docker's restart policy starts it again with the new key.
set -eu
KEY_FILE=/bundle-setup/api-key
[ -s "$KEY_FILE" ] || { echo "proxy: $KEY_FILE missing - did the setup service fail? See: docker compose logs setup" >&2; exit 1; }
KEY=$(cat "$KEY_FILE")
PROXY_HEADERS="X-Portainer-API-Key:$KEY"
export PROXY_HEADERS

/usr/local/bin/mcp-auth-proxy "$@" &
pid=$!
trap 'kill -TERM $pid 2>/dev/null; wait $pid; exit 0' TERM INT
while kill -0 $pid 2>/dev/null; do
  sleep 5
  if [ "$(cat "$KEY_FILE" 2>/dev/null)" != "$KEY" ]; then
    echo "proxy: API key changed, restarting to pick it up"
    kill -TERM $pid 2>/dev/null; wait $pid || true
    exit 1   # non-zero so `restart: unless-stopped` brings it back with the new key
  fi
done
wait $pid
