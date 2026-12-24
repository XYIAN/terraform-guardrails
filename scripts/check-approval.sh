#!/usr/bin/env bash
# Stops unless GitHub will wait for a person before anything is applied in this environment.
set -euo pipefail

cd "$(dirname "$0")/.."
environment=$1
api="repos/$GITHUB_REPOSITORY/environments"

{
  gh api "$api/$environment" --jq tojson
  gh api "$api/$environment/deployment-branch-policies" --jq tojson
  gh api "$api/$environment-plan/deployment-branch-policies" --jq tojson
} | python3 -B -m guardrails.human_approval
