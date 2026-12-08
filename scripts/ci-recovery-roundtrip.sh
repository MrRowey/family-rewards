#!/usr/bin/env bash
# Disposable GitHub runner only. Never run against a household Docker host.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || { echo "GitHub-hosted runner required"; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
source_dir="$tmp/source"
recovered="$tmp/recovered"
mkdir "$source_dir"
cleanup() {
  if [[ -f "$recovered/.env" ]]; then
    (cd "$recovered" && docker compose --env-file .env -f compose.recovery.yml down -v) || true
  fi
  if [[ -f "$source_dir/.env" ]]; then
    (cd "$source_dir" && sudo docker compose --env-file .env -f compose.release.yml down -v) || true
  fi
  # A failed assertion must not leave isolated CI recovery projects behind.
  # Discover only randomly named recovery projects created beneath this runner's
  # private temporary directory; never touch host projects outside this fixture.
  for env_file in "$tmp"/*/.env "$tmp"/*/*/.env; do
    sudo test -f "$env_file" || continue
    recovery_dir=${env_file%/.env}
    sudo test -f "$recovery_dir/compose.recovery.yml" || continue
    project=$(sudo sed -n 's/^COMPOSE_PROJECT_NAME=//p' "$env_file")
    [[ "$project" =~ ^lhv_recovery_[a-f0-9]{24}$ ]] || continue
    sudo docker compose --project-name "$project" --project-directory "$recovery_dir" --env-file "$env_file" -f "$recovery_dir/compose.recovery.yml" down -v || true
  done
  docker rm -f lhv-recovery-ci-registry >/dev/null 2>&1 || true
  sudo rm -rf "$tmp"
}
trap cleanup EXIT
app_build=${APP_IMAGE:?}
migration_build=${MIGRATION_IMAGE:?}
unset APP_IMAGE MIGRATION_IMAGE POSTGRES_PASSWORD JWT_SECRET COMPOSE_PROJECT_NAME
docker run -d --name lhv-recovery-ci-registry -p 127.0.0.1:5000:5000 registry:2
curl --fail --retry 15 --retry-all-errors http://127.0.0.1:5000/v2/
for pair in "$app_build family-rewards" "$migration_build family-rewards-migrate"; do
  read -r image name <<< "$pair"
  tag="localhost:5000/mrrowey/$name:ci"
  docker tag "$image" "$tag"
  docker push "$tag"
