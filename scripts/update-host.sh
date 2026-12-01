#!/usr/bin/env bash
# Host administrator only. No Docker socket or credentials exposed to the web app.
set -euo pipefail
umask 077
[[ $# == 4 ]] || { echo "Usage: update-host.sh INSTALL_DIR NEW_BACKUP_DIR MANIFEST TRUSTED_SHA256" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
install=$(realpath "$1")
backup=$(realpath -m "$2")
verified=$(node "$script_dir/release-manifest.mjs" "$3" "$4")
mapfile -t fields <<< "$verified"
[[ ${#fields[@]} == 4 ]] || exit 1
app=${fields[0]}
migration=${fields[1]}
version=${fields[2]}
revision=${fields[3]}
[[ -f "$install/.env" && -f "$install/compose.release.yml" ]] || exit 1
[[ "$app" =~ ^ghcr\.io/mrrowey/family-rewards@sha256:[a-f0-9]{64}$ && "$migration" =~ ^ghcr\.io/mrrowey/family-rewards-migrate@sha256:[a-f0-9]{64}$ ]] || { echo "Verified digest references required" >&2; exit 1; }
cd "$install"
[[ ! -e .update-in-progress ]] || { echo "Unresolved update requires recovery" >&2; exit 1; }
exec 8>".update.lock"
flock -n 8 || { echo "Update already running" >&2; exit 1; }
[[ ! -e .update-in-progress ]] || exit 1
# Refuse ambient overrides of Compose configuration and release credentials.
for key in APP_IMAGE MIGRATION_IMAGE COMPOSE_PROJECT_NAME COMPOSE_FILE POSTGRES_PASSWORD POSTGRES_USER POSTGRES_DB JWT_SECRET COOKIE_SECURE; do unset "$key"; done
compose=(docker compose --env-file .env -f compose.release.yml)
[[ ! -f compose.updates.yml ]] || compose+=(-f compose.updates.yml)
progress() {
  if [[ -f update-channel/status/status.json ]]; then
    node "$script_dir/update-progress.mjs" "$install" "$1" "${2:-}"
  fi
}
[[ -t 0 ]] || { echo "Interactive administrator approval required" >&2; exit 1; }
printf 'Update to %s and %s? Type UPDATE: ' "$app" "$migration"
read -r approval
[[ "$approval" == UPDATE ]] || exit 1
docker pull "$app"
docker pull "$migration"
for image in "$app" "$migration"; do
  [[ $(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$image") == "$version" ]]
  [[ $(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$image") == "$revision" ]]
done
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
# Marker is durable across interruption; backup helper keeps app stopped on success.
printf '%s\n' "$backup" > .update-in-progress
sync -f .update-in-progress
progress backup
bash "$script_dir/backup-host.sh" "$install" "$backup" --keep-stopped
node "$script_dir/backup-manifest.mjs" verify "$backup"
mv -- "$tmp" .env
progress migration
if "${compose[@]}" up -d --no-deps --force-recreate migrate && 
   migration_id=$("${compose[@]}" ps -a -q migrate) &&
   [[ $(timeout 300 docker wait "$migration_id") == 0 ]] &&
   progress starting &&
   "${compose[@]}" up -d --no-deps --force-recreate --wait --wait-timeout 180 app &&
   curl --fail --silent --show-error http://localhost:3000/api/health; then
  progress healthy "$version"
  rm -- .update-in-progress
  printf '\n%s update healthy\n' "$(date -u +%FT%TZ)" >> update.log
else
  failed_app=$("${compose[@]}" ps -a -q app) || failed_app=""
  if [[ -n "$failed_app" ]]; then docker update --restart=no "$failed_app" || true; fi
  "${compose[@]}" stop app || true
  progress recovery-required || true
  printf '%s update failed; recovery required from %s\n' "$(date -u +%FT%TZ)" "$backup" >> update.log
  if bash "$script_dir/rollback-isolated.sh" "$install" "$backup.rollback" 3302; then
    echo "Update failed; isolated rollback healthy on localhost:3302. Administrator cutover required." >&2
  else
    echo "Automatic rollback failed; original installation retained for manual recovery." >&2
  fi
  exit 1
fi
