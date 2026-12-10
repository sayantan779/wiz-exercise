variable "aws_region" {
  description = "AWS region for the selected exercise account."
  type        = string
  default     = "us-east-1"
}

variable "expected_account_id" {
  description = "AWS account ID this deployment is allowed to change. This guards against using the wrong CLI profile."
  type        = string
}

variable "project_name" {
  description = "Short unique label used to name the AWS resources."
  type        = string
  default     = "wiz-exercise"
}

variable "backup_bucket_name" {
  description = "Globally unique S3 bucket name for MongoDB backups."
  type        = string
}

variable "ssh_key_name" {
  description = "Optional EC2 key pair name. Leave empty if the account does not allow key-pair use."
  type        = string
  default     = ""
}

variable "ssh_cidr" {
  description = "SSH source range. The exercise asks for public SSH; default is open to all."
  type        = string
  default     = "0.0.0.0/0"
}

variable "eks_public_access_cidrs" {
  description = "Public client IP ranges allowed to reach the EKS Kubernetes API. Narrow this to your current public IP when possible."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "eks_kubernetes_version" {
  description = "Kubernetes version supported by the lab region."
  type        = string
  default     = "1.37"
}

variable "eks_node_instance_type" {
  description = "Instance type for the single private EKS worker used in the lab."
  type        = string
  default     = "t3.medium"
}

variable "eks_kubectl_admin_role_arn" {
  description = "CloudLabs operator IAM role allowed to use kubectl against the cluster."
  type        = string
  default     = ""
}

variable "mongodb_username" {
  description = "MongoDB application account name."
  type        = string
  default     = "wizapp"
}
