#!/usr/bin/env bash
# Connects one environment to its remote state. Only the apply workflow uses this.
set -euo pipefail

cd "$(dirname "$0")/.."
environment=$1

terraform -chdir="environments/$environment" init -input=false -lockfile=readonly \
  -backend-config="bucket=${STATE_BUCKET:?}" \
  -backend-config="key=$environment/terraform.tfstate" \
  -backend-config="region=${AWS_REGION:?}" \
  -backend-config="kms_key_id=${STATE_KMS_KEY_ARN:?}"
