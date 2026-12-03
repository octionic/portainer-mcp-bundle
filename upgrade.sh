#!/bin/sh
# Upgrades the bundle to the versions pinned in the latest repository version.
#   1. git pull
#   2. pulls the new images (Portainer keeps running; a network problem changes nothing)
#   3. backs up Portainer's data (Portainer upgrades change its database and can't be undone)
#   4. restarts with the new images
# Usage: ./upgrade.sh [--env-file FILE] [--no-pull]
set -eu
cd "$(dirname "$0")"
ENVF=.env; PULL=1
while [ $# -gt 0 ]; do
  case $1 in
    --env-file) ENVF=$2; shift 2 ;;
    --no-pull) PULL=0; shift ;;   # skip `git pull` (testing, or you updated the files yourself)
    *) echo "unknown option: $1"; exit 1 ;;
  esac
done
[ -f "$ENVF" ] || { echo "No $ENVF found. Run this from the bundle folder."; exit 1; }
dc() { docker compose --env-file "$ENVF" "$@"; }
DATA_DIR=$(sed -n 's/^DATA_DIR=//p' "$ENVF" | tail -n1)
DATA=${DATA_DIR:-./data}/portainer
[ -d "$DATA" ] || { echo "Cannot find Portainer's data folder ($DATA)."; exit 1; }
BACKUPS=$(dirname "$DATA")/backups
STAMP=$(date -u +%Y%m%dT%H%M%SZ)

if [ $PULL = 1 ]; then
  echo "== Fetching the latest version"
  git pull --ff-only
fi

echo "== Pulling the new images (Portainer keeps running meanwhile)"
dc pull --quiet

echo "== Backing up Portainer data to $BACKUPS/portainer-$STAMP.tar.gz"
dc stop portainer >/dev/null
# From here on, any failure must not leave Portainer stopped.
trap 'echo "Upgrade did not finish - starting Portainer again. Check the messages above."; dc start portainer >/dev/null 2>&1' EXIT
# In a root container, so it works when the data folder belongs to root (normal on Linux).
PARENT=$(cd "$(dirname "$DATA")" && pwd)
docker run --rm --user 0:0 -v "$PARENT:/parent" --entrypoint sh \
  "$(dc config --images | grep curlimages/curl | head -1)" \
  -c "mkdir -p /parent/backups && tar -czf /parent/backups/portainer-$STAMP.tar.gz -C /parent/portainer ."

echo "== Restarting with the new images"
dc up -d --wait --wait-timeout 300
trap - EXIT
echo "== Done. Backup: $BACKUPS/portainer-$STAMP.tar.gz"
