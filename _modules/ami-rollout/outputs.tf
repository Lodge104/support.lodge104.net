output "function_name" {
  value = aws_lambda_function.this.function_name
}

output "notifications_topic_arn" {
  value = aws_sns_topic.this.arn
}