done
app=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' localhost:5000/mrrowey/family-rewards:ci | grep '^localhost:5000/mrrowey/family-rewards@sha256:')
migration=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' localhost:5000/mrrowey/family-rewards-migrate:ci | grep '^localhost:5000/mrrowey/family-rewards-migrate@sha256:')
# Only the disposable copy accepts the local registry namespace. Production
# validation remains unchanged; actual digest pulls and image-ID checks run.
cp -a "$root/scripts" "$tmp/scripts"
cp "$root/compose.recovery.yml" "$tmp/compose.recovery.yml"
sed -i 's/ghcr\\.io/localhost:5000/g' "$tmp/scripts/prepare-install.mjs"
cp "$root/compose.release.yml" "$source_dir/"
printf 'COMPOSE_PROJECT_NAME=lhv_recovery_ci_source\nPOSTGRES_PASSWORD=%064d\nJWT_SECRET=%096d\nAPP_IMAGE=%s\nMIGRATION_IMAGE=%s\nCOOKIE_SECURE=false\n' 1 2 "$app" "$migration" > "$source_dir/.env"
chmod 600 "$source_dir/.env"
cd "$source_dir"
compose=(docker compose --env-file .env -f compose.release.yml)
"${compose[@]}" up -d --wait --wait-timeout 180
sql() { "${compose[@]}" exec -T postgres psql -X -v ON_ERROR_STOP=1 -U family_admin -d family_rewards "$@"; }
sql <<'SQL'
INSERT INTO "Child" ("id","name","dob","stars","avatarCoins","xp") VALUES ('recovery-child','Recovery fixture','2018-01-01',11,17,150);
INSERT INTO "AvatarPurchase" ("id","childId","theme","component","variant","cost","purchasedAt") VALUES ('recovery-purchase','recovery-child','bottts','eyes','fixture',8,'2026-01-01');
INSERT INTO "XpLedger" ("id","childId","sourceKey","delta","stars","minFactor","maxFactor") VALUES ('recovery-xp','recovery-child','fixture',150,25,5,8);
INSERT INTO "AvatarCurrencyLedger" ("id","childId","sourceKey","delta","reason") VALUES ('recovery-coins','recovery-child','fixture',17,'fixture');
INSERT INTO "AvatarUnlock" ("id","childId","theme","component","variant","cost") VALUES ('recovery-unlock','recovery-child','bottts','eyes','fixture',8);
SQL
"${compose[@]}" run --rm --no-deps -T uploads_permissions sh -ec 'printf "recovery-upload-fixture" > /app/uploads/recovery-fixture.txt; chown 65532:65532 /app/uploads/recovery-fixture.txt'
query='SELECT row_to_json(c) FROM "Child" c WHERE id = '\''recovery-child'\''; SELECT row_to_json(p) FROM "AvatarPurchase" p; SELECT row_to_json(x) FROM "XpLedger" x; SELECT row_to_json(l) FROM "AvatarCurrencyLedger" l; SELECT row_to_json(u) FROM "AvatarUnlock" u;'
sql -Atc "$query" > "$tmp/expected"
bash "$tmp/scripts/backup-host.sh" "$source_dir" "$tmp/backup"
curl --fail --retry 20 --retry-all-errors http://localhost:3000/api/health
# Reject a corrupted archive before creating a recovery directory.
cp -a "$tmp/backup" "$tmp/corrupt"
printf corrupt >> "$tmp/corrupt/uploads.tar"
if bash "$tmp/scripts/restore-host.sh" "$tmp/corrupt" "$tmp/rejected" 3301; then exit 1; fi
test ! -e "$tmp/rejected"
bash "$tmp/scripts/restore-host.sh" "$tmp/backup" "$recovered" 3300
(
  cd "$recovered"
  recovery=(docker compose --env-file .env -f compose.recovery.yml)
  "${recovery[@]}" exec -T postgres psql -X -v ON_ERROR_STOP=1 -U family_admin -d family_rewards -Atc "$query" > "$tmp/actual"
  cmp "$tmp/expected" "$tmp/actual"
  test "$("${recovery[@]}" run --rm --no-deps -T uploads_permissions cat /app/uploads/recovery-fixture.txt)" = recovery-upload-fixture
  "${recovery[@]}" exec -T postgres psql -X -v ON_ERROR_STOP=1 -U family_admin -d family_rewards -c 'UPDATE "Child" SET stars=99 WHERE id='\''recovery-child'\'';'
)
sql -Atc "$query" > "$tmp/source-after"
cmp "$tmp/expected" "$tmp/source-after"
curl --fail http://localhost:3000/api/health
curl --fail http://127.0.0.1:3300/api/health
echo "Host backup and isolated recovery round trip passed"

# Exercise the maintenance capture on real Docker volumes, including lock contention.
exec 9>"$source_dir/.backup.lock"
flock -n 9
if bash "$tmp/scripts/backup-host.sh" "$source_dir" "$tmp/concurrent"; then exit 1; fi
test ! -e "$tmp/concurrent"
bash "$tmp/scripts/backup-host.sh" "$source_dir" "$tmp/update-backup" --keep-stopped
test -z "$("${compose[@]}" ps --status running -q app)"
node "$tmp/scripts/backup-manifest.mjs" verify "$tmp/update-backup"
sql -Atc "$query" > "$tmp/maintenance-after"
cmp "$tmp/source-after" "$tmp/maintenance-after"
flock -u 9
node --test "$root/scripts/release-manifest.test.mjs"
bash -n "$root/scripts/update-host.sh"
echo "Maintenance capture and manifest checks passed"

# Resume the maintenance fixture, then exercise the actual updater with a
# distinct labelled image pair in the disposable registry.
docker start "$("${compose[@]}" ps -a -q app)"
curl --fail --retry 20 --retry-all-errors http://localhost:3000/api/health
for pair in "$app_build family-rewards" "$migration_build family-rewards-migrate"; do
  read -r image name <<< "$pair"
  tag="localhost:5000/mrrowey/$name:next"
  build_context="$tmp/next-$name"
  mkdir "$build_context"
  printf 'FROM %s\nLABEL org.opencontainers.image.version="26.12.1" org.opencontainers.image.revision="%s"\n' "$image" "$GITHUB_SHA" > "$build_context/Dockerfile"
  if [[ "$name" == family-rewards-migrate ]]; then
    cat > "$build_context/migration.sql" <<'SQL'
ALTER TABLE "Child" ADD COLUMN "ciUpgradeMarker" TEXT NOT NULL DEFAULT 'preserved';
SQL
    printf 'COPY --chown=node:node migration.sql /app/prisma/migrations/20990101000000_ci_upgrade/migration.sql\n' >> "$build_context/Dockerfile"
  fi
  docker build -t "$tag" "$build_context"
  docker push "$tag"
