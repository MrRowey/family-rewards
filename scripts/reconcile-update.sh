#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $# == 1 ]] || { echo "Usage: reconcile-update.sh INSTALL_DIR" >&2; exit 1; }
root=$(realpath "$1")
script_dir=$(cd "$(dirname "$0")" && pwd)
cd "$root"
exec 8>.update.lock
flock -n 8 || exit 1
exec 9>.backup.lock
flock -n 9 || exit 1
[[ -f .update-in-progress && ! -L .update-in-progress ]] || exit 0
IFS= read -r backup < .update-in-progress
[[ "$backup" == /* ]] || exit 1
for key in APP_IMAGE MIGRATION_IMAGE COMPOSE_PROJECT_NAME COMPOSE_FILE POSTGRES_PASSWORD POSTGRES_USER POSTGRES_DB JWT_SECRET COOKIE_SECURE; do unset "$key"; done
compose=(docker compose --env-file .env -f compose.release.yml)
[[ ! -f compose.updates.yml ]] || compose+=(-f compose.updates.yml)
for service in app migrate; do
  id=$("${compose[@]}" ps -a -q "$service")
  if [[ -n "$id" ]]; then
    docker update --restart=no "$id" >/dev/null
    docker stop "$id" >/dev/null
  fi
done
if [[ -e "$backup.rollback" ]]; then
  echo "Existing recovery retained; verify it manually before cutover." >&2
  exit 1
fi
if [[ -f update-channel/status/status.json ]]; then node "$script_dir/update-progress.mjs" "$root" reconcile; fi
bash "$script_dir/rollback-isolated.sh" "$root" "$backup.rollback" 3302
