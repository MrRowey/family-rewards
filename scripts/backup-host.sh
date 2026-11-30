#!/usr/bin/env bash
# Run locally as the authorised installation administrator.
set -euo pipefail
umask 077
[[ $# == 2 ]] || { echo "Usage: backup-host.sh INSTALL_DIR NEW_BACKUP_DIR" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
command -v node >/dev/null || { echo "Node.js required" >&2; exit 1; }
install=$(realpath "$1")
destination=$(realpath -m "$2")
[[ -f "$install/.env" && -f "$install/compose.release.yml" ]] || { echo "Release installation required" >&2; exit 1; }
case "$destination/" in "$install/"*) echo "Backup must be outside installation directory" >&2; exit 1;; esac
cd "$install"
compose=(docker compose --env-file .env -f compose.release.yml)
exec 9>"$install/.backup.lock"
flock -n 9 || { echo "Backup already running" >&2; exit 1; }
"${compose[@]}" config --quiet
running=$("${compose[@]}" ps --status running --services)
grep -qx app <<< "$running" && grep -qx postgres <<< "$running" || { echo "Healthy running installation required" >&2; exit 1; }
if grep -Eq '^(migrate|uploads_permissions)$' <<< "$running"; then echo "Maintenance running" >&2; exit 1; fi
mkdir -m 700 -- "$destination"
resume=0
cleanup() {
  status=$?
  trap - EXIT
  if [[ "$resume" == 1 ]]; then
    if ! "${compose[@]}" start app; then status=1; echo "Application restart failed; inspect installation" >&2; fi
  fi
  if [[ "$status" != 0 ]]; then echo "Incomplete backup retained; do not restore it" >&2; fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
node "$script_dir/capture-recovery-images.mjs" "$destination/images.json"
resume=1
"${compose[@]}" stop app
cp -- .env "$destination/install.env"
cp -- compose.release.yml "$destination/compose.release.yml"
chmod 600 "$destination/install.env" "$destination/compose.release.yml"
"${compose[@]}" exec -T postgres sh -ec 'pg_dump -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$destination/database.dump"
"${compose[@]}" exec -T postgres pg_restore --list < "$destination/database.dump" >/dev/null
"${compose[@]}" run --rm --no-deps -T uploads_permissions tar -C /app/uploads -cf - . > "$destination/uploads.tar"
tar -tf "$destination/uploads.tar" >/dev/null
"${compose[@]}" start app
resume=0
node "$script_dir/backup-manifest.mjs" seal "$destination"
node "$script_dir/backup-manifest.mjs" verify "$destination"
printf 'Capture complete. Keep this private: %s\n' "$destination"