done
next_app=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' localhost:5000/mrrowey/family-rewards:next | grep '^localhost:5000/mrrowey/family-rewards@sha256:')
next_migration=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' localhost:5000/mrrowey/family-rewards-migrate:next | grep '^localhost:5000/mrrowey/family-rewards-migrate@sha256:')
sed -i 's/ghcr\\.io/localhost:5000/g' "$tmp/scripts/update-host.sh"
node -e 'require("node:fs").writeFileSync(process.argv[1],JSON.stringify({version:"26.12.1",revision:process.env.GITHUB_SHA,app:process.argv[2],migration:process.argv[3]}))' "$tmp/manifest.json" "$next_app" "$next_migration"
checksum=$(sha256sum "$tmp/manifest.json" | cut -d' ' -f1)
printf 'UPDATE\n' | script -q -e -c "bash '$tmp/scripts/update-host.sh' '$source_dir' '$tmp/full-update-backup' '$tmp/manifest.json' '$checksum'" /dev/null
grep -Fx "APP_IMAGE=$next_app" .env
grep -Fx "MIGRATION_IMAGE=$next_migration" .env
test ! -e .update-in-progress
node "$tmp/scripts/backup-manifest.mjs" verify "$tmp/full-update-backup"
test "$(sql -Atc 'SELECT stars FROM "Child" WHERE id = '\''recovery-child'\''')" = 11
test "$("${compose[@]}" run --rm --no-deps -T uploads_permissions cat /app/uploads/recovery-fixture.txt)" = recovery-upload-fixture
curl --fail http://localhost:3000/api/health
echo "Digest-to-digest host updater integration passed"

# Prove an actual schema migration ran and preserved existing data.
test "$(sql -Atc 'SELECT "ciUpgradeMarker" FROM "Child" WHERE id = '\''recovery-child'\''')" = preserved
test "$(sql -Atc 'SELECT count(*) FROM "_prisma_migrations" WHERE migration_name = '\''20990101000000_ci_upgrade'\'' AND finished_at IS NOT NULL')" = 1
# Simulate an interrupted maintenance transaction using the durable marker
# and stopped app, then verify a second updater and ordinary backup refuse.
printf '%s\n' "$tmp/full-update-backup" > .update-in-progress
"${compose[@]}" stop app
if printf 'UPDATE\n' | script -q -e -c "bash '$tmp/scripts/update-host.sh' '$source_dir' '$tmp/retry-backup' '$tmp/manifest.json' '$checksum'" /dev/null; then exit 1; fi
if bash "$tmp/scripts/backup-host.sh" "$source_dir" "$tmp/interrupted-backup"; then exit 1; fi
test ! -e "$tmp/retry-backup"
test ! -e "$tmp/interrupted-backup"
test -f .update-in-progress
test -z "$("${compose[@]}" ps --status running -q app)"
echo "Schema migration and interrupted-state refusal passed"

# Actual process termination at the post-backup/pre-migration boundary.
# Instrument only the disposable copy to make the boundary deterministic.
rm .update-in-progress
docker start "$("${compose[@]}" ps -a -q app)"
curl --fail --retry 20 --retry-all-errors http://localhost:3000/api/health
sql -Atc "$query" > "$tmp/pre-interruption"
cp "$tmp/scripts/update-host.sh" "$tmp/scripts/interrupted-update.sh"
python3 - "$tmp/scripts/interrupted-update.sh" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
needle = 'mv -- "$tmp" .env'
assert s.count(needle) == 1
p.write_text(s.replace(needle, 'kill -KILL "$BASHPID"\n' + needle))
PY
if printf 'UPDATE\n' | script -q -e -c "bash '$tmp/scripts/interrupted-update.sh' '$source_dir' '$tmp/killed-backup' '$tmp/manifest.json' '$checksum'" /dev/null; then exit 1; fi
test -f .update-in-progress
test "$(cat .update-in-progress)" = "$tmp/killed-backup"
test -z "$("${compose[@]}" ps --status running -q app)"
node "$tmp/scripts/backup-manifest.mjs" verify "$tmp/killed-backup"
if printf 'UPDATE\n' | script -q -e -c "bash '$tmp/scripts/update-host.sh' '$source_dir' '$tmp/killed-retry' '$tmp/manifest.json' '$checksum'" /dev/null; then exit 1; fi
test ! -e "$tmp/killed-retry"
echo "Actual updater SIGKILL and retry refusal passed"

