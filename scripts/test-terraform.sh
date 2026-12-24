#!/usr/bin/env bash
# Validates every Terraform directory and runs its tests. Needs no AWS account.
# Environments have a lock file, and fail here if it does not match their providers.
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p "${TF_PLUGIN_CACHE_DIR:-build/plugin-cache}"

failed=0
while IFS= read -r tests; do
  directory=$(dirname "$tests")
  echo "== $directory"
  lockfile=
  [ -f "$directory/.terraform.lock.hcl" ] && lockfile=-lockfile=readonly
  terraform -chdir="$directory" init -backend=false -input=false ${lockfile:+"$lockfile"} >/dev/null &&
    terraform -chdir="$directory" validate &&
    terraform -chdir="$directory" test || failed=1
done < <(find modules environments bootstrap -type d -name tests -not -path '*/.terraform/*' 2>/dev/null | sort)
exit "$failed"
