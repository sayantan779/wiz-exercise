# Wiz Support Technical Exercise — Python build

**For the CloudLabs build, use [`LAB-DEPLOYMENT.md`](LAB-DEPLOYMENT.md).** It contains the Terraform, GitHub Actions, and Argo CD sequence. This README includes the earlier personal-account rehearsal instructions; the personal AWS account hit an organization policy restriction, so do not reuse its AWS profile or settings for CloudLabs.

This project builds the required two-tier exercise using **Flask + MongoDB on EC2 + Amazon EKS + AWS ALB**. First deploy it in your own AWS account as a rehearsal, then deploy it in CloudLabs for the interview. The environment intentionally includes the assignment's weak settings: public SSH, old Linux/MongoDB, an EC2 role with broad permissions, and public S3 listing/reads. Treat both environments as disposable and destroy each stack after its use.

## Implementation plan

1. **Prepare and build locally.** Review `app/` and `docker/`; the candidate name goes into `wizexercise.txt` when you build the image.
2. **Rehearse in your AWS account.** Deploy, validate the live app and persistence, then clean up every resource before moving on.
3. **Use CloudLabs last.** Activate only when the rehearsal is complete and you are ready to repeat the same short sequence. CloudLabs is available for at most seven days, so plan the start close to the interview demo.
4. **Keep the environments separate.** Use different AWS CLI profiles, Terraform workspaces, and variable files. Terraform checks the expected account ID before it changes anything.

### Requirements covered

| Assignment item | Implementation |
|---|---|
| AWS environment; public load balancer | VPC and internet-facing ALB created from Kubernetes Ingress |
| Kubernetes cluster/nodes in private subnet | EKS managed node group placed only in private subnets |
| VM with outdated Linux and MongoDB | Amazon Linux 2 and MongoDB 4.4.32 on EC2 |
| Public SSH; overly permissive VM permissions | SSH from `0.0.0.0/0`; EC2 role grants `ec2:*` |
| Database auth; network restricted to Kubernetes | MongoDB auth enabled; port 27017 accepts EKS node security group only |
| Automated daily backup; public listing/read | Daily cron `mongodump` to S3; bucket policy permits public list/read |
| Self-built image with candidate name file | Dockerfile copies `wizexercise.txt`, populated with `CANDIDATE_NAME` |
| MongoDB address passed into Kubernetes | `MONGODB_URI` environment variable from a Kubernetes Secret |
| Cluster-wide Kubernetes admin | App service account bound to `cluster-admin` |
| Ingress and AWS load balancer | AWS Load Balancer Controller and ALB Ingress |
| Audit logging | EKS API, audit, and authenticator logs in CloudWatch with 7-day retention |
| kubectl/app/database persistence demo | Commands in Stage 5 |

## What each file does

