#!/bin/sh
# Removes the local test bundle and its test data. Usage: tests/down.sh [env-file]
set -eu
cd "$(dirname "$0")/.."
ENV_FILE=${1:-tests/env.local}
docker compose --env-file "$ENV_FILE" down -v --remove-orphans
rm -rf tests/.run
