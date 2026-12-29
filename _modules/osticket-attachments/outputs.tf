output "bucket_id" {
  description = "Attachments bucket name."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "Attachments bucket ARN."
  value       = aws_s3_bucket.this.arn
}

output "secret_arn" {
  description = "ARN of the secret with the storage-s3 plugin's access key."
  value       = aws_secretsmanager_secret.plugin.arn
}

output "iam_user_name" {
  description = "IAM user the storage-s3 plugin authenticates as."
  value       = aws_iam_user.plugin.name
}

output "replica_bucket_id" {
  description = "Deep Archive replica bucket name (null without a replica)."
  value       = one(aws_s3_bucket.replica[*].id)
}
