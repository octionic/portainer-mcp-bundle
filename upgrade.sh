#!/bin/sh
# Upgrades the bundle to the versions pinned in the latest repository version.
#   1. backs up Portainer's data (Portainer upgrades change its database and can't be undone)
#   2. git pull
#   3. pulls the new images and restarts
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

echo "== Backing up Portainer data to $BACKUPS/portainer-$STAMP.tar.gz"
dc stop portainer >/dev/null
mkdir -p "$BACKUPS"
# Through a container, so it works even when the data folder belongs to root.
docker run --rm -v "$DATA:/src:ro" -v "$BACKUPS:/dst" --entrypoint tar \
  "$(dc config --images | grep curlimages/curl | head -1)" -czf "/dst/portainer-$STAMP.tar.gz" -C /src . \
  || { dc start portainer >/dev/null; echo "Backup failed - nothing was changed."; exit 1; }

echo "== Pulling images and restarting"
dc pull --quiet
dc up -d --wait --wait-timeout 300
echo "== Done. Backup: $BACKUPS/portainer-$STAMP.tar.gz"
