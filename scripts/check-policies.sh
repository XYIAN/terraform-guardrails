#!/usr/bin/env bash
# Runs the policies against the workflows and against plans made with mock providers. Needs no cloud
# account.
set -euo pipefail

cd "$(dirname "$0")/.."
python3 -B -m guardrails.terraform_tests
plans=build/plans
rm -rf "$plans"
mkdir -p "${TF_PLUGIN_CACHE_DIR:-build/plugin-cache}"

save_plans() {
  terraform -chdir="$1" init -backend=false -input=false >/dev/null
  terraform -chdir="$1" test -json -verbose | python3 -B -m guardrails.mock_plans "$plans/$1"
}

findings() {
  opa eval --format raw --data policy/rules --input "$1" "concat(\"\\n\", sort($2))"
}

failed=0
check() {
  if result=$(findings "$1" "$2") && [ -z "$result" ]; then
    echo "ok   $1"
  else
    printf 'FAIL %s\n%s\n' "$1" "$result"
    failed=1
  fi
}

opa test policy/rules

for workflow in .github/workflows/*; do
  check "$workflow" data.workflows.deny
done

# A mock plan has no unknown values, so nothing may be left unchecked.
all_findings="data.terraform.deny | data.terraform.unchecked"

for insecure in policy/fixtures/*; do
  save_plans "$insecure"
  if diff "$insecure/expected.txt" <(findings "$plans/$insecure/insecure.json" "$all_findings"); then
    echo "ok   $insecure is refused"
  else
    echo "FAIL $insecure is not refused as expected"
    failed=1
  fi
done

for directory in */bootstrap */environments/*; do
  save_plans "$directory"
  for plan in "$plans/$directory"/*.json; do
    check "$plan" "$all_findings"
  done
done
exit "$failed"
