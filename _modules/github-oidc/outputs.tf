output "role_arns" {
  description = "Set each as the AWS_ROLE_ARN secret of the matching GitHub environment."
  value       = { for env, role in aws_iam_role.deploy : env => role.arn }
}
