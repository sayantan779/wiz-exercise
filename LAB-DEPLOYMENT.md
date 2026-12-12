# CloudLabs build for the Wednesday interview

This runbook prepares the AWS exercise in CloudLabs using Terraform, GitHub Actions, and Argo CD. The application image is built for the EKS node architecture, scanned before deployment, and then synchronized from Git by Argo CD.

The project repository is [`sayantan779/wiz-exercise`](https://github.com/sayantan779/wiz-exercise). Keep AWS credentials, Terraform state, the MongoDB password, and GitHub tokens out of Git.

## Before starting the lab

You said you activated the voucher but have not started a lab session. Check the CloudLabs portal for the expiration or remaining-time display now; voucher activation and lab-session start can have separate rules. We have not deployed or started any resources in CloudLabs.

Your interview is Wednesday, December 9, 2026. The actual AWS deployment should happen only after the CloudLabs region, account ID, role permissions, and remaining lab time are confirmed. If the seven-day timer is already running, plan to deploy promptly and keep the live environment available for the panel.

The build contains the exercise's deliberate weaknesses: old Linux and MongoDB, public SSH, a broad EC2 role, and public backup listing and reads. Use only the disposable CloudLabs account and synthetic data.

## How the automated deployment works

1. **Terraform** creates the VPC, public ALB subnets, private EKS worker subnets, EKS, MongoDB EC2, backup S3 bucket, ECR repository, and IAM permissions.
2. **GitHub Actions** validates and scans Terraform. A manually started workflow can apply it to the lab. A second workflow builds the app image for `linux/amd64`, scans it with Trivy, and opens a pull request that updates the Kubernetes image.
3. **Argo CD** watches the repository. Once the image-update pull request is reviewed and merged, Argo CD applies the Kubernetes manifests. Kubernetes keeps the MongoDB URI in a Secret that is created locally and never committed.

The lab's public SSH, public S3 access, and cluster-admin app role are intentional assignment settings. Review scanner findings and label those expected exercise risks; do not add exceptions for unrelated findings without investigating them.

## Phase 1 — Prepare GitHub

1. Confirm the repository has a `main` branch. The source contains no credentials. A public repository is simplest for Argo CD; for a private repository, the bootstrap script can use a read-only GitHub token supplied through the local `GITHUB_READ_TOKEN` environment variable.
2. Push this project to the repository. Do not commit `terraform/*.tfvars`, `.terraform/`, Terraform state, plan files, `.env` files, or private keys.
3. Enable GitHub Actions and create a GitHub Environment named `lab-apply`. If another person can approve deployments, require their approval for that environment. Otherwise the workflow's manual start and the lab account check remain the deployment gates.
4. Protect `main` with pull-request review. The app workflow creates a pull request for a scanned image; merge it to let Argo CD deploy.

The repository's OIDC trust uses immutable GitHub owner and repository IDs. [GitHub's current AWS OIDC guidance](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws) notes that newer repositories use those IDs in the token subject, so the bootstrap configuration asks for both IDs. This prevents an unrelated repository with the same name from assuming the roles.

## Phase 2 — Start CloudLabs and collect its settings

When the CloudLabs portal confirms the remaining time and you are ready to deploy, start the lab session and record:

- AWS account ID and region
- The lab's AWS sign-in method and the named CLI profile you configure for it
- The EKS Kubernetes versions and instance types allowed in that region
- The public IPv4 address from which you will run `kubectl`
- The IAM role ARN used by your CLI session, for the cluster's `kubectl` access entry
- Any lab restrictions on IAM, public S3 policies, EKS, NAT Gateways, ECR, or load balancers

Use CloudLabs credentials only. Do not use the personal-account profile. If CloudLabs blocks creation of IAM roles, OIDC providers, public S3 access, or other required exercise resources, stop and capture the exact error; an administrator may need to adjust the lab policy.

## Phase 3 — Create a private Terraform state bucket

This bucket is separate from the assignment's intentionally public backup bucket. Create it in the CloudLabs account, in the same region as the lab, with a globally unique name. For example:

