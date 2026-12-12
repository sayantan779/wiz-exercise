#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GIT_REPO_URL="${GIT_REPO_URL:-https://github.com/sayantan779/wiz-exercise.git}"
: "${TF_STATE_BUCKET:?Set TF_STATE_BUCKET to your private Terraform state bucket}"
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
REGION="$(terraform output -raw aws_region)"
CLUSTER="$(terraform output -raw eks_cluster_name)"
VPC_ID="$(terraform output -raw vpc_id)"
DB_HOST="$(terraform output -raw mongodb_private_ip)"
DB_USER="$(terraform output -raw mongodb_username)"
DB_PASSWORD="$(terraform output -raw mongodb_password)"
DB_BUCKET="$(terraform output -raw backup_bucket_name)"
ECR_URI="$(terraform output -raw ecr_repository_url)"
LBC_ROLE_ARN="$(terraform output -raw load_balancer_controller_role_arn)"
cd "$ROOT_DIR"

aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"
kubectl get nodes -o wide

helm repo add eks https://aws.github.io/eks-charts
helm repo update eks
LBC_VALUES="$(mktemp)"
cat > "$LBC_VALUES" <<EOF
clusterName: "$CLUSTER"
region: "$REGION"
vpcId: "$VPC_ID"
serviceAccount:
  create: true
  name: aws-load-balancer-controller
  annotations:
    eks.amazonaws.com/role-arn: "$LBC_ROLE_ARN"
EOF
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --values "$LBC_VALUES"
rm -f "$LBC_VALUES"
kubectl -n kube-system rollout status deployment/aws-load-balancer-controller --timeout=5m

helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo
helm upgrade --install argocd argo/argo-cd --namespace argocd --create-namespace
kubectl -n argocd rollout status deployment/argocd-server --timeout=5m

kubectl apply -f "$ROOT_DIR/kubernetes/namespace.yaml"
kubectl apply -f "$ROOT_DIR/kubernetes/rbac.yaml"
kubectl -n wiz-exercise create secret generic mongodb-credentials \
  --from-literal="uri=mongodb://${DB_USER}:${DB_PASSWORD}@${DB_HOST}:27017/wizexercise?authSource=admin" \
  --dry-run=client -o yaml | kubectl apply -f -

if [[ -n "${GITHUB_READ_TOKEN:-}" ]]; then
  GITHUB_USERNAME="${GITHUB_USERNAME:-x-access-token}"
  kubectl -n argocd create secret generic wiz-exercise-git \
    --from-literal=type=git \
    --from-literal="url=$GIT_REPO_URL" \
    --from-literal="username=$GITHUB_USERNAME" \
    --from-literal="password=$GITHUB_READ_TOKEN" \
    --dry-run=client -o yaml \
    | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
    | kubectl apply -f -
fi

python3 - "$GIT_REPO_URL" "$ROOT_DIR/argocd/application.yaml.tmpl" "$ROOT_DIR/argocd/application.yaml" <<'PY'
import pathlib
import sys

repo_url, template, output = sys.argv[1:]
text = pathlib.Path(template).read_text().replace("REPLACE_WITH_GIT_REPO_URL", repo_url)
pathlib.Path(output).write_text(text)
PY
kubectl apply -f "$ROOT_DIR/argocd/application.yaml"

echo "Argo CD is syncing the app from $GIT_REPO_URL"
echo "The app image is stored in the ECR repository created by Terraform."
echo "The database backup bucket is: $DB_BUCKET"
kubectl -n argocd get pods
