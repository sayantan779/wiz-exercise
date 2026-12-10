output "github_infra_role_arn" {
  value = aws_iam_role.infra.arn
}

output "github_app_role_arn" {
  value = aws_iam_role.app.arn
}
