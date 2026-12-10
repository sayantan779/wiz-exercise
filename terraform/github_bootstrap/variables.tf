variable "aws_region" {
  type        = string
  description = "Region used by the AWS CLI and Terraform provider."
}

variable "expected_account_id" {
  type        = string
  description = "Lab account ID guard."
}

variable "project_name" {
  type        = string
  description = "Must match the main Terraform stack name."
  default     = "wiz-exercise"
}

variable "github_owner" {
  type        = string
  description = "GitHub account or organization that owns the repository."
}

variable "github_repository" {
  type        = string
  description = "Repository name without owner or .git."
}

variable "github_owner_id" {
  type        = string
  description = "Immutable numeric GitHub owner ID used in OIDC trust."
}

variable "github_repository_id" {
  type        = string
  description = "Immutable numeric GitHub repository ID used in OIDC trust."
}

variable "ecr_repository_name" {
  type        = string
  description = "ECR repository name created by the main Terraform stack."
  default     = "wiz-exercise"
}
