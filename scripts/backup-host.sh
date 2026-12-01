#!/usr/bin/env bash
# Run locally as the authorised installation administrator.
set -euo pipefail
umask 077
[[ $# == 2 || ( $# == 3 && $3 == --keep-stopped ) ]] || { echo "Usage: backup-host.sh INSTALL_DIR NEW_BACKUP_DIR" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
command -v node >/dev/null || { echo "Node.js required" >&2; exit 1; }
install=$(realpath "$1")
destination=$(realpath -m "$2")
[[ -f "$install/.env" && -f "$install/compose.release.yml" ]] || { echo "Release installation required" >&2; exit 1; }
case "$destination/" in "$install/"*) echo "Backup must be outside installation directory" >&2; exit 1;; esac
cd "$install"
compose=(docker compose --env-file .env -f compose.release.yml)
keep_stopped=0
if [[ ${3:-} == --keep-stopped ]]; then
  keep_stopped=1
  # Inherited lock must refer to this installation's lock inode.
  [[ /proc/self/fd/9 -ef "$install/.backup.lock" ]] || exit 1
  flock -n 9 || exit 1
else
  exec 9>"$install/.backup.lock"
  flock -n 9 || { echo "Backup already running" >&2; exit 1; }
fi
[[ "$keep_stopped" == 1 || ! -e .update-in-progress ]] || { echo "Unresolved update requires recovery" >&2; exit 1; }
"${compose[@]}" config --quiet
running=$("${compose[@]}" ps --status running --services)
grep -qx app <<< "$running" && grep -qx postgres <<< "$running" || { echo "Healthy running installation required" >&2; exit 1; }
if grep -Eq '^(migrate|uploads_permissions)$' <<< "$running"; then echo "Maintenance running" >&2; exit 1; fi
mkdir -m 700 -- "$destination"
app_id=$("${compose[@]}" ps -q app)
[[ "$app_id" =~ ^[a-f0-9]{64}$ ]] || { echo "Expected one running app container" >&2; exit 1; }
# Resume only the existing app; Compose start can also rerun migration dependencies.
resume_app() {
  if [[ "$keep_stopped" == 1 ]]; then docker update --restart=always "$app_id" >/dev/null || return 1; fi
  docker start "$app_id" >/dev/null || return 1
  for ((attempt=0; attempt<60; attempt++)); do
    if [[ $(docker inspect --format '{{.State.Health.Status}}' "$app_id") == healthy ]]; then return 0; fi
    sleep 2
  done
  return 1
}
resume=0
cleanup() {
  status=$?
  trap - EXIT
  if [[ "$resume" == 1 ]]; then
    if ! resume_app; then status=1; echo "Application restart failed; inspect installation" >&2; fi
  fi
  if [[ "$status" != 0 ]]; then echo "Incomplete backup retained; do not restore it" >&2; fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
node "$script_dir/capture-recovery-images.mjs" "$destination/images.json"
resume=1
if [[ "$keep_stopped" == 1 ]]; then docker update --restart=no "$app_id" >/dev/null; fi
"${compose[@]}" stop app
cp -- .env "$destination/install.env"
cp -- compose.release.yml "$destination/compose.release.yml"
chmod 600 "$destination/install.env" "$destination/compose.release.yml"
"${compose[@]}" exec -T postgres sh -ec 'pg_dump -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$destination/database.dump"
"${compose[@]}" exec -T postgres pg_restore --list < "$destination/database.dump" >/dev/null
"${compose[@]}" run --rm --no-deps -T uploads_permissions tar -C /app/uploads -cf - . > "$destination/uploads.tar"
tar -tf "$destination/uploads.tar" >/dev/null
if [[ "$keep_stopped" == 0 ]]; then resume_app; resume=0; fi
node "$script_dir/backup-manifest.mjs" seal "$destination"
node "$script_dir/backup-manifest.mjs" verify "$destination"
resume=0
printf 'Capture complete. Keep this private: %s\n' "$destination"
