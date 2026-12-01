#!/usr/bin/env bash
# Preserve failed production volumes; never overwrite household data.
set -euo pipefail
umask 077
[[ $# == 3 ]] || { echo "Usage: rollback-isolated.sh INSTALL_DIR NEW_RECOVERY_DIR PORT" >&2; exit 1; }
script_dir=$(cd "$(dirname "$0")" && pwd)
install=$(realpath "$1")
destination=$(realpath -m "$2")
cd "$install"
if [[ ! /proc/self/fd/8 -ef .update.lock ]]; then exec 8>.update.lock; fi
flock -n 8 || { echo "Update still running" >&2; exit 1; }
if [[ ! /proc/self/fd/9 -ef .backup.lock ]]; then exec 9>.backup.lock; fi
flock -n 9 || { echo "Backup still running" >&2; exit 1; }
[[ -f .update-in-progress && ! -L .update-in-progress ]] || { echo "No interrupted update" >&2; exit 1; }
IFS= read -r backup < .update-in-progress
[[ "$backup" == /* && -d "$backup" && ! -e "$destination" ]] || exit 1
node "$script_dir/backup-manifest.mjs" verify "$backup"
for key in APP_IMAGE MIGRATION_IMAGE COMPOSE_PROJECT_NAME COMPOSE_FILE POSTGRES_PASSWORD POSTGRES_USER POSTGRES_DB JWT_SECRET COOKIE_SECURE; do unset "$key"; done
compose=(docker compose --env-file .env -f compose.release.yml)
[[ ! -f compose.updates.yml ]] || compose+=(-f compose.updates.yml)
app_id=$("${compose[@]}" ps -a -q app)
if [[ -n "$app_id" ]]; then
  docker update --restart=no "$app_id" >/dev/null
  docker stop "$app_id" >/dev/null
fi
migration_id=$("${compose[@]}" ps -a -q migrate)
if [[ -n "$migration_id" ]]; then docker stop "$migration_id" >/dev/null; fi
progress() { if [[ -f update-channel/status/status.json ]]; then node "$script_dir/update-progress.mjs" "$install" "$1"; fi; }
progress rollback-running
if ! bash "$script_dir/restore-host.sh" "$backup" "$destination" "$3"; then progress recovery-required; exit 1; fi
progress rollback-ready
printf '%s isolated rollback healthy: %s\n' "$(date -u +%FT%TZ)" "$destination" >> update.log
echo "Recovery verified. Original installation remains stopped; administrator cutover required."
