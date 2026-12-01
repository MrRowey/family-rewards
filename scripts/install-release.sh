#!/usr/bin/env bash
set -euo pipefail
[[ $# == 3 && $EUID == 0 ]] || { echo "Run as root: install-release.sh NEW_DIRECTORY APP_DIGEST MIGRATION_DIGEST" >&2; exit 1; }
script_dir=$(cd "$(dirname "$0")" && pwd)
for name in family_rewards_app family_rewards_db family_rewards_migrate; do
  if docker container inspect "$name" >/dev/null 2>&1; then echo "Existing installation detected" >&2; exit 1; fi
done
for volume in little_heroes_village_postgres_data little_heroes_village_uploads_data; do
  if docker volume inspect "$volume" >/dev/null 2>&1; then echo "Existing household volume detected" >&2; exit 1; fi
done
node "$script_dir/prepare-install.mjs" "$@"
cd "$(realpath "$1")"
docker compose --env-file .env -f compose.release.yml up -d --wait
bash "$script_dir/setup-update-channel.sh" "$PWD"
