#!/usr/bin/env bash
# Stops unless GitHub will wait for a person before anything is applied in this environment.
# The apply workflow runs this. A person can run it too, to check the settings: it only reads.
set -euo pipefail

cd "$(dirname "$0")/.."
environment=$1
repository=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}

ask() {
  local answer
  answer=$(gh api "repos/$repository/environments/$1" --jq tojson) || answer=null
  echo "$answer"
}

{
  ask "$environment"
  ask "$environment/deployment-branch-policies"
  ask "$environment-plan/deployment-branch-policies"
} | python3 -B -m guardrails.human_approval