# Reconcile the real SIGKILL state into an isolated recovery installation.
# Work only on this disposable runner: the original volumes and marker remain
# untouched, and manual administrative cutover is intentionally required.
sudo bash "$tmp/scripts/reconcile-update.sh" "$source_dir"
reconciled="$tmp/killed-backup.rollback"
sudo test -f "$reconciled/.env" || { echo "Missing recovered configuration" >&2; exit 1; }
test "$(cat .update-in-progress)" = "$tmp/killed-backup"
node "$tmp/scripts/backup-manifest.mjs" verify "$tmp/killed-backup"
curl --fail --retry 20 --retry-all-errors http://127.0.0.1:3302/api/health
reconciled_compose=(sudo docker compose --project-directory "$reconciled" --env-file "$reconciled/.env" -f "$reconciled/compose.recovery.yml")
"${reconciled_compose[@]}" exec -T postgres psql -X -v ON_ERROR_STOP=1 -U family_admin -d family_rewards -Atc "$query" > "$tmp/reconciled-actual"
cmp "$tmp/pre-interruption" "$tmp/reconciled-actual" || { echo "Recovered database differs from pre-interruption snapshot" >&2; exit 1; }
test "$("${reconciled_compose[@]}" run --rm --no-deps -T uploads_permissions cat /app/uploads/recovery-fixture.txt)" = recovery-upload-fixture
test -z "$("${compose[@]}" ps --status running -q app)"
source_app=$("${compose[@]}" ps -a -q app)
test -n "$source_app"
test "$(docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' "$source_app")" = no
test -f .update-in-progress
# An existing isolated recovery must never be overwritten on retry.
if sudo bash "$tmp/scripts/reconcile-update.sh" "$source_dir"; then
  echo "Duplicate interrupted recovery unexpectedly succeeded" >&2
  exit 1
fi
curl --fail http://127.0.0.1:3302/api/health
sudo test -f "$reconciled/.env" || { echo "Missing recovered configuration" >&2; exit 1; }
test -f .update-in-progress
"${reconciled_compose[@]}" down -v
echo "Actual SIGKILL reconciliation, integrity and duplicate refusal passed"

# Exercise the actual channel mounts and host reconciliation on native Docker.
rm .update-in-progress
sudo bash "$tmp/scripts/setup-update-channel.sh" "$source_dir"
sudo node "$tmp/scripts/stage-update.mjs" "$source_dir/update-channel/status" 26.12.0 "$tmp/manifest.json" "$checksum"
channel=(sudo docker compose --env-file .env -f compose.release.yml -f compose.updates.yml)
"${channel[@]}" exec -T app /nodejs/bin/node -e 'const fs=require("node:fs");const s=JSON.parse(fs.readFileSync("/run/lhv-status/status.json"));if(!s.available)process.exit(1);try{fs.writeFileSync("/run/lhv-status/status.json","bad");process.exit(2)}catch(e){if(!["EROFS","EACCES"].includes(e.code))throw e}'
curl --fail -c "$tmp/setup.cookies" -H 'Content-Type: application/json' -d '{"acknowledged":true,"pin":"123456","children":[{"name":"Onboarding fixture","dob":"2018-01-01"}],"chores":[{"title":"Fixture chore","icon":"⭐","starValue":1,"minAge":0,"maxAge":18,"subSteps":[]}],"rewards":[{"title":"Fixture reward 1","starCost":5,"monthlyStock":1},{"title":"Fixture reward 2","starCost":5,"monthlyStock":1},{"title":"Fixture reward 3","starCost":5,"monthlyStock":1},{"title":"Fixture reward 4","starCost":5,"monthlyStock":1}]}' http://localhost:3000/api/setup
curl --fail -b "$tmp/setup.cookies" http://localhost:3000/api/parent/update-status
curl --fail -c "$tmp/parent.cookies" -H 'Content-Type: application/json' -d '{"pin":"123456"}' http://localhost:3000/api/auth/verify-pin
endpoint=http://localhost:3000/api/parent/update-status
body=$(printf '{"confirm":true,"checksum":"%s"}' "$checksum")
test "$(curl -s -o /dev/null -w '%{http_code}' "$endpoint")" = 401
test "$(curl -s -o /dev/null -w '%{http_code}' -b "$tmp/parent.cookies" -H 'Content-Type: application/json' -H 'Sec-Fetch-Site: cross-site' -d "$body" "$endpoint")" = 403
test "$(curl -s -o /dev/null -w '%{http_code}' -b "$tmp/parent.cookies" -H 'Content-Type: application/json' -H 'Sec-Fetch-Site: same-origin' -d "$body" "$endpoint")" = 202
test "$(curl -s -o /dev/null -w '%{http_code}' -b "$tmp/parent.cookies" -H 'Content-Type: application/json' -H 'Sec-Fetch-Site: same-origin' -d "$body" "$endpoint")" = 409
printf 'UPDATE\n' | sudo script -q -e -c "bash '$tmp/scripts/consume-update.sh' '$source_dir' '$tmp/approved-backup' '$tmp/manifest.json' '$checksum'" /dev/null
sudo test ! -e "$source_dir/update-channel/requests/approval.json"
sudo node "$tmp/scripts/backup-manifest.mjs" verify "$tmp/approved-backup"
status_response=$(curl --fail -b "$tmp/parent.cookies" "$endpoint")
node -e 'const s=JSON.parse(process.argv[1]).status;if(s?.phase!=="healthy"){console.error("Expected readable healthy host status; got",s?.phase??"null");process.exit(1)}' "$status_response"
echo "Authenticated host approval and healthy status passed"
printf '%s\n' "$tmp/killed-backup" > .update-in-progress
sudo node "$tmp/scripts/update-progress.mjs" "$source_dir" reconcile
"${channel[@]}" exec -T app /nodejs/bin/node -e 'const s=JSON.parse(require("node:fs").readFileSync("/run/lhv-status/status.json"));if(s.phase!=="recovery-required")process.exit(1)'
# Duplicate recovery was already verified against the actual interrupted fixture.
# This status-only scenario must leave the source application running.
echo "Native update channel mount and reconciliation checks passed"

