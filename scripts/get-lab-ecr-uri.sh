#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
: "${TF_STATE_BUCKET:?Set TF_STATE_BUCKET to the private Terraform state bucket}"
: "${TF_STATE_KEY:?Set TF_STATE_KEY to the state object key}"
: "${AWS_REGION:?Set AWS_REGION to the lab region}"

cd "$ROOT_DIR/terraform"
terraform init -reconfigure \
  -backend-config="bucket=$TF_STATE_BUCKET" \
  -backend-config="key=$TF_STATE_KEY" \
  -backend-config="region=$AWS_REGION" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"
terraform workspace select default
test "$(terraform workspace show)" = "default"
terraform output -raw ecr_repository_url