```bash
aws s3 mb s3://YOUR-UNIQUE-STATE-BUCKET --region YOUR-LAB-REGION --profile YOUR-LAB-PROFILE
aws s3api put-bucket-versioning --bucket YOUR-UNIQUE-STATE-BUCKET --versioning-configuration Status=Enabled --profile YOUR-LAB-PROFILE
aws s3api put-public-access-block --bucket YOUR-UNIQUE-STATE-BUCKET --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true --profile YOUR-LAB-PROFILE
aws s3api put-bucket-encryption --bucket YOUR-UNIQUE-STATE-BUCKET --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}' --profile YOUR-LAB-PROFILE
```

Replace the uppercase values before running. This stores Terraform's state, which includes the generated MongoDB password, privately and with versioning. Do not put Terraform state in the public backup bucket.

## Phase 4 — Bootstrap GitHub's short-lived AWS access

GitHub Actions will use OIDC temporary credentials; do not put AWS access keys in GitHub. Create `terraform/github_bootstrap/lab.tfvars` from `lab.tfvars.example`, then fill in the lab account and region plus the repository's numeric GitHub IDs. You can get the IDs after creating the repo with GitHub CLI:

```bash
gh api repos/sayantan779/wiz-exercise --jq '"owner_id=\(.owner.id) repository_id=\(.id)"'
```

