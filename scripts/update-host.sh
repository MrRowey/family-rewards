#!/usr/bin/env bash
# Host administrator only. No Docker socket or credentials exposed to the web app.
set -euo pipefail
umask 077
[[ $# == 4 ]] || { echo "Usage: update-host.sh INSTALL_DIR NEW_BACKUP_DIR VERIFIED_APP_DIGEST VERIFIED_MIGRATION_DIGEST" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
install=$(realpath "$1")
backup=$(realpath -m "$2")
app=$3
migration=$4
[[ -f "$install/.env" && -f "$install/compose.release.yml" ]] || exit 1
[[ "$app" =~ ^ghcr\.io/mrrowey/family-rewards@sha256:[a-f0-9]{64}$ && "$migration" =~ ^ghcr\.io/mrrowey/family-rewards-migrate@sha256:[a-f0-9]{64}$ ]] || { echo "Verified digest references required" >&2; exit 1; }
cd "$install"
exec 8>".update.lock"
flock -n 8 || { echo "Update already running" >&2; exit 1; }
# Refuse ambient overrides of Compose configuration and release credentials.
for key in APP_IMAGE MIGRATION_IMAGE COMPOSE_PROJECT_NAME COMPOSE_FILE POSTGRES_PASSWORD POSTGRES_USER POSTGRES_DB JWT_SECRET COOKIE_SECURE; do unset "$key"; done
compose=(docker compose --env-file .env -f compose.release.yml)
[[ -t 0 ]] || { echo "Interactive administrator approval required" >&2; exit 1; }
printf 'Update to %s and %s? Type UPDATE: ' "$app" "$migration"
read -r approval
[[ "$approval" == UPDATE ]] || exit 1
docker pull "$app"
docker pull "$migration"
bash "$script_dir/backup-host.sh" "$install" "$backup"
node "$script_dir/backup-manifest.mjs" verify "$backup"
# Hold the backup lock throughout the maintenance window.
exec 9>".backup.lock"
flock -n 9 || { echo "Concurrent backup; update aborted" >&2; exit 1; }
tmp=$(mktemp "$install/.env.update.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
awk -v app="$app" -v migration="$migration" '
  /^APP_IMAGE=/ { print "APP_IMAGE=" app; a++; next }
  /^MIGRATION_IMAGE=/ { print "MIGRATION_IMAGE=" migration; m++; next }
  { print }
  END { if (a != 1 || m != 1) exit 1 }
' .env > "$tmp"
docker compose --env-file "$tmp" -f compose.release.yml config --quiet
printf '%s update started; backup: %s\n' "$(date -u +%FT%TZ)" "$backup" >> update.log
# Never restart an old binary against a potentially migrated database.
if ! "${compose[@]}" stop app; then exit 1; fi
mv -- "$tmp" .env
if "${compose[@]}" up -d --no-deps --force-recreate migrate && 
   migration_id=$("${compose[@]}" ps -a -q migrate) &&
   [[ $(docker wait "$migration_id") == 0 ]] &&
   "${compose[@]}" up -d --no-deps --force-recreate --wait --wait-timeout 180 app &&
   curl --fail --silent --show-error http://localhost:3000/api/health; then
  printf '\n%s update healthy\n' "$(date -u +%FT%TZ)" >> update.log
else
  "${compose[@]}" stop app || true
  printf '%s update failed; recovery required from %s\n' "$(date -u +%FT%TZ)" "$backup" >> update.log
  echo "Update failed. Application stopped; use isolated recovery from verified backup." >&2
  exit 1
fi
