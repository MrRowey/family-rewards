#!/usr/bin/env bash
set -euo pipefail
[[ $# == 4 ]] || exit 1
root=$(realpath "$1")
exec 7>"$root/.consumer.lock"
flock -n 7 || { echo "Approval consumer already running" >&2; exit 1; }
script_dir=$(cd "$(dirname "$0")" && pwd)
if [[ -e "$root/.update-in-progress" ]]; then
  node "$script_dir/update-progress.mjs" "$root" reconcile
  exit 1
fi
node "$script_dir/consume-update.mjs" --locked "$@"