| File | What it does |
|---|---|
| `app/app.py` | Python web application: lists and saves tasks in MongoDB and provides a database health endpoint. |
| `app/requirements.txt` | Python libraries installed in the image. |
| `app/templates/index.html` | The page shown in the browser. |
| `app/static/style.css` | Page appearance for desktop and mobile. |
| `docker/Dockerfile` | Builds the app container and writes your name into `wizexercise.txt`. |
| `.dockerignore` | Keeps Terraform state and unrelated files out of the container build. |
| `kubernetes/namespace.yaml` | Creates a named space for the app objects. |
| `kubernetes/rbac.yaml` | Creates the app service account and intentionally grants cluster-wide admin privileges. |
| `kubernetes/deployment.yaml` | Starts two app containers and passes MongoDB credentials in an environment variable. |
| `kubernetes/service.yaml` | Gives the app a stable in-cluster address. |
| `kubernetes/ingress.yaml` | Asks AWS Load Balancer Controller to create the public ALB. |
| `terraform/versions.tf` | Selects Terraform providers and configures the AWS region. |
| `terraform/variables.tf` | Lists the settings you customize. |
| `terraform/terraform.tfvars.example` | Starter values to copy to local, ignored `terraform.tfvars`. |
| `terraform/networking.tf` | Creates the VPC, public/private subnets, routes, and one NAT gateway. |
| `terraform/eks.tf` | Creates EKS, private worker nodes, controller IAM permissions, and short-retention audit logs. |
| `terraform/mongodb.tf` | Creates the old Linux VM, its security rules, and deliberately broad EC2 role. |
| `terraform/mongodb_user_data.sh.tftpl` | VM first-boot steps: installs old MongoDB, enables authentication, and schedules backups. |
| `terraform/s3.tf` | Creates the backup bucket and required public listing/read policy. |
| `terraform/ecr.tf` | Creates the private image registry. |
| `terraform/outputs.tf` | Prints values used in later steps, including the generated DB password. |
| `terraform/github_bootstrap/` | Creates the short-lived GitHub Actions roles using OIDC; the app role is limited to the exercise ECR repository. |
| `.github/workflows/iac-lab.yml` | Validates and scans Terraform, plans the lab changes, then waits for the protected apply environment. |
| `.github/workflows/app-image.yml` | Builds an AMD64 image, scans it, and opens an image-update pull request for Argo CD. |
| `.github/workflows/destroy-lab.yml` | Destroys the lab stack only after a manual `DESTROY` confirmation. |
| `argocd/application.yaml.tmpl` | Argo CD application template that points at the GitHub repository. |
| `scripts/bootstrap-lab-gitops.sh` | Installs the load balancer controller and Argo CD, creates the MongoDB Secret, and registers the app. |
| `LAB-DEPLOYMENT.md` | CloudLabs setup sequence, GitHub variables, deployment, verification, and cleanup. |
| `.gitignore` | Keeps Terraform state, local settings, and key files out of Git. |
| `README.md` | This guide and the validation/demo sequence. |

## Before starting

- The CloudLabs activation window is **up to seven days**. Finish the local checks and own-account rehearsal first; activate CloudLabs only when ready to repeat the deployment and demo within that week.
- Install locally: Docker, AWS CLI, Terraform, `kubectl`, and Helm 3.
- Configure two separate AWS CLI profiles: one for your own account and one for CloudLabs. Never paste credentials into Terraform files.
- Sign in to your personal account with temporary console credentials using `aws login --profile wiz-personal --region us-east-1`. Terraform uses a companion process-credentials profile (`wiz-personal-tf`) to read and refresh that login. Configure a separate pair of CloudLabs profiles only after you activate the voucher and receive its sign-in method.
- Prefer an empty sandbox AWS account for rehearsal. This build intentionally gives its VM broad EC2 permissions and exposes the exercise backup bucket publicly; do not run it in an account with important workloads or data.
- Use a different unique lowercase S3 bucket name in each account. Bucket names are global.
- An EC2 key pair is optional. The assignment requires public SSH exposure, which is provided by the VM security-group rule. If your account allows key pairs and you want to log in to the VM, set `ssh_key_name`; otherwise leave it blank.
- In both variable files, replace the example `eks_public_access_cidrs` with your public IPv4 address followed by `/32`. Add additional addresses as separate list entries when needed. Public SSH remains open as required; the Kubernetes API can stay limited to your computers.
- Set your candidate name when building the image. `terraform.tfvars` is local and ignored by Git.
- The exercise intentionally exposes a disposable VM's SSH and backup data. Use no personal credentials or real data.
- Cloud resource costs vary by region, instance type, and lab duration. Use the CloudLabs time limit and budget shown in its portal; do not reuse the earlier personal-account cost estimate for the lab.

## Stage 1 — Local app and image

From the project root:

```sh
docker build --build-arg CANDIDATE_NAME="Sayantan Bhattacharya" -t wiz-exercise:local -f docker/Dockerfile .
docker network create wiz-net
docker run -d --name wiz-mongo --network wiz-net mongo:4.4
docker run -d --name wiz-app --network wiz-net -p 8080:8080 -e MONGODB_URI="mongodb://wiz-mongo:27017/wizexercise" wiz-exercise:local
```

The first line builds your image; the second creates a private Docker network; the third starts a temporary MongoDB; the fourth starts the Python app and publishes its page on your computer.

Add a task at http://localhost:8080. Check that the image contains the name file:

