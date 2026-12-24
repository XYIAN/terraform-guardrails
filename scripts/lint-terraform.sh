#!/usr/bin/env bash
# Lints every module and environment.
set -euo pipefail

cd "$(dirname "$0")/.."
tflint --init

failed=0
for directory in */bootstrap */environments/* */modules/*; do
  tflint --config="$PWD/.tflint.hcl" --chdir="$directory" || failed=1
done
exit "$failed"
