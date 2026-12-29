variable "name" {
  description = "Name for the pipeline, recipe, component and related resources."
  type        = string
}

variable "parent_image" {
  description = "Base image. Amazon-managed ARN with the x.x.x wildcard so every build starts from the newest AL2023 release."
  type        = string
  default     = "arn:aws:imagebuilder:us-east-1:aws:image/amazon-linux-2023-arm64/x.x.x"
}

variable "instance_types" {
  description = "Build/test instance types (Graviton, matching the arm64 parent image)."
  type        = list(string)
  default     = ["t4g.small", "t4g.medium"]
}

variable "root_volume_size" {
  description = "Root EBS volume size (GiB) of the AMI."
  type        = number
  default     = 16
}

variable "php_stream" {
  description = "AL2023 PHP package stream, e.g. 8.4 (php8.4-*)."
  type        = string
}

variable "osticket_minor" {
  description = "osTicket minor stream; each build installs the newest patch release in it (e.g. 1.18 -> v1.18.x)."
  type        = string
}

variable "osticket_plugins_ref" {
  description = "Pinned commit of github.com/osTicket/osTicket-plugins."
  type        = string
}

variable "plugin_dirs" {
  description = "Plugins installed as hydrated folders under include/plugins/<name>."
  type        = list(string)
  default     = ["storage-s3", "auth-oauth2"]
}

variable "plugin_phars" {
  description = "Plugins installed as include/plugins/<name>.phar."
  type        = list(string)
  default     = ["audit"]
}

variable "web_root" {
  description = "osTicket document root on the instance."
  type        = string
}

variable "ssm_parameter_name" {
  description = "SSM parameter updated with each new AMI ID. Must be under /imagebuilder/ (service-linked role permission scope)."
  type        = string

  validation {
    condition     = startswith(var.ssm_parameter_name, "/imagebuilder/")
    error_message = "The Image Builder service-linked role can only write parameters under /imagebuilder/."
  }
}

variable "schedule_expression" {
  description = "Image Builder cron expression for the weekly build."
  type        = string
  default     = "cron(0 6 ? * MON *)"
}

variable "schedule_timezone" {
  description = "IANA timezone for schedule_expression."
  type        = string
  default     = "America/New_York"
}

variable "image_scanning_enabled" {
  description = "Scan output images with Amazon Inspector (requires Inspector enabled for EC2 in the account)."
  type        = bool
  default     = false
}

variable "keep_images" {
  description = "Number of newest AMIs to keep as rollback targets."
  type        = number
  default     = 6
}

variable "notification_emails" {
  description = "Email addresses subscribed to build notifications."
  type        = list(string)
  default     = []
}

variable "failure_topic_name" {
  description = "Existing unencrypted SNS topic for failed builds (null = this module's build topic)."
  type        = string
  default     = null
}