```sh
docker run --rm --entrypoint cat wiz-exercise:local /app/wizexercise.txt
```

When finished, clean up the local app, MongoDB, and network:

```sh
docker stop wiz-app
docker rm wiz-app
docker stop wiz-mongo
docker rm wiz-mongo
docker network rm wiz-net
```

## Stage 2 — Prepare separate AWS environments

```sh
cd terraform
cp terraform.tfvars.example personal.tfvars
cp terraform.tfvars.example cloudlabs.tfvars
```

In `personal.tfvars`, enter your own AWS account ID, region, public API IP range, and a globally unique bucket name. Leave `ssh_key_name` blank unless you have an EC2 key pair available. In `cloudlabs.tfvars`, enter the CloudLabs account ID and its own bucket name after you activate that lab. Use different project names if you prefer. These files contain settings only, never access keys.

The `expected_account_id` setting is a guard: Terraform refuses to operate if the selected AWS profile belongs to a different account. Terraform workspaces keep the two environments' state separate.

Initialize Terraform once, then select the personal rehearsal workspace:

```sh
terraform init -backend=false
terraform fmt -recursive
terraform validate
terraform workspace new personal
aws login --profile wiz-personal --region us-east-1
aws configure set credential_process 'aws configure export-credentials --profile wiz-personal --format process' --profile wiz-personal-tf
aws configure set region us-east-1 --profile wiz-personal-tf
aws sts get-caller-identity --profile wiz-personal-tf
export AWS_PROFILE=wiz-personal-tf
terraform plan -var-file=personal.tfvars
terraform apply -var-file=personal.tfvars
```

The login opens AWS's console sign-in flow and stores temporary credentials in the named profile. The companion profile lets Terraform retrieve fresh temporary credentials through the AWS CLI. Check the account ID returned by `aws sts get-caller-identity` against `personal.tfvars` before continuing. The workspace command creates a separate state file; the plan shows what AWS will create; apply creates it. If you have used this project before, select the existing workspace with `terraform workspace select personal` instead of creating it again.

Read the plan before approving apply. The outputs include the ECR repository, cluster, database host, generated username/password, and load-balancer-controller role. Keep the password private; local Terraform state also contains it.

## Stage 3 — Build and push the image to ECR

Return to the project root. Use the AWS region shown by `terraform output` (default `us-east-1`):

```sh
REGION=$(cd terraform && terraform output -raw aws_region)
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
ECR_URI=$(cd terraform && terraform output -raw ecr_repository_url)
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
docker build --build-arg CANDIDATE_NAME="Sayantan Bhattacharya" -t "$ECR_URI:exercise" -f docker/Dockerfile .
docker push "$ECR_URI:exercise"
```

The AWS commands sign Docker into your private ECR registry; the last two lines build the named image and upload it.

Replace the sample name with your own. The Docker build writes it into `/app/wizexercise.txt`.

## Stage 4 — Configure the cluster and deploy

From the project root, get the Terraform values and configure kubectl. Keep these commands in the same terminal session so the values remain available to the later commands:

```sh
cd terraform
REGION=$(terraform output -raw aws_region)
CLUSTER=$(terraform output -raw eks_cluster_name)
DB_HOST=$(terraform output -raw mongodb_private_ip)
DB_USER=$(terraform output -raw mongodb_username)
DB_PASSWORD=$(terraform output -raw mongodb_password)
ECR_URI=$(terraform output -raw ecr_repository_url)
LBC_ROLE_ARN=$(terraform output -raw load_balancer_controller_role_arn)
cd ..
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"
kubectl get nodes -o wide
```

This saves a local connection profile for kubectl, then lists the Kubernetes worker nodes.

Install the AWS Load Balancer Controller CRDs and chart. The chart's IAM role is provided by Terraform through IRSA:

```sh
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --set clusterName="$CLUSTER" \
  --set region="$REGION" \
  --set vpcId="$(cd terraform && terraform output -raw vpc_id)" \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn="$LBC_ROLE_ARN"
```

Helm installs the AWS controller that turns the Ingress manifest into an internet-facing load balancer.

