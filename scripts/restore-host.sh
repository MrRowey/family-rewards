#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $# == 2 || $# == 3 ]] || { echo "Usage: restore-host.sh BACKUP NEW_DIRECTORY [PORT]" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
backup=$(realpath "$1")
destination=$(realpath -m "$2")
port=${3:-3300}
# Only trusted administrator-owned backups and a fresh recovery directory.
node "$script_dir/prepare-recovery.mjs" "$backup" "$destination" "$port"
cd "$destination"
project=$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' .env)
[[ "$project" =~ ^lhv_recovery_[a-f0-9]{24}$ ]] || exit 1
# Prevent shell overrides of the generated configuration.
for key in COMPOSE_FILE COMPOSE_PROFILES COMPOSE_PROJECT_NAME COMPOSE_ENV_FILES POSTGRES_USER POSTGRES_DB POSTGRES_PASSWORD JWT_SECRET APP_IMAGE MIGRATION_IMAGE COOKIE_SECURE RECOVERY_PORT; do unset "$key"; done
compose=(docker compose --project-name "$project" --env-file .env -f compose.recovery.yml)
[[ -z $(docker ps -aq --filter "label=com.docker.compose.project=$project") ]] || exit 1
[[ -z $(docker volume ls -q --filter "label=com.docker.compose.project=$project") ]] || exit 1
for volume in postgres_data uploads_data; do
  if docker volume inspect "${project}_$volume" >/dev/null 2>&1; then echo "Recovery volume already exists" >&2; exit 1; fi
done
node "$script_dir/backup-manifest.mjs" verify "$backup"
python3 "$script_dir/check-upload-archive.py" "$backup/uploads.tar"
"${compose[@]}" pull
# Compare full local image IDs against the captured Compose inventory.
node "$script_dir/check-recovery-images.mjs" "$backup/images.json" "$destination"
trap 'echo "Recovery failed; isolated resources retained for inspection. Original installation unchanged." >&2' ERR
"${compose[@]}" up -d --pull never --wait --wait-timeout 120 postgres
"${compose[@]}" exec -T postgres sh -ec 'pg_restore --exit-on-error --single-transaction -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$backup/database.dump"
"${compose[@]}" run --pull never --rm --no-deps -T uploads_permissions tar -C /app/uploads -xf - < "$backup/uploads.tar"
"${compose[@]}" up -d --pull never --wait --wait-timeout 180
curl --fail --silent --show-error --max-time 10 "http://127.0.0.1:$port/api/health" >/dev/null
echo "Isolated recovery healthy on localhost:$port. Verify household data before switching access."
