#!/usr/bin/env bash
set -euo pipefail

CALLER_ARN="$(aws sts get-caller-identity --query Arn --output text)"

case "$CALLER_ARN" in
  arn:aws:sts::*:assumed-role/*)
    STS_PREFIX="${CALLER_ARN%%:assumed-role/*}"
    ROLE_SESSION="${CALLER_ARN#*:assumed-role/}"
    ROLE_PATH="${ROLE_SESSION%/*}"
    IAM_PREFIX="${STS_PREFIX/arn:aws:sts/arn:aws:iam}"
    printf '%s:role/%s\n' "$IAM_PREFIX" "$ROLE_PATH"
    ;;
  arn:aws:iam::*:role/*|arn:aws:iam::*:user/*)
    printf '%s\n' "$CALLER_ARN"
    ;;
  *)
    echo "Could not derive an EKS access ARN from: $CALLER_ARN" >&2
    exit 1
    ;;
esac
