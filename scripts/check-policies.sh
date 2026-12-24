#!/usr/bin/env bash
# Runs the policies against plans made with mock providers. Needs no AWS account.
set -euo pipefail

cd "$(dirname "$0")/.."
plans=build/plans
rm -rf "$plans"

save_plans() {
  terraform -chdir="$1" init -backend=false -input=false >/dev/null
  terraform -chdir="$1" test -json -verbose | python3 -B -m guardrails.mock_plans "$plans/$1"
}

findings() {
  opa eval --format raw --data policy/rules --input "$1" \
    'concat("\n", sort(data.terraform.deny | data.terraform.unchecked))'
}

opa test policy/rules

insecure=policy/fixtures/insecure
save_plans "$insecure"
if ! diff "$insecure/expected.txt" <(findings "$plans/$insecure/insecure.json"); then
  echo "The policies no longer refuse the insecure example as expected."
  exit 1
fi
echo "The insecure example is refused."

failed=0
for directory in bootstrap environments/*; do
  save_plans "$directory"
  for plan in "$plans/$directory"/*.json; do
    if result=$(findings "$plan") && [ -z "$result" ]; then
      echo "ok   $plan"
    else
      printf 'FAIL %s\n%s\n' "$plan" "$result"
      failed=1
    fi
  done
done
exit "$failed"
