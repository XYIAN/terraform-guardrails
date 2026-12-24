#!/usr/bin/env bash
# Connects one environment to its remote state. Only the apply workflow uses this.
set -euo pipefail

cd "$(dirname "$0")/.."
cloud=$1
environment=$2

case "$cloud" in
  aws)
    settings=(
      "bucket=${AWS_STATE_BUCKET:?}"
      "key=$environment/terraform.tfstate"
      "region=${AWS_REGION:?}"
      "kms_key_id=${AWS_STATE_KMS_KEY_ARN:?}"
    )
    ;;
  azure)
    settings=(
      "storage_account_name=${AZURE_STATE_ACCOUNT:?}"
      "container_name=$environment"
      "key=terraform.tfstate"
    )
    ;;
  *)
    echo "Unknown cloud: $cloud" >&2
    exit 1
    ;;
esac

mkdir -p "${TF_PLUGIN_CACHE_DIR:-build/plugin-cache}"
terraform -chdir="$cloud/environments/$environment" init -input=false -lockfile=readonly \
  "${settings[@]/#/-backend-config=}"
