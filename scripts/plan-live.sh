#!/usr/bin/env bash
# Plan the live stack with CI's read-only identity. Extra arguments go to
# terraform plan. Expects STATE_BUCKET and the TF_VAR_ settings, except image.
set -euo pipefail
cd "$(dirname "$0")/../infra/live"

terraform init -lockfile=readonly -backend-config="bucket=$STATE_BUCKET"

# Plan with the image that is deployed, or a placeholder before the first deploy.
placeholder="placeholder@sha256:$(printf '0%.0s' {1..64})"
TF_VAR_image="$(terraform output -raw image 2>/dev/null)" || TF_VAR_image="$placeholder"
export TF_VAR_image

# A read-only identity can't take the state lock.
terraform plan -lock=false "$@"