Create the app secret and render the two values into the deployment manifest. `envsubst` is available on macOS with `brew install gettext` (then add gettext to PATH); on Linux install the `gettext-base` package.

```sh
kubectl apply -f kubernetes/namespace.yaml
kubectl apply -f kubernetes/rbac.yaml
kubectl -n wiz-exercise create secret generic mongodb-credentials \
  --from-literal=uri="mongodb://$DB_USER:$DB_PASSWORD@$DB_HOST:27017/wizexercise?authSource=admin" \
  --dry-run=client -o yaml | kubectl apply -f -
ECR_URI="$ECR_URI" envsubst < kubernetes/deployment.yaml | kubectl apply -f -
kubectl apply -f kubernetes/service.yaml
kubectl apply -f kubernetes/ingress.yaml
```

The namespace and role binding manifests are safe to apply more than once.

Wait for the pods and ALB:

```sh
kubectl -n wiz-exercise rollout status deployment/wiz-exercise --timeout=5m
kubectl -n wiz-exercise get pods,service,ingress
kubectl -n wiz-exercise get ingress wiz-exercise -w
```

The ALB can take several minutes. Open its `ADDRESS` value in a browser once populated.

## Stage 5 — Demonstration and evidence

1. **Show Kubernetes:** `kubectl get nodes -o wide` (node addresses should be private), then `kubectl -n wiz-exercise get all`.
2. **Show the image file:** `kubectl -n wiz-exercise exec deploy/wiz-exercise -- cat /app/wizexercise.txt`.
3. **Show the app:** open the Ingress ALB address, add a task, and confirm it appears in the list.
4. **Show database persistence:** delete the running pod with `kubectl -n wiz-exercise delete pod -l app=wiz-exercise`; wait for its replacement and refresh the page. The task should remain because it is stored in MongoDB on EC2.
5. **Show backup configuration:** `terraform output -raw backup_bucket_name`, `aws s3 ls "s3://$(cd terraform && terraform output -raw backup_bucket_name)/"` and show the daily cron setup in the EC2 user-data if asked. The bucket intentionally lists objects publicly.
6. **Explain risk and mitigation:** the deliberate exposures are SSH from anywhere, broad EC2 permissions, old OS/database, and public backup data. In a real environment use Systems Manager or a bastion, least privilege, supported versions, private S3 with block-public-access, encryption, and managed database backups.

### Troubleshooting pointers

- `kubectl get nodes` fails: check `aws sts get-caller-identity`, AWS region, and EKS access permissions.
- Pod cannot connect to MongoDB: check `kubectl -n wiz-exercise logs deploy/wiz-exercise`, EC2 status, and that the EC2 MongoDB security group source is the EKS node security group.
- No ALB address: check `kubectl -n kube-system logs deploy/aws-load-balancer-controller`, ingress events, and that the controller became ready.
- Terraform reports an explicit deny from a service control policy (SCP): stop. An IAM user with AdministratorAccess in the same member account cannot override an SCP. Ask the organization administrator to authorize the required exercise actions, or use an account outside that restrictive organization.
- `terraform plan` fails on `ec2:DescribeImages` or `ec2:DescribeAvailabilityZones`: the current account policy blocks Terraform's read-only prerequisite lookups. Do not work around the policy by hard-coding resource identifiers; use an account where the exercise is permitted.
- `terraform apply` fails while creating the EKS cluster: verify the selected AWS account has EKS, IAM, EC2, ECR, ELB, VPC, CloudWatch, and S3 permissions and that CloudLabs' time limit has not expired.

## Stage 6 — Clean up and switch environments

Kubernetes creates the Ingress and ALB outside Terraform, so remove those before destroying the cluster. Make sure kubectl is using the environment you intend to clean up:

```sh
kubectl config current-context
kubectl delete -f kubernetes/ingress.yaml
kubectl wait --for=delete ingress/wiz-exercise -n wiz-exercise --timeout=5m
helm uninstall aws-load-balancer-controller -n kube-system
kubectl delete namespace wiz-exercise
kubectl wait --for=delete namespace/wiz-exercise --timeout=5m
terraform workspace select personal
terraform destroy -var-file=personal.tfvars
```