# Native failure injection: preserve the source and restore the last verified
# version into a fresh project after each failure.
sudo rm .update-in-progress
curl --fail --silent --show-error http://localhost:3000/api/health
for failure in migration health; do
  context="$tmp/failure-$failure"
  mkdir "$context"
  if [[ "$failure" == migration ]]; then
    base="$next_migration"
    name=family-rewards-migrate
  else
    base="$next_app"
    name=family-rewards
  fi
  tag="localhost:5000/mrrowey/$name:failure-$failure"
  printf 'FROM %s\nLABEL org.opencontainers.image.version="26.12.1" org.opencontainers.image.revision="%s"\nENTRYPOINT ["/nonexistent-ci-failure"]\n' "$base" "$GITHUB_SHA" > "$context/Dockerfile"
  docker build -t "$tag" "$context"
  docker push "$tag"
  bad=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$tag" | grep "^localhost:5000/mrrowey/$name@sha256:")
  a="$next_app"; m="$next_migration"
  if [[ "$failure" == migration ]]; then m="$bad"; else a="$bad"; fi
  manifest="$context/manifest.json"
  node -e 'require("node:fs").writeFileSync(process.argv[1],JSON.stringify({version:"26.12.1",revision:process.env.GITHUB_SHA,app:process.argv[2],migration:process.argv[3]}))' "$manifest" "$a" "$m"
  digest=$(sha256sum "$manifest" | cut -d' ' -f1)
  if printf 'UPDATE\n' | sudo script -q -e -c "bash '$tmp/scripts/update-host.sh' '$source_dir' '$context/backup' '$manifest' '$digest'" /dev/null; then echo "Expected failed update"; exit 1; fi
  sudo test -f "$source_dir/.update-in-progress"
  curl --fail http://127.0.0.1:3302/api/health
  sudo node -e 'const s=JSON.parse(require("node:fs").readFileSync(process.argv[1]));if(s.phase!=="rollback-ready")throw Error("Expected rollback-ready, got "+s.phase)' "$source_dir/update-channel/status/status.json"
  rollback="$context/backup.rollback"
  recovery=(sudo docker compose --project-directory "$rollback" --env-file "$rollback/.env" -f "$rollback/compose.recovery.yml")
  test "$("${recovery[@]}" exec -T postgres psql -U family_admin -d family_rewards -Atc 'SELECT stars FROM "Child" WHERE id = '\''recovery-child'\''')" = 11
  test "$("${recovery[@]}" run --rm --no-deps -T uploads_permissions cat /app/uploads/recovery-fixture.txt)" = recovery-upload-fixture
  "${recovery[@]}" down -v
  test -z "$("${channel[@]}" ps --status running -q app)"
  # Reset only the disposable CI fixture between injected failures.
  sudo cp "$context/backup/install.env" .env
  sudo rm .update-in-progress
  "${channel[@]}" up -d --force-recreate --wait
done
echo "Native migration and application failure rollback passed"
