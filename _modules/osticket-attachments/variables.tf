variable "bucket_name" {
  description = "Name of the S3 bucket osTicket's storage-s3 plugin stores attachments in."
  type        = string
}

variable "force_destroy" {
  description = "Allow destroying the bucket while it still holds objects (non-prod only)."
  type        = bool
  default     = false
}

variable "noncurrent_version_expiration_days" {
  description = "Days after which noncurrent object versions (deleted/overwritten attachments) are expired."
  type        = number
  default     = 90
}

variable "iam_user_name" {
  description = "Name of the IAM user whose access key the storage-s3 plugin uses."
  type        = string
}

variable "secret_name" {
  description = "Secrets Manager secret holding the plugin's bucket, region and access key."
  type        = string
}

variable "secret_recovery_window_in_days" {
  description = "Recovery window for the access-key secret (0 = delete immediately)."
  type        = number
  default     = 0

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "Must be 0 or between 7 and 30."
  }
}

variable "replica_region" {
  description = "Region for an automatically replicated Glacier Deep Archive copy of the bucket (null = no replica)."
  type        = string
  default     = null
}