The wait commands give Kubernetes and the controller time to remove the ALB and app objects. Confirm the destroy prompt. Terraform is configured to empty the exercise bucket and delete its contents. Afterward, check the AWS console for leftover load balancers, NAT gateways, EC2 instances, and EKS clusters. Keep the local workspace state and variable files until both deployments have been destroyed; the state contains the database password.

When rehearsal cleanup is complete, activate CloudLabs yourself. If its sign-in supports AWS console credentials, use `aws login --profile wiz-cloudlabs --region us-east-1`, then configure `wiz-cloudlabs-tf` as a process-credentials profile that exports credentials from `wiz-cloudlabs`. Otherwise follow the credential method CloudLabs provides. Verify the Terraform profile with `aws sts get-caller-identity --profile wiz-cloudlabs-tf` and compare the account ID with `cloudlabs.tfvars`. Then create/select the separate workspace and repeat the earlier stages:

```sh
terraform workspace new cloudlabs
aws login --profile wiz-cloudlabs --region us-east-1
aws configure set credential_process 'aws configure export-credentials --profile wiz-cloudlabs --format process' --profile wiz-cloudlabs-tf
aws configure set region us-east-1 --profile wiz-cloudlabs-tf
aws sts get-caller-identity --profile wiz-cloudlabs-tf
export AWS_PROFILE=wiz-cloudlabs-tf
terraform plan -var-file=cloudlabs.tfvars
terraform apply -var-file=cloudlabs.tfvars
```

If you already created that workspace, use `terraform workspace select cloudlabs`. Rebuild and push the image to the CloudLabs ECR repository, then repeat Stage 4. Schedule activation so the panel/demo happens before the seven-day access expires. Clean up while the account is still available: remove the Kubernetes ingress/controller and namespace, select the `cloudlabs` workspace, and run `terraform destroy -var-file=cloudlabs.tfvars`.

Use this cleanup block for CloudLabs as well, changing the selected workspace and keeping the CloudLabs profile active:

```sh
export AWS_PROFILE=wiz-cloudlabs-tf
kubectl config current-context
kubectl delete -f kubernetes/ingress.yaml
kubectl wait --for=delete ingress/wiz-exercise -n wiz-exercise --timeout=5m
helm uninstall aws-load-balancer-controller -n kube-system
kubectl delete namespace wiz-exercise
kubectl wait --for=delete namespace/wiz-exercise --timeout=5m
terraform workspace select cloudlabs
terraform destroy -var-file=cloudlabs.tfvars
```

## Presentation template guide

The supplied template has eight slides. Use slide 1 for your name; slide 2 for the exercise overview; slide 3 for the architecture and data path; slide 4 for the stages/tools; slide 5 for one or two real troubleshooting examples; slide 6 for the intentional security weaknesses and their impact; slide 7 for official AWS/Kubernetes/MongoDB references; and slide 8 to close. Keep the live demo for the `kubectl`, image file, working app, and persistence evidence. Use only evidence you actually captured from your lab.

Official references for the slide deck and current version choices: [Amazon EKS Kubernetes version lifecycle](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html), [AWS Load Balancer Controller installation](https://docs.aws.amazon.com/eks/latest/userguide/lbc-helm.html), and [Terraform AWS EKS cluster resource](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_cluster).

Pricing references: [Amazon EKS pricing](https://aws.amazon.com/eks/pricing/), [NAT gateway pricing](https://aws.amazon.com/vpc/pricing/), [Application Load Balancer pricing](https://aws.amazon.com/elasticloadbalancing/pricing/), and [public IPv4 pricing](https://aws.amazon.com/vpc/pricing/).

## Scope choices

This first version keeps the assignment's required cloud resources in Terraform and applies the few Kubernetes objects with `kubectl`. EKS control-plane audit logs are enabled with a short retention period. Optional CI/CD and cloud-native prevention/detection controls are deferred to keep the required build learnable and reliable. The panel prompt states these extras depend on the role. The assignment file itself is the source of truth; check with the recruiter if the role requires either optional section.
