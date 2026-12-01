#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 && $EUID == 0 ]] || { echo "Run as root: setup-update-channel.sh INSTALL_DIR" >&2; exit 1; }
cd "$(realpath "$1")"
install -d -m 0755 -o root -g root update-channel update-channel/status
install -d -m 0700 -o 65532 -g 65532 update-channel/requests
# Keep the base release Compose unchanged; explicitly opt into this overlay.
cat > compose.updates.yml <<'YAML'
services:
  app:
    environment:
      LHV_UPDATE_STATUS_DIR: /run/lhv-status
      LHV_UPDATE_REQUEST_DIR: /run/lhv-requests
    volumes:
      - ./update-channel/status:/run/lhv-status:ro
      - ./update-channel/requests:/run/lhv-requests:rw
YAML
chmod 644 compose.updates.yml
docker compose --env-file .env -f compose.release.yml -f compose.updates.yml up -d --no-deps --force-recreate --wait app
echo "Channel provisioned and application recreated."
