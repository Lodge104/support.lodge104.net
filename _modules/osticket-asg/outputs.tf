output "autoscaling_group_name" {
  value = aws_autoscaling_group.app.name
}

output "autoscaling_group_arn" {
  value = aws_autoscaling_group.app.arn
}

output "launch_template_id" {
  value = aws_launch_template.app.id
}

output "security_group_id" {
  value = aws_security_group.app.id
}

output "instance_role_arn" {
  value = aws_iam_role.app.arn
}

output "app_secret_arn" {
  description = "Secret with db_password, secret_salt and admin_password."
  value       = aws_secretsmanager_secret.app.arn
}

output "log_group_prefix" {
  value = local.log_group_prefix
}
