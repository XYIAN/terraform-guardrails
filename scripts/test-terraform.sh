#!/usr/bin/env bash
# Validates every Terraform directory and runs its tests. Needs no cloud account.
# Refuses to start if a test could reach a real cloud, because it does not mock every provider.
# Environments have a lock file, and fail here if it does not match their providers.
set -euo pipefail

cd "$(dirname "$0")/.."
python3 -B -m guardrails.terraform_tests
mkdir -p "${TF_PLUGIN_CACHE_DIR:-build/plugin-cache}"

failed=0
for directory in */bootstrap */environments/* */modules/*; do
  echo "== $directory"
  if ! ls "$directory"/tests/*.tftest.hcl >/dev/null; then
    failed=1
    continue
  fi
  lockfile=
  [ -f "$directory/.terraform.lock.hcl" ] && lockfile=-lockfile=readonly
  terraform -chdir="$directory" init -backend=false -input=false ${lockfile:+"$lockfile"} >/dev/null &&
    terraform -chdir="$directory" validate &&
    terraform -chdir="$directory" test || failed=1
done
exit "$failed"