From `terraform/github_bootstrap`, initialize and apply using the CloudLabs CLI profile:

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan -var-file=lab.tfvars
terraform apply -var-file=lab.tfvars
```

The bootstrap creates two roles: an infrastructure role with AWS PowerUser permissions plus IAM actions limited to exercise-named roles, and an app role limited to pushing images to the exercise ECR repository. The infrastructure role is intentionally capable of creating the exercise stack; keep its OIDC trust restricted to this repository and the `lab-apply` GitHub Environment. If the lab prevents creating an IAM OIDC provider or role, do not substitute long-lived access keys; share the exact error so we can choose a lab-supported route.

Copy the two role ARNs from Terraform output. In **GitHub → Settings → Secrets and variables → Actions → Variables**, add:

| Variable | Value |
|---|---|
| `AWS_REGION` | CloudLabs region |
| `TF_STATE_BUCKET` | Private state bucket name |
| `TF_STATE_KEY` | `wiz-exercise/lab.tfstate` |
| `TF_EXPECTED_ACCOUNT_ID` | CloudLabs account ID |
| `TF_PROJECT_NAME` | `wiz-exercise` |
| `TF_BACKUP_BUCKET_NAME` | A globally unique name for the required public backup bucket |
| `TF_EKS_API_CIDR` | One or more public IPv4 addresses with `/32`, comma-separated and without spaces |
| `TF_EKS_ADMIN_ROLE_ARN` | Your CloudLabs IAM role ARN, for local `kubectl` access |
| `TF_EKS_VERSION` | EKS version supported by the lab; default is `1.37` |
| `TF_EKS_NODE_TYPE` | Allowed node type; default is `t3.medium` |
| `TF_EKS_ADMIN_ROLE_ARN` | Your CloudLabs IAM role ARN, for local `kubectl` access |
| `ECR_REPOSITORY_NAME` | `wiz-exercise` |
| `ECR_REPOSITORY_URI` | Terraform output `ecr_repository_url`, set after the infra run |
| `CANDIDATE_NAME` | `Sayantan Bhattacharya` |
| `AWS_INFRA_ROLE_ARN` | Infrastructure role ARN from Terraform output |
| `AWS_APP_ROLE_ARN` | App-image role ARN from Terraform output |
| `LAB_INFRA_READY` | `false` until the infrastructure workflow succeeds |

Keep the `lab-apply` environment name exactly as shown; it is part of the AWS role trust. Protect the main branch and limit who can change Actions variables and workflows.

## Phase 5 — Apply the infrastructure with Terraform

From the GitHub repository, open **Actions → Lab infrastructure → Run workflow**. The workflow runs formatting, Terraform validation, and Checkov first. Checkov is set to report without blocking because some findings are required by the assignment; inspect the findings and distinguish those required weaknesses from accidental ones. The apply job checks the actual AWS account ID before planning or applying.

The workflow uses the private S3 state bucket and the guarded account ID. Read the job summary and logs before proceeding. EKS creation can take several minutes. When it completes, Terraform outputs are stored in the remote state.

The cluster grants administrator access to the GitHub infrastructure role that created it, and separately adds your CloudLabs IAM role so your Mac can use `kubectl`. To print the role ARN from the CLI session, activate the CloudLabs profile and run:

```bash
export AWS_PROFILE=YOUR-LAB-PROFILE
./scripts/get-lab-admin-role-arn.sh
```

Save that result as `TF_EKS_ADMIN_ROLE_ARN` before running the infrastructure workflow. This access entry is required for the local bootstrap script.

## Phase 6 — Build and scan the first app image

After the infrastructure workflow succeeds, run `scripts/get-lab-ecr-uri.sh` from the project root with your CloudLabs AWS credentials active and `AWS_REGION`, `TF_STATE_BUCKET`, and `TF_STATE_KEY` set. The script selects the `default` Terraform workspace used by GitHub Actions, even if your local checkout was previously on `personal` or `cloudlabs`. Save the printed value as GitHub variable `ECR_REPOSITORY_URI`, set `CANDIDATE_NAME` to `Sayantan Bhattacharya`, then change `LAB_INFRA_READY` to `true`. In **Actions → Build, scan, and deploy app image → Run workflow**, run the app pipeline on `main`. It:

- builds the image for the EKS node's `linux/amd64` architecture
- includes `wizexercise.txt` with your name
- pushes the image to ECR
- runs a Trivy scan and stops before deployment on high or critical findings
- opens a pull request that updates `kubernetes/deployment.yaml` to the scanned image tag

Review and merge that image-update pull request. The repository has no AWS credentials; the workflow assumes only the short-lived ECR-push role.

## Phase 7 — Install the controllers and connect Argo CD

On your Mac, configure the CloudLabs CLI login and install `kubectl`, Helm 3, and Terraform. The script uses the [AWS Load Balancer Controller Helm chart](https://github.com/kubernetes-sigs/aws-load-balancer-controller/blob/main/docs/deploy/installation.md) and the [Argo CD Helm chart](https://github.com/argoproj/argo-helm/tree/main/charts/argo-cd). Use the same private backend values as the GitHub workflow. The script selects the `default` workspace so it reads the infrastructure that GitHub Actions created. From the project root, run:

```bash
export AWS_PROFILE=YOUR-LAB-PROFILE
export AWS_REGION=YOUR-LAB-REGION
export TF_STATE_BUCKET=YOUR-UNIQUE-STATE-BUCKET
export TF_STATE_KEY=wiz-exercise/lab.tfstate
export GIT_REPO_URL=https://github.com/sayantan779/wiz-exercise.git
./scripts/bootstrap-lab-gitops.sh
```

If the GitHub repository is private, also set `GITHUB_USERNAME` and `GITHUB_READ_TOKEN` in that terminal before running the script. Use a fine-grained, read-only token for this repository; do not save it in the project or GitHub Actions. The script configures `kubectl`, installs the AWS Load Balancer Controller and Argo CD, creates the MongoDB Secret from Terraform outputs, and registers the Git repository with Argo CD.

Argo CD will sync the Kubernetes manifests. The Ingress should then cause AWS Load Balancer Controller to create the public ALB. Check:

```bash
kubectl get nodes -o wide
kubectl -n wiz-exercise get pods,service,ingress
kubectl -n kube-system get deployment aws-load-balancer-controller
kubectl -n argocd get applications
```

The ALB hostname appears in the Ingress `ADDRESS` after AWS provisions it. Open that hostname in a browser. Add a task, delete one app pod, wait for its replacement, and refresh to show that MongoDB kept the task. Confirm the image file inside a running container:

```bash
kubectl -n wiz-exercise exec deploy/wiz-exercise -- cat /app/wizexercise.txt
```

## After the interview: clean up

Delete the Argo CD Application object, then delete the Ingress and wait for its ALB to disappear. Delete the app namespace and uninstall the Argo CD and AWS Load Balancer Controller Helm releases. After the ALB is gone, run **Actions → Destroy lab infrastructure** and type `DESTROY` in the confirmation box. Finally destroy the GitHub OIDC bootstrap resources and remove the private state bucket only if you have saved any evidence you need. Check the CloudLabs portal for any remaining resources and confirm the lab is stopped.

Keep screenshots or notes for the interview before cleanup: EKS nodes, the app page, the `wizexercise.txt` output, a successful database-persistence check, the daily backup object, the public S3 listing/read policy, and the risks plus mitigations.
