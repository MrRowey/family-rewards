#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
bash -n "$root/scripts/backup-host.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if bash "$root/scripts/backup-host.sh" "$tmp" "$tmp/output"; then exit 1; fi
[[ ! -e "$tmp/output" ]]
touch "$tmp/.env" "$tmp/compose.release.yml"
if bash "$root/scripts/backup-host.sh" "$tmp" "$tmp/output"; then exit 1; fi
[[ ! -e "$tmp/output" ]]
echo "Backup preflight refusal checks passed"
