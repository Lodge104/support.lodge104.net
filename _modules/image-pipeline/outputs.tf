output "pipeline_arn" {
  description = "Image pipeline ARN."
  value       = aws_imagebuilder_image_pipeline.this.arn
}

output "recipe_arn" {
  description = "Current image recipe ARN."
  value       = aws_imagebuilder_image_recipe.this.arn
}

output "component_arn" {
  description = "Current osTicket component ARN."
  value       = aws_imagebuilder_component.osticket.arn
}

output "ssm_parameter_name" {
  description = "SSM parameter that holds the newest AMI ID."
  value       = var.ssm_parameter_name
}

output "notifications_topic_arn" {
  description = "SNS topic for build notifications."
  value       = aws_sns_topic.builds.arn
}
